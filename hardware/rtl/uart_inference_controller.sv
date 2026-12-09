`timescale 1ns/1ps

// Stop-and-wait protocol: IM, version, id, 784 pixels, CRC16 -> RS + results + CRC16.
module uart_inference_controller #(
    parameter int BYTE_TIMEOUT_CYCLES=5000000,
    parameter int CORE_TIMEOUT_CYCLES=500000
) (
    input logic clk, reset,
    input logic [7:0] rx_data,
    input logic rx_valid, framing_error,
    output logic [7:0] tx_data,
    output wire tx_valid,
    input logic tx_ready, tx_busy, tx_done,
    output wire image_write, core_start, core_abort,
    output wire [9:0] image_address,
    output wire [7:0] image_data,
    input logic core_write_ready, core_done, core_error,
    input logic [3:0] predicted_digit,
    input wire signed [31:0] scores [0:9],
    output wire busy,
    output logic error_pulse
);
    typedef enum logic [3:0] {IDLE, SYNC_M, VERSION, SEQUENCE, PIXELS,
        CRC_HI, CRC_LO, CHECK, LAUNCH, RUN, SEND, DRAIN, DROP, ABORT_CORE} state_t;
    state_t state;
    localparam int TIMER_W=$clog2((BYTE_TIMEOUT_CYCLES>CORE_TIMEOUT_CYCLES ?
                                  BYTE_TIMEOUT_CYCLES : CORE_TIMEOUT_CYCLES)+1);
    logic [TIMER_W-1:0] timer;
    logic [9:0] pixel_index;
    logic [5:0] tx_index;
    logic [7:0] request_id, status;
    logic bad_version;
    logic [15:0] crc_in, received_crc, crc_out;
    wire receiving=state==VERSION || state==SEQUENCE || state==PIXELS ||
                   state==CRC_HI || state==CRC_LO;
    assign busy=state!=IDLE && state!=SYNC_M;
    assign image_write=state==PIXELS && rx_valid && !framing_error && core_write_ready;
    assign image_address=pixel_index;
    assign image_data=rx_data;
    assign core_start=state==LAUNCH;
    assign core_abort=state==ABORT_CORE;
    assign tx_valid=state==SEND;

    // CRC-16/CCITT-FALSE: polynomial 0x1021, initial 0xFFFF, no final XOR.
    function automatic [15:0] crc_byte(input [15:0] current,input [7:0] value);
        logic [15:0] work;
        work=current^{value,8'h00};
        for(int b=0;b<8;b++) work=work[15] ? (work<<1)^16'h1021 : work<<1;
        return work;
    endfunction

    // Fixed 48-byte response; score words are little-endian, CRC bytes high first.
    always_comb begin
        tx_data=0;
        case(tx_index)
            0: tx_data=8'h52;
            1: tx_data=8'h53;
            2: tx_data=1;
            3: tx_data=request_id;
            4: tx_data=status;
            5: tx_data=status==0 ? {4'b0,predicted_digit} : 8'hFF;
            46: tx_data=crc_out[15:8];
            47: tx_data=crc_out[7:0];
            default: if(tx_index>=6 && tx_index<=45 && status==0)
                tx_data=scores[(tx_index-6)/4][8*((tx_index-6)%4) +: 8];
        endcase
    end

    // Never launch on partial/bad images. Malformed headers drain until line quiet.
    always_ff @(posedge clk) begin
        if(reset) begin
            state<=IDLE;timer<=0;pixel_index<=0;tx_index<=0;request_id<=0;
            status<=0;bad_version<=0;crc_in<=16'hFFFF;received_crc<=0;
            crc_out<=16'hFFFF;error_pulse<=0;
        end else begin
            error_pulse<=0;
            if(receiving || state==DROP) timer<=rx_valid || framing_error ? '0 : timer+1'b1;
            else if(state==RUN) timer<=timer+1'b1;
            else timer<=0;
            if(framing_error) error_pulse<=1;
            if(receiving && framing_error) begin
                status<=3;state<=DROP;timer<=0;
            end else if(receiving && !rx_valid && timer==BYTE_TIMEOUT_CYCLES-1) begin
                status<=4;error_pulse<=1;state<=SEND;tx_index<=0;crc_out<=16'hFFFF;
            end else begin
                case(state)
                    IDLE: if(rx_valid && rx_data==8'h49) state<=SYNC_M;
                    SYNC_M: if(rx_valid) begin
                        if(rx_data==8'h4D) begin
                            state<=VERSION;status<=0;request_id<=0;crc_in<=16'hFFFF;
                            pixel_index<=0;timer<=0;
                        end else if(rx_data!=8'h49) state<=IDLE;
                    end
                    VERSION: if(rx_valid) begin
                        bad_version<=rx_data!=1;crc_in<=crc_byte(crc_in,rx_data);state<=SEQUENCE;
                    end
                    SEQUENCE: if(rx_valid) begin
                        request_id<=rx_data;crc_in<=crc_byte(crc_in,rx_data);
                        if(bad_version) begin status<=1;error_pulse<=1;state<=DROP; end
                        else state<=PIXELS;
                    end
                    PIXELS: if(rx_valid) begin
                        if(!core_write_ready) begin status<=5;error_pulse<=1;state<=ABORT_CORE; end
                        else begin
                            crc_in<=crc_byte(crc_in,rx_data);
                            if(pixel_index==783) state<=CRC_HI;
                            else pixel_index<=pixel_index+1'b1;
                        end
                    end
                    CRC_HI: if(rx_valid) begin received_crc[15:8]<=rx_data;state<=CRC_LO; end
                    CRC_LO: if(rx_valid) begin received_crc[7:0]<=rx_data;state<=CHECK; end
                    CHECK: begin
                        if(received_crc!=crc_in) begin
                            status<=2;error_pulse<=1;state<=SEND;tx_index<=0;crc_out<=16'hFFFF;
                        end else state<=LAUNCH;
                    end
                    LAUNCH: begin state<=RUN;timer<=0; end
                    RUN: begin
                        if(core_error || timer==CORE_TIMEOUT_CYCLES-1) begin
                            status<=5;error_pulse<=1;state<=ABORT_CORE;
                        end else if(core_done) begin state<=SEND;tx_index<=0;crc_out<=16'hFFFF; end
                    end
                    ABORT_CORE: begin state<=SEND;tx_index<=0;crc_out<=16'hFFFF; end
                    SEND: if(tx_ready) begin
                        if(tx_index>=2 && tx_index<=45) crc_out<=crc_byte(crc_out,tx_data);
                        if(tx_index==47) state<=DRAIN;
                        else tx_index<=tx_index+1'b1;
                    end
                    DRAIN: if(tx_done && !tx_busy) state<=IDLE;
                    DROP: if(!rx_valid && !framing_error && timer==BYTE_TIMEOUT_CYCLES-1) begin
                        state<=SEND;tx_index<=0;crc_out<=16'hFFFF;
                    end
                    default: state<=IDLE;
                endcase
            end
        end
    end
endmodule
