`timescale 1ns/1ps

// Physical DE10-Lite UART test; inference is not connected in this milestone.
module de10_lite_uart_echo #(
    parameter int HEARTBEAT_BIT=24
) (
    input logic clk, key0_n, uart_rx,
    output wire uart_tx,
    output wire [2:0] led
);
    // Assert reset immediately; release it after three clean rising clock edges.
    (* altera_attribute="-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    logic [2:0] reset_release=3'b111;
    wire reset=reset_release[2];
    always_ff @(posedge clk or negedge key0_n) begin
        if(!key0_n) reset_release<=3'b111;
        else reset_release<={reset_release[1:0],1'b0};
    end

    wire [7:0] rx_data;
    wire rx_valid, framing_error, tx_ready, tx_busy, tx_done;
    logic [7:0] pending_data;
    logic pending, received_any, error_seen;
    logic [HEARTBEAT_BIT:0] heartbeat;
    uart_rx receiver (
        .clk(clk),.reset(reset),.rx(uart_rx),.data(rx_data),
        .data_valid(rx_valid),.framing_error(framing_error));
    uart_tx transmitter (
        .clk(clk),.reset(reset),.data(pending_data),.data_valid(pending),
        .data_ready(tx_ready),.tx(uart_tx),.busy(tx_busy),.done(tx_done));
    assign led={error_seen,received_any,heartbeat[HEARTBEAT_BIT]};

    // Echo through one pending-byte register and keep visible diagnostic status.
    always_ff @(posedge clk) begin
        if(reset) begin
            heartbeat<=0;pending<=0;pending_data<=0;received_any<=0;error_seen<=0;
        end else begin
            heartbeat<=heartbeat+1'b1;
            if(pending && tx_ready) pending<=0;
            if(framing_error) error_seen<=1;
            if(rx_valid) begin
                received_any<=1;
                if(!pending || tx_ready) begin pending_data<=rx_data;pending<=1; end
                else error_seen<=1;
            end
        end
    end
endmodule
