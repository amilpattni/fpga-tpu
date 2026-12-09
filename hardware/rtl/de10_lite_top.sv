`timescale 1ns/1ps

// Main board top: physical UART, packet control and the complete inference core.
module de10_lite_top #(
    parameter int UART_BAUD=115200,
    parameter int BYTE_TIMEOUT_CYCLES=5000000
) (
    input logic clk, key0_n, uart_rx,
    output wire uart_tx,
    output wire [2:0] led
);
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    logic [2:0] reset_release=3'b111;
    wire reset=reset_release[2];
    always_ff @(posedge clk or negedge key0_n) begin
        if(!key0_n) reset_release<=3'b111;
        else reset_release<={reset_release[1:0],1'b0};
    end

    wire [7:0] rx_data,tx_data,image_data;
    wire rx_valid,framing_error,tx_valid,tx_ready,tx_busy,tx_done;
    wire image_write,core_start,core_abort,core_write_ready,core_done,core_error;
    wire core_busy,outputs_valid,packet_busy,error_pulse;
    wire [9:0] image_address;
    wire [3:0] predicted_digit;
    wire signed [31:0] scores [0:9];
    logic [24:0] heartbeat;
    logic result_seen,error_seen;

    uart_rx #(.BAUD(UART_BAUD)) receiver (.clk(clk),.reset(reset),.rx(uart_rx),.data(rx_data),
        .data_valid(rx_valid),.framing_error(framing_error));
    uart_tx #(.BAUD(UART_BAUD)) transmitter (.clk(clk),.reset(reset),.data(tx_data),.data_valid(tx_valid),
        .data_ready(tx_ready),.tx(uart_tx),.busy(tx_busy),.done(tx_done));
    uart_inference_controller #(.BYTE_TIMEOUT_CYCLES(BYTE_TIMEOUT_CYCLES)) controller (
        .clk(clk),.reset(reset),.rx_data(rx_data),.rx_valid(rx_valid),.framing_error(framing_error),
        .tx_data(tx_data),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_busy(tx_busy),.tx_done(tx_done),
        .image_write(image_write),.image_address(image_address),.image_data(image_data),
        .core_start(core_start),.core_abort(core_abort),.core_write_ready(core_write_ready),
        .core_done(core_done),.core_error(core_error),.predicted_digit(predicted_digit),
        .scores(scores),.busy(packet_busy),.error_pulse(error_pulse));
    inference_core core (.clk(clk),.reset(reset || core_abort),.start(core_start),
        .write_en(image_write),.write_address(image_address),.write_data(image_data),
        .write_ready(core_write_ready),.busy(core_busy),.done(core_done),.outputs_valid(outputs_valid),
        .error(core_error),.predicted_digit(predicted_digit),.scores(scores));

    // Retain visible success/error indicators until KEY0 or reconfiguration.
    assign led={error_seen,result_seen,heartbeat[24]};
    always_ff @(posedge clk) begin
        if(reset) begin heartbeat<=0;result_seen<=0;error_seen<=0; end
        else begin
            heartbeat<=heartbeat+1'b1;
            if(core_done) result_seen<=1;
            if(error_pulse) error_seen<=1;
        end
    end
endmodule
