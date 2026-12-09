`timescale 1ns/1ps

module tb_uart_tx;
    localparam int CPB=434;
    logic clk=0;
    always #10 clk=~clk;
    logic reset=1,data_valid=0;
    logic [7:0] data=0;
    wire data_ready,tx,busy,done;
    integer tick=0,last_start=-100000,accepted=0,completed=0,age;
    logic [9:0] expected_frame='1;
    bit accept,complete;
    uart_tx dut (.*);

    // Independent waveform reference uses elapsed clocks, not DUT state/counters.
    always @(posedge clk) begin
        tick++;
        if(reset) begin last_start=-100000;expected_frame='1; end
        else begin
            accept=data_valid && data_ready;
            complete=(tick-last_start==10*CPB);
            if(complete) completed++;
            if(accept) begin
                if(tick-last_start<10*CPB) $fatal(1,"Early byte acceptance");
                last_start=tick;expected_frame={1'b1,data,1'b0};accepted++;
            end
            age=tick-last_start;
            #1;
            if(tx!==(age<10*CPB ? expected_frame[age/CPB] : 1'b1))
                $fatal(1,"TX bit length/order at age %0d",age);
            if(busy!==(age<10*CPB) || done!==complete) $fatal(1,"TX status");
        end
    end
    task send(input logic [7:0] value);
        bit took;
        @(negedge clk);data=value;data_valid=1;took=0;
        while(!took) begin @(posedge clk);took=data_ready;#2; end
    endtask
    initial begin
        repeat(4) @(negedge clk);reset=0;
        for(int n=0;n<256;n++) send(8'(n));
        @(negedge clk);data_valid=0;
        wait(!busy);repeat(4) @(negedge clk);
        if(accepted!=256 || completed!=256) $fatal(1,"Burst count");
        send(8'h55);
        // One-cycle invalid attempt while not ready must not replace the latched byte.
        repeat(20) @(negedge clk);
        data=8'hAA;data_valid=1;
        @(negedge clk);data_valid=0;
        wait(!busy);repeat(4) @(negedge clk);
        if(accepted!=257 || completed!=257) $fatal(1,"Busy attempt accepted");
        send(8'h81);repeat(100) @(negedge clk);data_valid=0;reset=1;
        repeat(4) @(negedge clk);reset=0;
        send(8'h3C);@(negedge clk);data_valid=0;
        wait(!busy);repeat(4) @(negedge clk);
        $display("PASS: UART TX; exact 434-clock bits, all values, back-to-back frames, input latching, busy attempt, done and reset");
        $finish;
    end
    initial begin #100000000;$fatal(1,"TX timeout");end
endmodule
