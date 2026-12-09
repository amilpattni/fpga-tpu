`timescale 1ns/1ps

// UART-only integration check. Board pins/reset conditioning come in the board top.
module uart_echo_check_top #(
    parameter int CLOCK_HZ=50000000, BAUD=115200
) (
    input logic clk, reset, rx,
    output wire tx,
    output logic overrun,
    output wire framing_error
);
    wire [7:0] rx_data;
    wire rx_valid, tx_ready, tx_busy, tx_done;
    logic pending;
    logic [7:0] pending_data;
    uart_rx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) receiver (
        .clk(clk),.reset(reset),.rx(rx),.data(rx_data),
        .data_valid(rx_valid),.framing_error(framing_error));
    uart_tx #(.CLOCK_HZ(CLOCK_HZ),.BAUD(BAUD)) transmitter (
        .clk(clk),.reset(reset),.data(pending_data),.data_valid(pending),
        .data_ready(tx_ready),.tx(tx),.busy(tx_busy),.done(tx_done));

    // One pending byte bridges the RX pulse to the TX ready/valid interface.
    always_ff @(posedge clk) begin
        if(reset) begin pending<=0;pending_data<=0;overrun<=0; end
        else begin
            if(pending && tx_ready) pending<=0;
            if(rx_valid) begin
                if(!pending || tx_ready) begin pending_data<=rx_data;pending<=1; end
                else overrun<=1;
            end
        end
    end
endmodule
