`timescale 1ns/1ps

module tb_uart_inference;
    // Byte boundary integration: real controller/core, with a backpressured TX sink.
    logic clk=0;
    always #10 clk=~clk;
    logic reset=1,rx_valid=0,framing_error=0;
    logic [7:0] rx_data=0;
    wire [7:0] tx_data,image_data;
    wire tx_valid,tx_ready,image_write,core_start,core_abort,core_write_ready;
    wire core_done,core_error,core_busy,outputs_valid,busy,error_pulse;
    wire [9:0] image_address;
    wire [3:0] predicted_digit;
    wire signed [31:0] scores [0:9];
    logic tx_done=0;
    logic hold_core_reset=0;
    integer tick=0;
    assign tx_ready=tick%4==0;
    always @(posedge clk) begin tick<=tick+1;tx_done<=tx_valid && tx_ready;end
    logic [7:0] pixels [0:12543];
    logic [31:0] expected_scores [0:159];
    logic [7:0] reply [0:47];
    integer launches=0,writes=0,checked=0;
    uart_inference_controller #(.BYTE_TIMEOUT_CYCLES(100),.CORE_TIMEOUT_CYCLES(2000)) dut (
        .clk(clk),.reset(reset),.rx_data(rx_data),.rx_valid(rx_valid),.framing_error(framing_error),
        .tx_data(tx_data),.tx_valid(tx_valid),.tx_ready(tx_ready),.tx_busy(1'b0),.tx_done(tx_done),
        .image_write(image_write),.image_address(image_address),.image_data(image_data),
        .core_start(core_start),.core_abort(core_abort),.core_write_ready(core_write_ready),
        .core_done(core_done),.core_error(core_error),.predicted_digit(predicted_digit),
        .scores(scores),.busy(busy),.error_pulse(error_pulse));
    inference_core core (.clk(clk),.reset(reset || core_abort || hold_core_reset),.start(core_start),
        .write_en(image_write),.write_address(image_address),.write_data(image_data),
        .write_ready(core_write_ready),.busy(core_busy),.done(core_done),.outputs_valid(outputs_valid),
        .error(core_error),.predicted_digit(predicted_digit),.scores(scores));

    function automatic [15:0] crc_byte(input [15:0] current,input [7:0] value);
        logic [15:0] work;
        work=current^{value,8'h00};
        for(int b=0;b<8;b++) work=work[15] ? (work<<1)^16'h1021 : work<<1;
        return work;
    endfunction
    always @(posedge clk) begin
        if(!reset) begin
            if(image_write) writes++;
            if(core_start) launches++;
        end
    end
    task send_byte(input logic [7:0] value);
        @(negedge clk);rx_valid=1;rx_data=value;
        @(negedge clk);rx_valid=0;
    endtask
    task send_request(input integer image,id,input bit corrupt);
        logic [15:0] crc;
        crc=crc_byte(crc_byte(16'hFFFF,1),8'(id));
        send_byte(8'h49);send_byte(8'h4D);send_byte(1);send_byte(8'(id));
        for(int p=0;p<784;p++) begin
            crc=crc_byte(crc,pixels[image*784+p]);send_byte(pixels[image*784+p]);
        end
        send_byte(crc[15:8]);send_byte(crc[7:0]^(corrupt ? 8'h01 : 8'h00));
    endtask
    task receive_response(input integer id,status,image);
        logic [15:0] crc;
        logic [31:0] value;
        logic signed [31:0] best;
        integer digit;
        for(int n=0;n<48;n++) begin
            bit taken;
            taken=0;
            while(!taken) begin
                @(posedge clk);
                if(tx_valid && tx_ready) begin reply[n]=tx_data;taken=1;end
            end
        end
        if(reply[0]!==8'h52 || reply[1]!==8'h53 || reply[2]!==1 || reply[3]!==8'(id) || reply[4]!==8'(status))
            $fatal(1,"Response header/status id=%0d got=%0d",id,reply[4]);
        crc=16'hFFFF;
        for(int n=2;n<46;n++) crc=crc_byte(crc,reply[n]);
        if({reply[46],reply[47]}!==crc) $fatal(1,"Response CRC");
        best=32'sh80000000;digit=0;
        for(int c=0;c<10;c++) begin
            value={reply[9+4*c],reply[8+4*c],reply[7+4*c],reply[6+4*c]};
            if(status==0) begin
                if(value!==expected_scores[image*10+c]) $fatal(1,"Score image=%0d node=%0d",image,c);
                if($signed(value)>best) begin best=$signed(value);digit=c;end
                checked++;
            end else if(value!==0) $fatal(1,"Error response score");
        end
        if(reply[5] !== (status==0 ? 8'(digit) : 8'hFF)) $fatal(1,"Predicted digit");
        repeat(4) @(negedge clk);
    endtask
    task reset_board;
        @(negedge clk);reset=1;rx_valid=0;framing_error=0;
        repeat(4) @(negedge clk);reset=0;
        repeat(4) @(negedge clk);
    endtask
    initial begin
        logic [15:0] known_crc;
        known_crc=16'hFFFF;
        for(int n=0;n<9;n++) known_crc=crc_byte(known_crc,8'h31+8'(n));
        if(known_crc!==16'h29B1) $fatal(1,"Standard CRC check vector");
        $readmemh("../mem/finish_8/pixels.hex",pixels);
        $readmemh("../mem/finish_8/scores.hex",expected_scores);
        reset_board();
        for(int image=0;image<16;image++) begin
            fork send_request(image,image,0);receive_response(image,0,image);join
        end
        if(launches!=16 || writes!=16*784) $fatal(1,"Valid image handling");
        fork send_request(0,40,1);receive_response(40,2,0);join
        if(launches!=16) $fatal(1,"Bad CRC launched inference");
        fork
            begin send_byte(8'h49);send_byte(8'h4D);send_byte(2);send_byte(41);end
            receive_response(41,1,0);
        join
        fork
            begin send_byte(8'h49);send_byte(8'h4D);send_byte(1);send_byte(42);send_byte(8'h99);end
            receive_response(42,4,0);
        join
        if(launches!=16) $fatal(1,"Malformed request launched inference");
        fork
            begin
                send_byte(8'h49);send_byte(8'h4D);send_byte(1);send_byte(46);
                @(negedge clk);framing_error=1;
                @(negedge clk);framing_error=0;
            end
            receive_response(46,3,0);
        join
        if(launches!=16) $fatal(1,"Framing error launched inference");
        fork send_request(1,43,0);receive_response(43,0,1);join
        // Reset partway through an image, then verify no stale pixels are consumed.
        send_byte(8'h49);send_byte(8'h4D);send_byte(1);send_byte(44);
        repeat(20) send_byte(8'hEE);
        reset_board();
        fork send_request(2,45,0);receive_response(45,0,2);join
        if(launches!=18 || checked!=180) $fatal(1,"Reset/recovery");
        // Fault injection: stall the core only after the full image was accepted.
        fork
            send_request(0,47,0);
            receive_response(47,5,0);
            begin wait(core_start);@(negedge clk);hold_core_reset=1;end
        join
        hold_core_reset=0;repeat(8) @(negedge clk);
        fork send_request(3,48,0);receive_response(48,0,3);join
        if(launches!=20 || checked!=190) $fatal(1,"Watchdog/recovery");
        $display("PASS: UART byte interface -> inference -> response; 19 good requests, 190 exact scores; CRC/version/framing/timeout rejection, core watchdog and reset recovery");
        $finish;
    end
    initial begin #1000000000;$fatal(1,"Protocol timeout");end
endmodule
