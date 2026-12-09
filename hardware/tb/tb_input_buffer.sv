`timescale 1ns/1ps

module tb_input_buffer;
    parameter int PIXEL_COUNT = 784;
    parameter int LANES = 8;
    localparam int CHUNKS = (PIXEL_COUNT+LANES-1)/LANES;
    localparam int WRITE_ADDR_W = PIXEL_COUNT>1 ? $clog2(PIXEL_COUNT) : 1;
    localparam int READ_ADDR_W = CHUNKS>1 ? $clog2(CHUNKS) : 1;
    logic clk=0;
    always #5 clk=~clk;
    logic reset=0, write_en=0, read_en=0;
    logic [WRITE_ADDR_W-1:0] write_address=0;
    logic [7:0] write_data=0;
    logic [READ_ADDR_W-1:0] read_address=0;
    wire [LANES*8-1:0] read_data;
    wire read_valid;
    // Ordinary byte array reference, independent of the DUT's bank organization.
    logic [7:0] reference_pixels [0:PIXEL_COUNT-1];
    integer checks=0, reads=0, collisions=0;
    integer seed=32'h1baff123, unused_random;
    input_buffer #(.PIXEL_COUNT(PIXEL_COUNT), .LANES(LANES)) dut (.*);

    task cycle(input bit rst, we, input integer wa, wd, input bit re, input integer ra);
        logic [LANES*8-1:0] expected_data, old_data;
        bit expected_valid, old_valid, accepted_write;
        integer index;
        @(negedge clk);
        old_data=read_data;
        old_valid=read_valid;
        reset=rst; write_en=we; write_address=wa; write_data=wd;
        read_en=re; read_address=ra;
        accepted_write=we && !rst && write_address<PIXEL_COUNT;
        expected_valid=!rst && re && read_address<CHUNKS
                       && !(accepted_write && write_address/LANES==read_address);
        expected_data='0;
        if (expected_valid)
            for (int lane=0; lane<LANES; lane++) begin
                index=read_address*LANES+lane;
                if (index<PIXEL_COUNT) expected_data[lane*8 +: 8]=reference_pixels[index];
            end
        #1;
        if (read_data !== old_data || read_valid !== old_valid)
            $fatal(1,"Output changed without rising clock");
        @(posedge clk);
        #1;
        if (read_valid !== expected_valid) $fatal(1,"Read valid mismatch at check %0d",checks);
        if (expected_valid) begin
            if (read_data !== expected_data)
                $fatal(1,"Pixel ordering/content mismatch chunk %0d expected=%h got=%h",read_address,expected_data,read_data);
            reads++;
        end
        if (accepted_write) reference_pixels[write_address]=write_data;
        if (accepted_write && re && write_address/LANES==read_address) collisions++;
        checks++;
    endtask

    initial begin
        unused_random=$urandom(seed);
        cycle(1,0,0,0,0,0);
        // Reverse-order writes verify address-based storage.
        for (int i=PIXEL_COUNT-1; i>=0; i--) cycle(0,1,i,(i*37+128)%256,0,0);
        for (int c=0; c<CHUNKS; c++) cycle(0,0,0,0,1,c);
        for (int c=CHUNKS-1; c>=0; c--) cycle(0,0,0,0,1,c);
        cycle(0,0,0,0,0,0);

        // Reset suppresses writing and reading, but must preserve stored bytes.
        cycle(1,1,0,99,1,0);
        for (int c=0; c<CHUNKS; c++) cycle(0,0,0,0,1,c);
        // Same chunk is invalid even if a different lane is being written.
        cycle(0,1,0,255,1,0);
        cycle(0,0,0,0,1,0);
        if (PIXEL_COUNT>1) cycle(0,1,1,0,1,0);
        if (CHUNKS>1) cycle(0,1,0,17,1,CHUNKS-1);
        if (PIXEL_COUNT < (1<<WRITE_ADDR_W)) cycle(0,1,PIXEL_COUNT,99,1,0);
        if (CHUNKS < (1<<READ_ADDR_W)) cycle(0,0,0,0,1,CHUNKS);

        // Replace the image completely; later predictions must see new pixels.
        for (int i=0; i<PIXEL_COUNT; i++) cycle(0,1,i,255-(i%256),0,0);
        for (int c=0; c<CHUNKS; c++) cycle(0,0,0,0,1,c);
        repeat (512)
            cycle($urandom_range(0,15)==0, $urandom_range(0,1),
                  $urandom, $urandom, $urandom_range(0,1), $urandom);
        for (int c=0; c<CHUNKS; c++) cycle(0,0,0,0,1,c);
        $display("PASS: input_buffer pixels=%0d lanes=%0d; %0d checks, %0d valid chunks, %0d collisions",
                 PIXEL_COUNT,LANES,checks,reads,collisions);
        $finish;
    end
    initial begin
        #1000000;
        $fatal(1,"Input-buffer test timeout");
    end
endmodule
