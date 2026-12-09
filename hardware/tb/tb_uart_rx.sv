`timescale 1ns/1ps

module tb_uart_rx;
    localparam real BIT_NS=1000000000.0/115200;
    logic clk=0;
    always #10 clk=~clk;
    logic reset=1,rx=1;
    wire [7:0] data;
    wire data_valid,framing_error;
    logic [7:0] expected [0:1023];
    integer queued=0,received=0,errors=0;
    bit previous_valid=0;
    uart_rx dut (.*);

    always @(posedge clk) begin
        #1;
        if(reset) previous_valid=0;
        else begin
            if(data_valid) begin
                if(previous_valid || received>=queued || data!==expected[received])
                    $fatal(1,"RX byte/pulse mismatch at %0d",received);
                received++;
            end
            if(framing_error) errors++;
            if(framing_error && data_valid) $fatal(1,"Invalid stop accepted");
            previous_valid=data_valid;
        end
    end
    task send_byte(input logic [7:0] value,input real period,input bit bad_stop);
        rx=0;#(period);
        for(int b=0;b<8;b++) begin rx=value[b];#(period);end
        rx=!bad_stop;#(period);
    endtask
    task good_byte(input logic [7:0] value,input real period);
        expected[queued]=value;queued++;
        send_byte(value,period,0);
    endtask
    initial begin
        repeat(4) @(negedge clk);reset=0;#3.17;
        for(int n=0;n<256;n++) good_byte(8'(n),BIT_NS);
        for(int n=0;n<32;n++) good_byte(8'(n*37+9),BIT_NS*0.98);
        for(int n=0;n<32;n++) good_byte(8'(n*19+7),BIT_NS*1.02);
        #(BIT_NS);
        if(received!=queued || errors) $fatal(1,"Nominal/drift reception");
        // Reject a short false start and a bad stop; a held-low break reports once.
        rx=0;#100;rx=1;#(BIT_NS*2);
        send_byte(8'h37,BIT_NS,1);#(BIT_NS*4);
        if(errors!=1 || received!=queued) $fatal(1,"Framing/break recovery");
        rx=1;#(BIT_NS*2);good_byte(8'hA5,BIT_NS);
        // Reset in the middle of reception, then accept a fresh frame.
        rx=0;#(BIT_NS*2);@(negedge clk);reset=1;rx=1;
        repeat(4) @(negedge clk);reset=0;#(BIT_NS);
        good_byte(8'h5A,BIT_NS);#(BIT_NS);
        if(received!=queued || errors!=1) $fatal(1,"RX final counts");
        $display("PASS: UART RX %0d bytes; all values, continuous frames, +/-2%% baud drift, false start, framing error, break and reset",received);
        $finish;
    end
    initial begin #100000000;$fatal(1,"RX timeout");end
endmodule
