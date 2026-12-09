`timescale 1ns/1ps

module uart_rx #(
    parameter int CLOCK_HZ=50000000, BAUD=115200,
    parameter int CLOCKS_PER_BIT=(CLOCK_HZ+BAUD/2)/BAUD
) (
    input logic clk, reset, rx,
    output logic [7:0] data,
    output logic data_valid, framing_error
);
    localparam int COUNT_W=$clog2(CLOCKS_PER_BIT);
    localparam int HALF_BIT=CLOCKS_PER_BIT/2;
    typedef enum logic [2:0] {IDLE, START, DATA, STOP, WAIT_HIGH} state_t;
    state_t state;
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    logic rx_meta, rx_sync;
    logic [COUNT_W-1:0] counter;
    logic [2:0] bit_index;
    logic [7:0] shift;

    // Only the first synchronizer register receives the asynchronous GPIO signal.
    always_ff @(posedge clk) begin
        if(reset) begin rx_meta<=1;rx_sync<=1; end
        else begin rx_meta<=rx;rx_sync<=rx_meta; end
    end

    // Confirm the start bit, then sample each data/stop bit near its center.
    always_ff @(posedge clk) begin
        if(reset) begin
            state<=IDLE;counter<=0;bit_index<=0;shift<=0;
            data<=0;data_valid<=0;framing_error<=0;
        end else begin
            data_valid<=0;framing_error<=0;
            case(state)
                IDLE: begin
                    counter<=0;
                    if(!rx_sync) state<=START;
                end
                START: if(counter==HALF_BIT-1) begin
                    counter<=0;bit_index<=0;
                    state<=rx_sync ? IDLE : DATA;
                end else counter<=counter+1'b1;
                DATA: if(counter==CLOCKS_PER_BIT-1) begin
                    counter<=0;shift[bit_index]<=rx_sync;
                    if(bit_index==7) state<=STOP;
                    else bit_index<=bit_index+1'b1;
                end else counter<=counter+1'b1;
                STOP: if(counter==CLOCKS_PER_BIT-1) begin
                    counter<=0;
                    if(rx_sync) begin data<=shift;data_valid<=1;state<=IDLE; end
                    else begin framing_error<=1;state<=WAIT_HIGH; end
                end else counter<=counter+1'b1;
                WAIT_HIGH: if(rx_sync) state<=IDLE;
                default: state<=IDLE;
            endcase
        end
    end
endmodule
