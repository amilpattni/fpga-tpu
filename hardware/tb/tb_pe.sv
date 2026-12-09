`timescale 1ns/1ps

module tb_pe;
    parameter int PIXEL_W = 8;
    parameter int WEIGHT_W = 8;
    parameter int SUM_W = 32;

    localparam longint PIXEL_MAX = (64'd1 << PIXEL_W) - 1;
    localparam longint WEIGHT_MAX = (64'd1 << (WEIGHT_W - 1)) - 1;
    localparam longint WEIGHT_MIN = -(64'd1 << (WEIGHT_W - 1));
    localparam longint SUM_MAX = (64'd1 << (SUM_W - 1)) - 1;
    localparam longint SUM_MIN = -(64'd1 << (SUM_W - 1));

    logic clk = 0;
    always #5 clk = ~clk;

    logic reset = 0;
    logic signed [WEIGHT_W-1:0] weight_in = 0;
    logic weight_valid_in = 0;
    logic [PIXEL_W-1:0] pixel_in = 0;
    logic pixel_valid_in = 0;
    logic signed [SUM_W-1:0] psum_in = 0;
    logic psum_valid_in = 0;
    wire [PIXEL_W-1:0] pixel_out;
    wire pixel_valid_out;
    wire signed [SUM_W-1:0] psum_out;
    wire psum_valid_out;

    pe #(.PIXEL_W(PIXEL_W), .WEIGHT_W(WEIGHT_W), .SUM_W(SUM_W)) dut (.*);

    logic [PIXEL_W-1:0] expected_pixel = 0;
    logic signed [SUM_W-1:0] expected_sum = 0;
    logic expected_pixel_valid = 0;
    logic expected_sum_valid = 0;
    integer checked_cycles = 0;
    integer checked_sums = 0;
    integer valid_combinations [0:7];
    integer random_seed = 32'h5eed1234;
    integer unused_random;

    // Reference complete transactions, independently of the DUT's product stage.
    task cycle(
        input bit rst, weight_valid,
        input longint weight, pixel,
        input bit pixel_valid,
        input longint partial,
        input bit partial_valid
    );
        logic [PIXEL_W-1:0] next_pixel;
        logic signed [SUM_W-1:0] next_sum;
        begin
            @(negedge clk);
            reset = rst;
            weight_valid_in = weight_valid;
            weight_in = weight;
            pixel_in = pixel;
            pixel_valid_in = pixel_valid;
            psum_in = partial;
            psum_valid_in = partial_valid;
            next_pixel = pixel_in;
            // SUM_W assignment also models fixed-width wraparound.
            next_sum = longint'({1'b0, pixel_in}) * longint'($signed(weight_in))
                     + longint'($signed(psum_in));
            @(posedge clk);
            #1;
            if (rst) begin
                if ({pixel_valid_out, psum_valid_out, pixel_out, psum_out} !== '0)
                    $fatal(1, "Reset did not clear outputs");
                expected_pixel_valid = 0;
                expected_sum_valid = 0;
            end else begin
                if (pixel_valid_out !== expected_pixel_valid ||
                    psum_valid_out !== expected_sum_valid)
                    $fatal(1, "Valid timing failed at cycle %0d", checked_cycles);
                if (expected_pixel_valid && pixel_out !== expected_pixel)
                    $fatal(1, "Pixel forwarding failed");
                if (expected_sum_valid && psum_out !== expected_sum)
                    $fatal(1, "Arithmetic failed: expected %0d, got %0d", expected_sum, psum_out);
                if (expected_sum_valid) checked_sums++;
                expected_pixel = next_pixel;
                expected_sum = next_sum;
                expected_pixel_valid = pixel_valid;
                expected_sum_valid = pixel_valid && weight_valid && partial_valid;
                valid_combinations[{pixel_valid, weight_valid, partial_valid}]++;
            end
            checked_cycles = checked_cycles + 1;
        end
    endtask

    initial begin
        for (int i = 0; i < 8; i++) valid_combinations[i] = 0;
        unused_random = $urandom(random_seed);
        cycle(1, 0, 0, 0, 0, 0, 0);

        // No preload: use the incoming weight immediately after reset.
        cycle(0, 1, WEIGHT_MIN, PIXEL_MAX, 1, 100, 1);
        cycle(0, 1, WEIGHT_MAX, PIXEL_MAX, 1, -100, 1);
        cycle(0, 1, -1, (64'd1 << (PIXEL_W - 1)), 1, 55, 1);
        cycle(0, 1, 0, PIXEL_MAX, 1, -55, 1);
        cycle(0, 1, WEIGHT_MIN, 0, 1, 42, 1);
        cycle(0, 1, 1, 1, 1, SUM_MAX - 1, 1);
        cycle(0, 1, -1, 1, 1, SUM_MIN + 1, 1);

        // A different triple every clock, with no bubbles between calculations.
        for (int i = 0; i < 64; i++)
            cycle(0, 1, (i % 2) ? -i : i, PIXEL_MAX - i, 1, i * 101 - 3000, 1);

        // All validity combinations; pixels still forward without valid sums.
        for (int mask = 0; mask < 8; mask++)
            cycle(0, mask[1], WEIGHT_MIN + mask, PIXEL_MAX - mask, mask[2], 1234 + mask, mask[0]);

        // Unknown invalid payloads must not corrupt subsequent valid work.
        cycle(0, 0, 'x, PIXEL_MAX, 1, 99, 1);
        cycle(0, 1, WEIGHT_MAX, 'x, 0, 99, 1);
        cycle(0, 1, WEIGHT_MIN, PIXEL_MAX, 1, 'x, 0);
        cycle(0, 1, -3, PIXEL_MAX, 1, -44, 1);
        cycle(0, 0, 'x, 'x, 0, 'x, 0);
        cycle(0, 0, 'x, 'x, 0, 'x, 0);

        // Reset flushes work, overrides valid inputs, and needs no weight reload.
        cycle(0, 1, 7, 9, 1, 11, 1);
        cycle(0, 1, -8, 10, 1, -12, 1);
        cycle(1, 1, WEIGHT_MAX, PIXEL_MAX, 1, SUM_MAX, 1);
        cycle(0, 0, 0, 0, 0, 0, 0);
        cycle(0, 0, 0, 0, 0, 0, 0);
        cycle(0, 1, WEIGHT_MIN, PIXEL_MAX, 1, 42, 1);

        repeat (512)
            cycle(0, $urandom_range(0, 1), $urandom, $urandom,
                  $urandom_range(0, 1), $urandom, $urandom_range(0, 1));
        cycle(0, 0, 0, 0, 0, 0, 0);
        cycle(0, 0, 0, 0, 0, 0, 0);
        for (int i = 0; i < 8; i++)
            if (valid_combinations[i] == 0) $fatal(1, "Missing valid combination %0d", i);
        $display("PASS: %0d PE cycles, %0d sums; widths %0d/%0d/%0d; all 8 valid combinations",
                 checked_cycles, checked_sums, PIXEL_W, WEIGHT_W, SUM_W);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Simulation timeout");
    end
endmodule
