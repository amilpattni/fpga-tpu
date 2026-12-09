`timescale 1ns/1ps

module tb_uart_echo;
    localparam real BIT_NS=1000000000.0/115200;
    logic clk=0;
    always #10 clk=~clk;
    logic reset=1,rx=1;
    wire tx,overrun,framing_error;
    integer checked=0;
    real input_period=BIT_NS;
    bit allow_overrun=0;
    uart_echo_check_top dut (.*);
    task send_byte(input logic [7:0] value);
        rx=0;#(input_period);
        for(int b=0;b<8;b++) begin rx=value[b];#(input_period);end
        rx=1;#(input_period);
    endtask
    task receive_byte(input logic [7:0] expected);
        logic [7:0] actual;
        @(negedge tx);#(BIT_NS/2);
        if(tx!==0) $fatal(1,"Echo start");
        for(int b=0;b<8;b++) begin #(BIT_NS);actual[b]=tx;end
        #(BIT_NS);
        if(tx!==1 || actual!==expected) $fatal(1,"Echo mismatch %0d",checked);
        checked++;
    endtask
    always @(posedge clk) if(!reset && (framing_error || (overrun && !allow_overrun))) $fatal(1,"Echo error flag");
    initial begin
        repeat(4) @(negedge clk);reset=0;#3.37;
        fork
            for(int n=0;n<256;n++) send_byte(8'(n));
            for(int n=0;n<256;n++) receive_byte(8'(n));
        join
        #(BIT_NS*2);
        if(checked!=256 || overrun) $fatal(1,"Echo count");
        // Deliberately receive faster than TX can sustain; flag the finite buffer limit.
        allow_overrun=1;input_period=BIT_NS*0.98;
        for(int n=0;n<160;n++) send_byte(8'(n));
        #(BIT_NS*2);
        if(!overrun) $fatal(1,"Overrun was not reported");
        @(negedge clk);reset=1;rx=1;
        repeat(4) @(negedge clk);reset=0;allow_overrun=0;input_period=BIT_NS;
        #(BIT_NS);
        if(overrun) $fatal(1,"Overrun did not reset");
        fork send_byte(8'hA5);receive_byte(8'hA5);join
        $display("PASS: UART echo; 256 continuous PC-style frames, independent TX decoder, intentional overload flag and reset recovery");
        $finish;
    end
    initial begin #100000000;$fatal(1,"Echo timeout");end
endmodule
