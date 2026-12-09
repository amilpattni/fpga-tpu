`timescale 1ns/1ps

module tb_inference_core;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0,write_en=0;
    logic [9:0] write_address=0;
    logic [7:0] write_data=0;
    wire busy,done,outputs_valid,error,write_ready;
    wire [3:0] predicted_digit;
    wire signed [31:0] scores [0:9];
    logic [7:0] pixels_ref [0:16*784-1], hidden_ref [0:16*64-1];
    logic signed [31:0] scores_ref [0:16*10-1];
    integer current_image=-1, stores=0, reference_cycles=0, runs=0;
    inference_core dut (.*);

    // Observe the actual RAM write interface without supplying hidden values.
    always @(posedge clk) begin
        if(!reset && current_image>=0 && dut.hidden_write) begin
            if(dut.group_index!=stores) $fatal(1,"Hidden write order");
            for(int c=0;c<8;c++)
                if(dut.hidden_write_data[8*c +: 8]!==hidden_ref[current_image*64+stores*8+c])
                    $fatal(1,"Hidden RAM data image=%0d node=%0d",current_image,stores*8+c);
            stores++;
        end
        if(!reset && current_image>=0 && dut.launch && dut.layer && stores!=8)
            $fatal(1,"Layer 2 launched before all hidden RAM writes");
    end

    task reset_all;
        @(negedge clk);reset=1;start=0;write_en=0;current_image=-1;
        @(posedge clk);#1;
        if(busy || done || outputs_valid || error || write_ready) $fatal(1,"Reset state");
        @(negedge clk);reset=0;
        repeat(4) begin @(posedge clk);#1;if(busy || done || outputs_valid || error) $fatal(1,"Stale reset"); end
    endtask
    task load_image(input integer image);
        for(int i=0;i<784;i++) begin
            @(negedge clk);if(!write_ready) $fatal(1,"Write not ready");
            write_en=1;write_address=i;write_data=pixels_ref[image*784+i];
        end
        @(negedge clk);write_en=0;
    endtask
    task run_image(input integer image);
        integer age,best;
        @(negedge clk);current_image=image;stores=0;start=1;
        @(posedge clk);#1;
        if(!busy || outputs_valid || done || write_ready) $fatal(1,"Start");
        age=0;
        while(!done && age<2000) begin
            @(negedge clk);start=(age==3);write_en=(age>=5 && age<10);
            write_address=0;write_data=255;
            @(posedge clk);#1;age++;
            if(error) $fatal(1,"Core error");
            if(!done && (!busy || outputs_valid || write_ready)) $fatal(1,"Premature idle");
        end
        if(!done || busy || !outputs_valid || stores!=8) $fatal(1,"Completion");
        if(reference_cycles==0) reference_cycles=age;
        if(age!=reference_cycles) $fatal(1,"Inconsistent inference latency");
        best=0;
        for(int c=0;c<10;c++) begin
            if(scores[c]!==scores_ref[image*10+c]) $fatal(1,"Score image=%0d digit=%0d",image,c);
            if(scores_ref[image*10+c]>scores_ref[image*10+best]) best=c;
        end
        if(predicted_digit!==4'(best)) $fatal(1,"Argmax");
        @(negedge clk);start=0;write_en=0;
        repeat(3) begin
            @(posedge clk);#1;
            if(done || busy || !outputs_valid) $fatal(1,"Retention status");
            for(int c=0;c<10;c++) if(scores[c]!==scores_ref[image*10+c]) $fatal(1,"Score retention");
        end
        current_image=-1;runs++;
    endtask
    initial begin
        $readmemh("../mem/finish_8/pixels.hex",pixels_ref);
        $readmemh("../mem/finish_8/hidden.hex",hidden_ref);
        $readmemh("../mem/finish_8/scores.hex",scores_ref);
        reset_all();
        for(int image=0;image<16;image++) begin load_image(image);run_image(image); end
        load_image(0);run_image(0);run_image(0);
        // Abort at different pipeline/layer stages; restart using preserved image RAM.
        for(int phase=0;phase<5;phase++) begin
            @(negedge clk);start=1;
            @(negedge clk);start=0;
            case(phase)
                0: repeat(30) @(negedge clk);
                1: wait(dut.finish_busy);
                2: wait(dut.hidden_write);
                3: wait(dut.layer && dut.collect_busy);
                4: wait(dut.state==dut.SCAN);
            endcase
            reset_all();run_image(0);
        end
        $display("PASS: automatic 8x8 inference; %0d runs, %0d cycles each; exact hidden RAM writes, scores, argmax, busy requests, reset/restart",runs,reference_cycles);
        $finish;
    end
    initial begin #10000000;$fatal(1,"Timeout");end
endmodule
