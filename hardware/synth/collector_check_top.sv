`timescale 1ns/1ps

// Integrated data path with complete, unbiased neuron-group totals.
module collector_check_top #(
    parameter int ROWS=8, COLS=8, WEIGHT_ADDR_W=10,
    parameter int MAX_CHUNKS=(784+ROWS-1)/ROWS,
    parameter int COUNT_W=$clog2(MAX_CHUNKS+1)
) (
    input logic clk, reset, start, write_en,
    input logic [9:0] write_address,
    input logic [7:0] write_data,
    input logic [COUNT_W-1:0] chunk_count,
    input logic [WEIGHT_ADDR_W-1:0] weight_base,
    output wire busy, done, error, totals_valid,
    output wire signed [31:0] totals [0:COLS-1]
);
    wire feed_busy, feed_done, feed_error, collect_busy, collect_error;
    wire signed [31:0] result_bottom [0:COLS-1];
    wire result_bottom_valid [0:COLS-1];
    wire request=start && !busy;
    wire accept=request && chunk_count!=0 && chunk_count<=MAX_CHUNKS &&
        ({1'b0,weight_base}+{1'b0,chunk_count}) <= (2**WEIGHT_ADDR_W);
    assign busy=feed_busy || collect_busy;
    assign error=feed_error || collect_error;

    feeder_check_top #(.ROWS(ROWS),.COLS(COLS),.WEIGHT_ADDR_W(WEIGHT_ADDR_W)) path (
        .clk(clk),.reset(reset),.start(request),.write_en(write_en && !busy),
        .write_address(write_address),.write_data(write_data),
        .chunk_count(chunk_count),.weight_base(weight_base),
        .busy(feed_busy),.done(feed_done),.error(feed_error),
        .result_bottom(result_bottom),.result_bottom_valid(result_bottom_valid));
    result_collector #(.COLS(COLS),.MAX_CHUNKS(MAX_CHUNKS)) collector (
        .clk(clk),.reset(reset),.start(accept),.chunk_count(chunk_count),
        .result_bottom(result_bottom),.result_bottom_valid(result_bottom_valid),
        .busy(collect_busy),.done(done),.error(collect_error),
        .totals_valid(totals_valid),.totals(totals));
endmodule
