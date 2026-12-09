`timescale 1ns/1ps

// Observation only: capture an actual RTL prediction for the interactive walkthrough.
module tb_inference_trace;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0,start=0,write_en=0;
    logic [9:0] write_address=0;
    logic [7:0] write_data=0;
    wire busy,done,outputs_valid,error,write_ready;
    wire [3:0] predicted_digit;
    wire signed [31:0] scores [0:9];
    logic [7:0] pixels [0:12543];
    wire sample_valid [0:63], sum_valid [0:63];
    wire [7:0] sample_pixel [0:63];
    wire signed [7:0] sample_weight [0:63];
    wire signed [31:0] sample_sum [0:63], output_sum [0:63];
    integer file,counter=0,comma;
    inference_core dut (.*);
    genvar r,c;
    generate for(r=0;r<8;r=r+1) begin : row
        for(c=0;c<8;c=c+1) begin : col
            assign sample_valid[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.pixel_valid_in &&
                dut.array.row_gen[r].col_gen[c].u_pe.weight_valid_in &&
                dut.array.row_gen[r].col_gen[c].u_pe.psum_valid_in;
            assign sample_pixel[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.pixel_in;
            assign sample_weight[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.weight_in;
            assign sample_sum[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.psum_in;
            assign output_sum[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.psum_out;
            assign sum_valid[8*r+c]=dut.array.row_gen[r].col_gen[c].u_pe.psum_valid_out;
        end
    end endgenerate

    task capture;
        $fwrite(file,"{\"c\":%0d,\"pre\":[%0d,%0d,%0d,%0d],\"launch\":%0d,\"read\":%0d,\"address\":%0d,\"ram_valid\":%0d,\"ram_data\":\"%h\",\"write_hidden\":%0d,\"weights\":[",
            counter,dut.state,dut.layer,dut.group_index,dut.feeder.tick,dut.launch,
            dut.input_read,dut.input_address,dut.input_valid,dut.input_data,dut.hidden_write);
        for(int d=0;d<15;d++)
            $fwrite(file,"%s%0d",d ? "," : "",dut.weight_read[d] ? int'(dut.weight_address[d]) : -1);
        $fwrite(file,"],\"take\":[");comma=0;
        for(int i=0;i<64;i++) if(sample_valid[i]) begin
            $fwrite(file,"%s[%0d,%0d,%0d,%0d]",comma ? "," : "",i,sample_pixel[i],sample_weight[i],sample_sum[i]);comma=1;
        end
        $fwrite(file,"],\"collect\":[");
        for(int i=0;i<8;i++)
            $fwrite(file,"%s%0d",i ? "," : "",dut.result_bottom_valid[i] ? 1 : 0);
        #1;
        $fwrite(file,"],\"post\":[%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d],\"counts\":[",
            dut.state,dut.layer,dut.group_index,dut.collect_done,dut.finish.state,
            dut.finish_done,busy,done,outputs_valid);
        for(int i=0;i<8;i++) $fwrite(file,"%s%0d",i ? "," : "",dut.collector.received[i]);
        $fwrite(file,"],\"totals\":[");
        for(int i=0;i<8;i++) $fwrite(file,"%s%0d",i ? "," : "",dut.totals[i]);
        $fwrite(file,"],\"hidden\":[");
        for(int i=0;i<8;i++) $fwrite(file,"%s%0d",i ? "," : "",dut.hidden[i]);
        $fwrite(file,"],\"scores\":[");
        for(int i=0;i<10;i++) $fwrite(file,"%s%0d",i ? "," : "",scores[i]);
        $fwrite(file,"],\"give\":[");comma=0;
        for(int i=0;i<64;i++) if(sum_valid[i]) begin
            $fwrite(file,"%s[%0d,%0d]",comma ? "," : "",i,output_sum[i]);comma=1;
        end
        $fwrite(file,"],\"digit\":%0d}\n",predicted_digit);
        if(error) $fatal(1,"Error during trace");
    endtask
    initial begin
        $readmemh("../mem/finish_8/pixels.hex",pixels);
        file=$fopen("../build/sim/inference/trace.jsonl","w");
        if(!file) $fatal(1,"Cannot open trace");
        @(negedge clk);reset=1;
        @(negedge clk);reset=0;
        for(int i=0;i<784;i++) begin
            @(negedge clk);write_en=1;write_address=i;write_data=pixels[i];
        end
        @(negedge clk);write_en=0;start=1;
        @(posedge clk);capture();
        @(negedge clk);start=0;
        while(!done && counter<1300) begin
            counter++;@(posedge clk);capture();@(negedge clk);
        end
        if(!done || counter!=1201) $fatal(1,"Trace completion");
        $fclose(file);$display("PASS: captured all 1202 prediction edges including start");$finish;
    end
    initial begin #1000000;$fatal(1,"Trace timeout");end
endmodule
