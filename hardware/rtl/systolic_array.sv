`timescale 1ns/1ps

// Parameterized PE grid; the caller supplies aligned inputs.
module systolic_array #(
    parameter int ROWS     = 4,
    parameter int COLS     = 4,
    parameter int PIXEL_W  = 8,
    parameter int WEIGHT_W = 8,
    parameter int SUM_W    = 32
) (
    input logic clk,
    input logic reset,

    // One pixel enters each ROW from the left edge.
    input logic [PIXEL_W-1:0] pixel_left [0:ROWS-1],
    input logic pixel_left_valid [0:ROWS-1],

    // One sum enters each COLUMN from above. Our inference feeder supplies zero.
    input logic signed [SUM_W-1:0] psum_top [0:COLS-1],
    input logic psum_top_valid [0:COLS-1],

    // A separate current weight for every PE, indexed [row][column].
    input logic signed [WEIGHT_W-1:0] weight_in [0:ROWS-1][0:COLS-1],
    input logic weight_valid_in [0:ROWS-1][0:COLS-1],

    // Each valid result is one ROWS-pixel contribution to a neuron.
    output wire signed [SUM_W-1:0] result_bottom [0:COLS-1],
    output wire result_bottom_valid [0:COLS-1]
);

    // 1. Horizontal connections: COLS PEs need COLS+1 connection positions.
    wire [PIXEL_W-1:0] pixel_bus [0:ROWS-1][0:COLS];
    wire pixel_valid_bus [0:ROWS-1][0:COLS];

    // 2. Vertical connections: ROWS PEs need ROWS+1 connection positions.
    wire signed [SUM_W-1:0] psum_bus [0:ROWS][0:COLS-1];
    wire psum_valid_bus [0:ROWS][0:COLS-1];

    // Declare elaboration indices here for Quartus Lite compatibility.
    genvar r, c;
    generate
        // 3. Attach the external inputs and outputs to the grid edges.
        for (r = 0; r < ROWS; r = r+1) begin : left_edge
            assign pixel_bus[r][0] = pixel_left[r];
            assign pixel_valid_bus[r][0] = pixel_left_valid[r];
        end
        for (c = 0; c < COLS; c = c+1) begin : vertical_edges
            assign psum_bus[0][c] = psum_top[c];
            assign psum_valid_bus[0][c] = psum_top_valid[c];
            assign result_bottom[c] = psum_bus[ROWS][c];
            assign result_bottom_valid[c] = psum_valid_bus[ROWS][c];
        end

        // 4. Generate creates ROWS*COLS physical PEs, all operating in parallel.
        for (r = 0; r < ROWS; r = r+1) begin : row_gen
            for (c = 0; c < COLS; c = c+1) begin : col_gen
                pe #(
                    .PIXEL_W(PIXEL_W),
                    .WEIGHT_W(WEIGHT_W),
                    .SUM_W(SUM_W)
                ) u_pe (
                    .clk(clk),
                    .reset(reset),
                    .weight_in(weight_in[r][c]),
                    .weight_valid_in(weight_valid_in[r][c]),

                    // LEFT -> this PE -> RIGHT. Neighbor uses this same wire.
                    .pixel_in(pixel_bus[r][c]),
                    .pixel_valid_in(pixel_valid_bus[r][c]),
                    .pixel_out(pixel_bus[r][c+1]),
                    .pixel_valid_out(pixel_valid_bus[r][c+1]),

                    // ABOVE -> this PE -> BELOW. No feedback to the top row.
                    .psum_in(psum_bus[r][c]),
                    .psum_valid_in(psum_valid_bus[r][c]),
                    .psum_out(psum_bus[r+1][c]),
                    .psum_valid_out(psum_valid_bus[r+1][c])
                );
            end
        end
    endgenerate

    // Registers and the two-stage latency live inside pe.sv. Nothing here adds a clock delay.
endmodule
