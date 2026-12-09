`timescale 1ns/1ps

module tb_result_collector;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0;
    logic [6:0] chunk_count=0;
    logic signed [31:0] result_bottom [0:7];
    logic result_bottom_valid [0:7];
    wire busy,done,error,totals_valid;
    wire signed [31:0] totals [0:7];
    longint expected [0:7];
    integer sent [0:7];
    result_collector dut (.*);

    task idle;
        for(int c=0;c<8;c++) begin result_bottom_valid[c]=0; result_bottom[c]='x; end
    endtask
    task reset_all;
        @(negedge clk);reset=1;start=0;idle();
        @(posedge clk);#1;
        if(busy || done || totals_valid || error) $fatal(1,"Reset status");
        for(int c=0;c<8;c++) if(totals[c]!==0) $fatal(1,"Reset total");
        @(negedge clk);reset=0;
    endtask

    // Skewed columns, validity gaps, signed extremes and repeated groups.
    task run_group(input integer count,mode);
        bit all_finished;
        for(int c=0;c<8;c++) begin expected[c]=0;sent[c]=0; end
        @(negedge clk);start=1;chunk_count=count;idle();
        @(posedge clk);#1;
        if(!busy || totals_valid || error) $fatal(1,"Start");
        all_finished=0;
        for(int t=0;t<count*3+25 && !all_finished;t++) begin
            @(negedge clk);start=(t==1);chunk_count=1;idle();
            for(int c=0;c<8;c++) begin
                if(t>=2*c && (t+c)%3!=0 && sent[c]<count) begin
                    result_bottom_valid[c]=1;
                    case(mode)
                        0: result_bottom[c]=(sent[c]*12345-c*99999);
                        1: result_bottom[c]=sent[c]%2 ? 32'sh80000000 : 32'sh7fffffff;
                        default: result_bottom[c]=0;
                    endcase
                    expected[c]+=$signed(result_bottom[c]);sent[c]++;
                end else if(sent[c]==count) begin
                    result_bottom_valid[c]=1;result_bottom[c]=123;
                end
            end
            all_finished=1;
            for(int c=0;c<8;c++) if(sent[c]!=count) all_finished=0;
            @(posedge clk);#1;
            for(int c=0;c<8;c++)
                if(totals[c]!==expected[c][31:0]) $fatal(1,"Accumulator mismatch t=%0d c=%0d",t,c);
            if(error || totals_valid!==all_finished || busy===all_finished) $fatal(1,"Completion state");
            if(all_finished) begin
                if(!done) $fatal(1,"Missing done");
            end else if(done) $fatal(1,"Early done");
        end
        if(!all_finished) $fatal(1,"Group did not finish");
        @(negedge clk);start=0;idle();
        repeat(3) begin
            @(posedge clk);#1;
            if(done || busy || !totals_valid) $fatal(1,"Total retention status");
            for(int c=0;c<8;c++) if(totals[c]!==expected[c][31:0]) $fatal(1,"Total not held");
        end
    endtask

    initial begin
        idle();reset_all();
        run_group(98,0);run_group(8,1);run_group(1,2);
        for(int n=0;n<2;n++) begin
            @(negedge clk);start=1;chunk_count=n ? 99 : 0;
            @(posedge clk);#1;
            if(!error || busy || done) $fatal(1,"Invalid count");
            @(negedge clk);start=0;
            @(posedge clk);#1;if(error) $fatal(1,"Error pulse");
        end
        @(negedge clk);start=1;chunk_count=98;
        @(posedge clk);#1;
        @(negedge clk);start=0;
        for(int c=0;c<8;c++) begin result_bottom[c]=-77;result_bottom_valid[c]=1; end
        repeat(4) @(negedge clk);
        reset_all();run_group(8,0);
        $display("PASS: 8-column collector; signed sums, wraparound, gaps, skew, extras, busy start, invalid counts, reset and retention");
        $finish;
    end
    initial begin #100000; $fatal(1,"Collector timeout"); end
endmodule
