`timescale 1ns/1ps

// Byte writes and parallel chunk reads; load the full input before inference.
module input_buffer #(
    parameter int PIXEL_COUNT = 784,
    parameter int LANES = 8,
    parameter int PIXEL_W = 8,
    parameter int WRITE_ADDR_W = (PIXEL_COUNT > 1) ? $clog2(PIXEL_COUNT) : 1,
    parameter int READ_ADDR_W = ((PIXEL_COUNT+LANES-1)/LANES > 1)
                              ? $clog2((PIXEL_COUNT+LANES-1)/LANES) : 1
) (
    input logic clk,
    input logic reset,
    input logic write_en,
    input logic [WRITE_ADDR_W-1:0] write_address,
    input logic [PIXEL_W-1:0] write_data,
    input logic read_en,
    input logic [READ_ADDR_W-1:0] read_address,
    output wire [LANES*PIXEL_W-1:0] read_data,
    output logic read_valid
);
    localparam int CHUNKS = (PIXEL_COUNT+LANES-1)/LANES;
    localparam int DEPTH = 1 << READ_ADDR_W;
    wire accept_write = write_en && !reset && (write_address < PIXEL_COUNT);
    wire [WRITE_ADDR_W-1:0] write_chunk = WRITE_ADDR_W'(write_address / LANES);

    // Validate each read and reject simultaneous writes to the same chunk.
    always_ff @(posedge clk) begin
        read_valid <= !reset && read_en && (read_address < CHUNKS)
                      && !(accept_write && (write_chunk == read_address));
    end

    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane+1) begin : bank
            // Consecutive pixels occupy consecutive banks for parallel reads.
            (* ramstyle = "M9K" *) logic [PIXEL_W-1:0] memory [0:DEPTH-1];
            logic [PIXEL_W-1:0] read_pixel;
            always_ff @(posedge clk) begin
                if (accept_write && (write_address % LANES == lane))
                    memory[write_chunk] <= write_data;
                // Synchronous read: address before edge N -> data after edge N.
                read_pixel <= memory[read_address];
            end

            // Pack lane 0 into the low bits and zero unused final-chunk lanes.
            if ((PIXEL_COUNT % LANES != 0) && (lane >= PIXEL_COUNT % LANES)) begin : padding
                logic last_chunk;
                always_ff @(posedge clk) last_chunk <= (read_address == CHUNKS-1);
                assign read_data[lane*PIXEL_W +: PIXEL_W] =
                    last_chunk ? '0 : read_pixel;
            end else begin : full_lane
                assign read_data[lane*PIXEL_W +: PIXEL_W] = read_pixel;
            end
        end
    endgenerate
endmodule
