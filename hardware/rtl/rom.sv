`timescale 1ns/1ps

// Generic synchronous ROM; word width, depth and initialization file are configurable.
module rom #(
    parameter int WIDTH = 8,
    parameter int ADDR_W = 10,
    parameter INIT_FILE = ""
) (
    input logic clk,
    input logic reset,
    input logic [ADDR_W-1:0] address,
    input logic read_valid,
    output logic [WIDTH-1:0] data_out,
    output logic data_valid
);
    // A power-of-two physical depth avoids unused-address initialization warnings.
    (* ramstyle = "M9K" *) logic [WIDTH-1:0] memory [0:(1<<ADDR_W)-1];
    initial $readmemh(INIT_FILE, memory);

    // Address before edge N -> data/valid AFTER edge N. A PE consumes it at N+1.
    always_ff @(posedge clk) begin
        data_out <= memory[address];
        if (reset) data_valid <= 1'b0;
        else       data_valid <= read_valid;
    end
endmodule
