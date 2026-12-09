`timescale 1ns/1ps

// Integration check: buffer + feeder + trained weight ROMs + array.
module feeder_check_top #(
    parameter int ROWS=8, COLS=8,
    parameter int WEIGHT_ADDR_W=10,
    parameter int INPUT_ADDR_W=$clog2((784+ROWS-1)/ROWS),
    parameter int COUNT_W=$clog2((784+ROWS-1)/ROWS+1)
) (
    input logic clk,reset,start,write_en,
    input logic [9:0] write_address,
    input logic [7:0] write_data,
    input logic [COUNT_W-1:0] chunk_count,
    input logic [WEIGHT_ADDR_W-1:0] weight_base,
    output wire busy,done,error,
    output wire signed [31:0] result_bottom [0:COLS-1],
    output wire result_bottom_valid [0:COLS-1]
);
    wire [INPUT_ADDR_W-1:0] input_address;
    wire input_read,input_valid;
    wire [ROWS*8-1:0] input_data;
    wire [WEIGHT_ADDR_W-1:0] weight_address [0:ROWS+COLS-2];
    wire weight_read [0:ROWS+COLS-2];
    wire signed [7:0] weight_in [0:ROWS-1][0:COLS-1];
    wire weight_valid_in [0:ROWS-1][0:COLS-1];
    wire [7:0] pixel_left [0:ROWS-1];
    wire pixel_left_valid [0:ROWS-1];
    wire signed [31:0] psum_top [0:COLS-1];
    wire psum_top_valid [0:COLS-1];

    input_buffer #(.LANES(ROWS)) pixels (
        .clk(clk),.reset(reset),.write_en(write_en && !busy),
        .write_address(write_address),.write_data(write_data),
        .read_en(input_read),.read_address(input_address),
        .read_data(input_data),.read_valid(input_valid));
    weight_roms weights (
        .clk(clk),.reset(reset),.address(weight_address),.read_valid(weight_read),
        .weight_out(weight_in),.weight_valid(weight_valid_in));
    stream_feeder #(.ROWS(ROWS),.COLS(COLS),.WEIGHT_ADDR_W(WEIGHT_ADDR_W)) feeder (.*);
    systolic_array #(.ROWS(ROWS),.COLS(COLS)) array (.*);
endmodule
