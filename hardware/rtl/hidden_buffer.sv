`timescale 1ns/1ps

// Packed group writes and synchronous chunk reads; RAM contents survive reset.
module hidden_buffer #(
    parameter int LANES=8, PIXEL_W=8, ADDR_W=3
) (
    input logic clk, reset, write_en, read_en,
    input logic [ADDR_W-1:0] write_address, read_address,
    input logic [LANES*PIXEL_W-1:0] write_data,
    output logic [LANES*PIXEL_W-1:0] read_data,
    output logic read_valid
);
    (* ramstyle="M9K" *) logic [LANES*PIXEL_W-1:0] memory [0:(1<<ADDR_W)-1];
    always_ff @(posedge clk) begin
        if(write_en && !reset) memory[write_address]<=write_data;
        read_data<=memory[read_address];
        read_valid<=!reset && read_en && !(write_en && write_address==read_address);
    end
endmodule
