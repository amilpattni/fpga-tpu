`timescale 1ns/1ps

module tb_collector_path;
    parameter int ROWS=8,COLS=8,WEIGHT_ADDR_W=10;
    parameter REFERENCE_FILE="../mem/weights_8x8/reference_tiles.hex";
    localparam int K1=(784+ROWS-1)/ROWS, K2=(64+ROWS-1)/ROWS;
    localparam int G1=(64+COLS-1)/COLS, G2=(10+COLS-1)/COLS;
    localparam int COUNT_W=$clog2(K1+1);
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0,write_en=0;
    logic [9:0] write_address=0;
    logic [7:0] write_data=0;
    logic [COUNT_W-1:0] chunk_count=0;
    logic [WEIGHT_ADDR_W-1:0] weight_base=0;
    wire busy,done,error,totals_valid;
    wire signed [31:0] totals [0:COLS-1];
    wire signed [31:0] result_bottom [0:COLS-1];
    wire result_bottom_valid [0:COLS-1];
    logic [ROWS*COLS*8-1:0] reference_tiles [0:(1<<WEIGHT_ADDR_W)-1];
    logic [7:0] pixels [0:783];
    integer seen [0:COLS-1];
    integer checked=0;
    collector_check_top #(.ROWS(ROWS),.COLS(COLS),.WEIGHT_ADDR_W(WEIGHT_ADDR_W)) dut (.*);
    for(genvar c=0;c<COLS;c++) begin
        assign result_bottom[c]=dut.result_bottom[c];
        assign result_bottom_valid[c]=dut.result_bottom_valid[c];
    end

    task reset_all;
        @(negedge clk); reset=1; start=0; write_en=0;
        @(posedge clk); #1;
        if(busy || done || error || totals_valid) $fatal(1,"Reset status");
        @(negedge clk); reset=0;
    endtask

    task load_pixels(input integer count,salt);
        for(int i=0;i<784;i++) begin
            pixels[i]=(i<count) ? (i*37+salt)%256 : 0;
            @(negedge clk); write_en=1; write_address=i; write_data=pixels[i];
            @(posedge clk); #1;
        end
        @(negedge clk); write_en=0;
    endtask

    // Check pre-edge outputs as a real clocked collector would consume them.
    task run_group(input integer base,count);
        integer k;
        longint expected;
        longint group_sum [0:COLS-1];
        logic signed [7:0] w;
        bit want;
        for(int c=0;c<COLS;c++) begin seen[c]=0; group_sum[c]=0; end
        @(negedge clk); weight_base=base; chunk_count=count; start=1;
        @(posedge clk); #1;
        if(!busy || error || totals_valid) $fatal(1,"Command not accepted");
        @(negedge clk); start=0;
        for(int age=1;age<=count+2*(ROWS+COLS)+2;age++) begin
            @(posedge clk);
            for(int c=0;c<COLS;c++) begin
                k=age-(2*ROWS+2*c+2);
                want=(k>=0 && k<count);
                if(result_bottom_valid[c] !== want)
                    $fatal(1,"Timing mismatch age=%0d c=%0d k=%0d",age,c,k);
                if(want) begin
                    expected=0;
                    for(int r=0;r<ROWS;r++) begin
                        w=reference_tiles[base+k][8*(r*COLS+c) +: 8];
                        if(k*ROWS+r<784) expected+=longint'({1'b0,pixels[k*ROWS+r]})*longint'(w);
                    end
                    if(result_bottom[c] !== expected[31:0])
                        $fatal(1,"Wrong result base=%0d chunk=%0d col=%0d",base,k,c);
                    seen[c]++; checked++; group_sum[c]+=expected;
                end
            end
            #1;
            if(done !== (age==count+2*(ROWS+COLS)-1)) $fatal(1,"Done timing age=%0d",age);
            if(error) $fatal(1,"Unexpected command error");
            if(age>=count+2*(ROWS+COLS)-1) begin
                if(!totals_valid || busy) $fatal(1,"Group not finished");
                for(int c=0;c<COLS;c++)
                    if(totals[c] !== group_sum[c][31:0]) $fatal(1,"Total mismatch col=%0d",c);
            end else if(totals_valid) $fatal(1,"Premature group total");
            // Attempt to restart/change configuration during active work.
            @(negedge clk);
            start=(age==2);
            if(age==2) begin weight_base=0; chunk_count=1; end
        end
        start=0;
        for(int c=0;c<COLS;c++) if(seen[c]!=count) $fatal(1,"Missing chunk");
    endtask

    task invalid_command(input integer base,count);
        @(negedge clk); weight_base=base;chunk_count=count;start=1;
        @(posedge clk);#1;
        if(busy || !error || done) $fatal(1,"Invalid command accepted");
        @(negedge clk);start=0;
        @(posedge clk);#1;
        if(error) $fatal(1,"Error is not a pulse");
    endtask

    initial begin
        $readmemh(REFERENCE_FILE,reference_tiles);
        reset_all();
        load_pixels(784,17);
        for(int g=0;g<G1;g++) run_group(g*K1,K1);
        load_pixels(64,193);
        for(int g=0;g<G2;g++) run_group(G1*K1+g*K2,K2);
        run_group(0,1);
        invalid_command(0,0);
        invalid_command((1<<WEIGHT_ADDR_W)-1,2);
        if(K1+1<(1<<COUNT_W)) invalid_command(0,K1+1);
        // Abort active work, then verify the array and all delay valids drain.
        @(negedge clk);weight_base=0;chunk_count=K1;start=1;
        @(posedge clk);#1;
        @(negedge clk);start=0;
        repeat(6) @(posedge clk);
        reset_all();
        repeat(2*(ROWS+COLS)+4) begin
            @(posedge clk);#1;
            for(int c=0;c<COLS;c++) if(result_bottom_valid[c]) $fatal(1,"Stale result after reset");
            if(done || busy) $fatal(1,"Stale status after reset");
        end
        run_group(0,K2);
        $display("PASS: collector integration %0dx%0d; %0d trained-weight column results; both layers, busy starts, reset and invalid commands",ROWS,COLS,checked);
        $finish;
    end
    initial begin #1000000; $fatal(1,"Feeder timeout"); end
endmodule
