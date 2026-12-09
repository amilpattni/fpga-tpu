`timescale 1ns/1ps

module tb_weight_roms;
    parameter int ROWS = 8;
    parameter int COLS = 8;
    parameter int ADDR_W = 10;
    parameter REFERENCE_FILE = "../mem/weights_8x8/reference_tiles.hex";
    localparam int DIAGONALS = ROWS+COLS-1;
    localparam int DEPTH = 1<<ADDR_W;
    logic clk = 0;
    always #5 clk = ~clk;
    logic reset = 1;
    logic [ADDR_W-1:0] address [0:DIAGONALS-1];
    logic read_valid [0:DIAGONALS-1];
    wire signed [7:0] weight_out [0:ROWS-1][0:COLS-1];
    wire weight_valid [0:ROWS-1][0:COLS-1];
    logic [ROWS*COLS*8-1:0] reference_tiles [0:DEPTH-1];
    logic [7:0] previous_data [0:ROWS-1][0:COLS-1];
    logic previous_valid [0:ROWS-1][0:COLS-1];
    integer checked_weights = 0;
    weight_roms dut (.*);

    initial begin
        $readmemh(REFERENCE_FILE, reference_tiles);
        for (int d=0; d<DIAGONALS; d++) begin
            address[d] = 0;
            read_valid[d] = 0;
        end
        @(posedge clk);
        #1;
        // Check every address in every bank against independently packed tiles.
        for (int step=0; step<DEPTH+32; step++) begin
            @(negedge clk);
            for (int r=0; r<ROWS; r++)
                for (int c=0; c<COLS; c++) begin
                    previous_data[r][c] = weight_out[r][c];
                    previous_valid[r][c] = weight_valid[r][c];
                end
            reset = step == DEPTH+5;
            for (int d=0; d<DIAGONALS; d++) begin
                address[d] = (step+17*d) % DEPTH;
                read_valid[d] = step<DEPTH || ((step+d)%3 != 0);
            end
            #1;
            for (int r=0; r<ROWS; r++)
                for (int c=0; c<COLS; c++)
                    if (weight_out[r][c] !== previous_data[r][c] ||
                        weight_valid[r][c] !== previous_valid[r][c])
                        $fatal(1,"ROM output changed without a rising clock");
            @(posedge clk);
            #1;
            for (int r=0; r<ROWS; r++)
                for (int c=0; c<COLS; c++) begin
                    if (weight_valid[r][c] !== (!reset && read_valid[r+c]))
                        $fatal(1,"ROM valid/reset timing mismatch");
                    if (weight_valid[r][c]) begin
                        if (weight_out[r][c] !== reference_tiles[address[r+c]][8*(r*COLS+c) +: 8])
                            $fatal(1,"Wrong weight: row=%0d col=%0d address=%0d",r,c,address[r+c]);
                        checked_weights++;
                    end
                end
        end
        $display("PASS: ROM %0dx%0d, every address checked; %0d valid weights; synchronous reads, gaps and reset",ROWS,COLS,checked_weights);
        $finish;
    end
    initial begin
        #1000000;
        $fatal(1,"ROM test timeout");
    end
endmodule
