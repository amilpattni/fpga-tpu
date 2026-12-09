`timescale 1ns/1ps

module tb_finish_path;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0,write_en=0,output_layer=0;
    logic [2:0] neuron_group=0;
    logic [9:0] write_address=0;
    logic [7:0] write_data=0;
    wire busy,done,error,outputs_valid;
    wire [7:0] lane_valid;
    wire [7:0] hidden [0:7];
    wire signed [31:0] scores [0:7];
    logic [7:0] pixels_ref [0:16*784-1];
    logic [7:0] hidden_ref [0:16*64-1];
    logic [31:0] scores_ref [0:16*10-1];
    logic [7:0] hidden_saved [0:63];
    finish_check_top dut (.*);
    task run_group(input integer layer,group);
        @(negedge clk);start=1;output_layer=layer;neuron_group=group;
        @(posedge clk);#1;if(!busy || error || outputs_valid) $fatal(1,"Start group");
        @(negedge clk);start=0;
        // Invalid busy requests must not replace the latched selection.
        repeat(2) @(negedge clk);
        start=1;output_layer=1;neuron_group=7;
        @(negedge clk);start=0;
        while(!done) begin @(posedge clk);#1;if(error) $fatal(1,"Path error"); end
        if(busy || !outputs_valid) $fatal(1,"Completion");
        if(lane_valid!==(layer && group==1 ? 8'h03 : 8'hff)) $fatal(1,"Mask");
    endtask

    // Testbench sequences the hardware groups; layer-2 inputs are actual RTL outputs.
    initial begin
        $readmemh("../mem/finish_8/pixels.hex",pixels_ref);
        $readmemh("../mem/finish_8/hidden.hex",hidden_ref);
        $readmemh("../mem/finish_8/scores.hex",scores_ref);
        @(negedge clk);reset=1;
        @(negedge clk);reset=0;
        for(int image=0;image<16;image++) begin
            for(int i=0;i<784;i++) begin
                @(negedge clk);write_en=1;write_address=i;write_data=pixels_ref[image*784+i];
            end
            @(negedge clk);write_en=0;
            for(int group=0;group<8;group++) begin
                run_group(0,group);
                for(int c=0;c<8;c++) begin
                    if(hidden[c]!==hidden_ref[image*64+group*8+c])
                        $fatal(1,"Hidden mismatch image=%0d node=%0d",image,group*8+c);
                    hidden_saved[group*8+c]=hidden[c];
                end
            end
            for(int i=0;i<64;i++) begin
                @(negedge clk);write_en=1;write_address=i;write_data=hidden_saved[i];
            end
            @(negedge clk);write_en=0;
            for(int group=0;group<2;group++) begin
                run_group(1,group);
                for(int c=0;c<8;c++) begin
                    if(group*8+c<10) begin
                        if(scores[c]!==scores_ref[image*10+group*8+c])
                            $fatal(1,"Score mismatch image=%0d node=%0d",image,group*8+c);
                    end else if(scores[c]!==0) $fatal(1,"Padded score");
                end
            end
        end
        $display("PASS: integrated 8x8 arithmetic; 16 real MNIST images, 1024 exact hidden integers and 160 exact final scores");
        $finish;
    end
    initial begin #10000000; $fatal(1,"Path timeout"); end
endmodule
