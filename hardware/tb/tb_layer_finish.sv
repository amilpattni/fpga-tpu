`timescale 1ns/1ps

module tb_layer_finish;
    parameter int VECTORS=336;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0,output_layer=0;
    logic [2:0] neuron_group=0;
    logic signed [31:0] totals [0:7];
    wire busy,done,error,outputs_valid;
    wire [7:0] lane_valid;
    wire [7:0] hidden [0:7];
    wire signed [31:0] scores [0:7];
    logic [519:0] vectors [0:VECTORS-1];
    layer_finish dut (.*);

    task reset_all;
        @(negedge clk);reset=1;start=0;
        @(posedge clk);#1;
        if(busy || done || outputs_valid || error || lane_valid) $fatal(1,"Reset");
        @(negedge clk);reset=0;
    endtask

    // Compare every output bit with independently generated Python arithmetic.
    task run_vector(input integer n);
        @(negedge clk);start=1;output_layer=vectors[n][0];neuron_group=vectors[n][3:1];
        for(int c=0;c<8;c++) totals[c]=vectors[n][8+32*c +: 32];
        @(posedge clk);#1;
        if(!busy || outputs_valid || error) $fatal(1,"Start");
        for(int age=1;age<=4;age++) begin
            @(negedge clk);start=(age==2);output_layer=~vectors[n][0];neuron_group=7;
            for(int c=0;c<8;c++) totals[c]='x;
            @(posedge clk);#1;
            if(error || done!==(age==4) || outputs_valid!==(age==4) || busy!==(age!=4))
                $fatal(1,"Timing n=%0d age=%0d",n,age);
        end
        for(int c=0;c<8;c++) begin
            if(lane_valid[c]!==(!vectors[n][0] || vectors[n][3:1]==0 || c<2)) $fatal(1,"Lane mask");
            if(vectors[n][0]) begin
                if(scores[c]!==vectors[n][264+32*c +: 32] || hidden[c]!==0)
                    $fatal(1,"Score n=%0d c=%0d",n,c);
            end else if(hidden[c]!==vectors[n][264+32*c +: 32] || scores[c]!==0)
                $fatal(1,"Hidden n=%0d c=%0d expected=%0d got=%0d",n,c,vectors[n][264+32*c +: 32],hidden[c]);
        end
        @(negedge clk);start=0;
        repeat(2) begin
            @(posedge clk);#1;
            if(busy || done || !outputs_valid) $fatal(1,"Retention status");
            for(int c=0;c<8;c++) begin
                if(vectors[n][0]) begin
                    if(scores[c]!==vectors[n][264+32*c +: 32]) $fatal(1,"Score retention");
                end else if(hidden[c]!==vectors[n][264+32*c +: 32]) $fatal(1,"Hidden retention");
            end
        end
    endtask
    initial begin
        $readmemh("../mem/finish_8/vectors.hex",vectors);
        reset_all();
        for(int n=0;n<VECTORS;n++) run_vector(n);
        @(negedge clk);start=1;output_layer=1;neuron_group=2;
        @(posedge clk);#1;if(!error || busy || done) $fatal(1,"Invalid group");
        @(negedge clk);start=0;
        @(posedge clk);#1;if(error) $fatal(1,"Error pulse");
        for(int phase=0;phase<4;phase++) begin
            @(negedge clk);start=1;output_layer=0;neuron_group=0;
            for(int c=0;c<8;c++) totals[c]=12345;
            @(posedge clk);#1;
            @(negedge clk);start=0;
            repeat(phase) @(negedge clk);
            reset_all();
            repeat(6) begin @(posedge clk);#1;if(done || outputs_valid || busy) $fatal(1,"Stale reset result"); end
        end
        run_vector(0);
        $display("PASS: layer finishing; %0d Python-reference groups, real MNIST totals, rounding, saturation, masks, reset, busy starts",VECTORS);
        $finish;
    end
    initial begin #1000000; $fatal(1,"Timeout"); end
endmodule
