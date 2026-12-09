`timescale 1ns/1ps

module uart_tx #(
    parameter int CLOCK_HZ=50000000, BAUD=115200,
    parameter int CLOCKS_PER_BIT=(CLOCK_HZ+BAUD/2)/BAUD
) (
    input logic clk, reset, data_valid,
    input logic [7:0] data,
    output wire data_ready,
    output logic tx, busy, done
);
    localparam int COUNT_W=$clog2(CLOCKS_PER_BIT);
    logic [COUNT_W-1:0] counter;
    logic [3:0] bit_index;
    logic [9:0] frame;
    wire last_cycle=busy && bit_index==9 && counter==CLOCKS_PER_BIT-1;
    assign data_ready=!reset && (!busy || last_cycle);

    // Latch a complete 8N1 frame; accept the next byte at the end of its stop bit.
    always_ff @(posedge clk) begin
        if(reset) begin
            tx<=1;busy<=0;done<=0;counter<=0;bit_index<=0;frame<='1;
        end else begin
            done<=last_cycle;
            if(data_valid && data_ready) begin
                frame<={1'b1,data,1'b0};tx<=0;busy<=1;counter<=0;bit_index<=0;
            end else if(busy) begin
                if(counter==CLOCKS_PER_BIT-1) begin
                    counter<=0;
                    if(bit_index==9) begin tx<=1;busy<=0; end
                    else begin bit_index<=bit_index+1'b1;tx<=frame[bit_index+1'b1]; end
                end else counter<=counter+1'b1;
            end
        end
    end
endmodule
