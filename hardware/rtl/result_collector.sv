`timescale 1ns/1ps

module result_collector #(
    parameter int COLS=8, SUM_W=32, MAX_CHUNKS=98,
    parameter int COUNT_W=$clog2(MAX_CHUNKS+1)
) (
    input logic clk, reset, start,
    input logic [COUNT_W-1:0] chunk_count,
    input wire signed [SUM_W-1:0] result_bottom [0:COLS-1],
    input wire result_bottom_valid [0:COLS-1],
    output logic busy, done, error, totals_valid,
    output logic signed [SUM_W-1:0] totals [0:COLS-1]
);
    logic [COUNT_W-1:0] target;
    logic [COUNT_W-1:0] received [0:COLS-1];
    wire [COLS-1:0] finished;
    genvar c;

    // Include results sampled on this edge when deciding whether all columns finish.
    generate for(c=0;c<COLS;c=c+1) begin : completion
        assign finished[c]=(received[c]==target) ||
            (result_bottom_valid[c] && received[c]==target-1'b1);
    end endgenerate

    // Independent column accumulators accept one signed chunk result per clock.
    integer i;
    always_ff @(posedge clk) begin
        if(reset) begin
            busy<=0; done<=0; error<=0; totals_valid<=0; target<=0;
            for(i=0;i<COLS;i=i+1) begin totals[i]<='0; received[i]<='0; end
        end else begin
            done<=0; error<=0;
            if(!busy) begin
                if(start) begin
                    if(chunk_count==0 || chunk_count>MAX_CHUNKS) error<=1;
                    else begin
                        busy<=1; totals_valid<=0; target<=chunk_count;
                        for(i=0;i<COLS;i=i+1) begin totals[i]<='0; received[i]<='0; end
                    end
                end
            end else begin
                for(i=0;i<COLS;i=i+1) begin
                    if(result_bottom_valid[i] && received[i]<target) begin
                        totals[i]<=totals[i]+result_bottom[i];
                        received[i]<=received[i]+1'b1;
                    end
                end
                if(&finished) begin busy<=0; done<=1; totals_valid<=1; end
            end
        end
    end
endmodule
