`timescale 1ns/1ps

module pe #(
    parameter int PIXEL_W  = 8,
    parameter int WEIGHT_W = 8,
    parameter int SUM_W    = 32
) (
    input  logic                     clk,
    input  logic                     reset,

    input  logic signed [WEIGHT_W-1:0] weight_in,
    input  logic                      weight_valid_in,

    input  logic [PIXEL_W-1:0]         pixel_in,
    input  logic                      pixel_valid_in,
    input  logic signed [SUM_W-1:0]   psum_in,
    input  logic                      psum_valid_in,

    output logic [PIXEL_W-1:0]        pixel_out,
    output logic                     pixel_valid_out,
    output logic signed [SUM_W-1:0]  psum_out,
    output logic                     psum_valid_out
);

    // Default operands are signed 9-bit values, with an 18-bit product.
    localparam int OPERAND_W = (PIXEL_W + 1 > WEIGHT_W)
                            ? PIXEL_W + 1 : WEIGHT_W;
    localparam int PRODUCT_W = 2 * OPERAND_W;

    logic signed [PRODUCT_W-1:0] product_reg;
    logic signed [SUM_W-1:0] psum_reg;
    logic [PIXEL_W-1:0] pixel_reg;
    logic pixel_valid_reg;
    logic calculation_valid_reg;

    logic signed [OPERAND_W-1:0] pixel_signed;
    logic signed [OPERAND_W-1:0] weight_signed;
    logic signed [SUM_W-1:0] product_extended;

    // Preserve pixels 128..255 as positive and preserve negative weights.
    assign pixel_signed = $signed({1'b0, pixel_in});
    assign weight_signed = weight_in;
    assign product_extended = product_reg;

    always_ff @(posedge clk) begin
        if (reset) begin
            product_reg <= '0;
            psum_reg <= '0;
            pixel_reg <= '0;
            pixel_valid_reg <= 1'b0;
            calculation_valid_reg <= 1'b0;
            pixel_out <= '0;
            pixel_valid_out <= 1'b0;
            psum_out <= '0;
            psum_valid_out <= 1'b0;
        end else begin
            // Stage 1 consumes a matching pixel, weight, and partial sum.
            pixel_valid_reg <= pixel_valid_in;
            calculation_valid_reg <= pixel_valid_in && weight_valid_in && psum_valid_in;
            if (pixel_valid_in)
                pixel_reg <= pixel_in;
            if (pixel_valid_in && weight_valid_in && psum_valid_in) begin
                product_reg <= pixel_signed * weight_signed;
                psum_reg <= psum_in;
            end

            // Stage 2 uses the previous stage-1 registers on this same edge.
            pixel_out <= pixel_reg;
            pixel_valid_out <= pixel_valid_reg;
            psum_valid_out <= calculation_valid_reg;
            if (calculation_valid_reg)
                psum_out <= psum_reg + product_extended;
        end
    end

endmodule
