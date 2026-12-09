`timescale 1ns/1ps

module tb_systolic_array;
    parameter int ROWS = 4;
    parameter int COLS = 4;
    parameter int PIXEL_W = 8;
    parameter int WEIGHT_W = 8;
    parameter int SUM_W = 32;

    localparam int CHUNKS = 16;
    localparam int STEPS = 4*CHUNKS + 2*(ROWS+COLS) + 8;
    localparam longint PIXEL_MAX = (64'd1 << PIXEL_W) - 1;
    localparam longint WEIGHT_MIN = -(64'd1 << (WEIGHT_W-1));
    localparam longint WEIGHT_MAX = (64'd1 << (WEIGHT_W-1)) - 1;

    logic clk = 0;
    always #5 clk = ~clk;
    logic reset = 0;
    logic [PIXEL_W-1:0] pixel_left [0:ROWS-1];
    logic pixel_left_valid [0:ROWS-1];
    logic signed [SUM_W-1:0] psum_top [0:COLS-1];
    logic psum_top_valid [0:COLS-1];
    logic signed [WEIGHT_W-1:0] weight_in [0:ROWS-1][0:COLS-1];
    logic weight_valid_in [0:ROWS-1][0:COLS-1];
    wire signed [SUM_W-1:0] result_bottom [0:COLS-1];
    wire result_bottom_valid [0:COLS-1];

    systolic_array #(
        .ROWS(ROWS), .COLS(COLS), .PIXEL_W(PIXEL_W),
        .WEIGHT_W(WEIGHT_W), .SUM_W(SUM_W)
    ) dut (.*);

    // Per-chunk test data and expected results.
    logic [PIXEL_W-1:0] pixels [0:CHUNKS-1][0:ROWS-1];
    logic signed [WEIGHT_W-1:0] weights [0:CHUNKS-1][0:ROWS-1][0:COLS-1];
    logic signed [SUM_W-1:0] seeds [0:CHUNKS-1][0:COLS-1];
    logic signed [SUM_W-1:0] expected [0:CHUNKS-1][0:COLS-1];
    integer launch_at [0:STEPS-1];
    integer seen [0:COLS-1];
    longint collected [0:COLS-1];
    integer total_results = 0;
    integer checked_edges = 0;
    integer random_seed = 32'h51a77e42;
    integer unused_random;

    function automatic integer chunk_at(input integer step);
        if (step < 0 || step >= STEPS) chunk_at = -1;
        else chunk_at = launch_at[step];
    endfunction

    task idle_inputs;
        for (int r = 0; r < ROWS; r++) begin
            pixel_left[r] = 'x;
            pixel_left_valid[r] = 0;
            for (int c = 0; c < COLS; c++) begin
                weight_in[r][c] = 'x;
                weight_valid_in[r][c] = 0;
            end
        end
        for (int c = 0; c < COLS; c++) begin
            psum_top[c] = 'x;
            psum_top_valid[c] = 0;
        end
    endtask

    task reset_array;
        @(negedge clk);
        idle_inputs();
        reset = 1;
        @(posedge clk);
        #1;
        for (int c = 0; c < COLS; c++)
            if (result_bottom_valid[c] !== 1'b0 || result_bottom[c] !== '0)
                $fatal(1, "Reset did not clear column %0d", c);
        @(negedge clk);
        reset = 0;
    endtask

    // Independent reference: ordinary integer dot products.
    task prepare_data(input bit seeded, padded);
        longint dot;
        for (int k = 0; k < CHUNKS; k++) begin
            for (int r = 0; r < ROWS; r++) begin
                pixels[k][r] = (k == 0) ? PIXEL_MAX : $urandom;
                if (padded && ROWS > 1 && r == ROWS-1) pixels[k][r] = 0;
                for (int c = 0; c < COLS; c++) begin
                    weights[k][r][c] = (k == 0) ? ((r+c)%2 ? WEIGHT_MIN : WEIGHT_MAX) : $urandom;
                    if (padded && ((ROWS > 1 && r == ROWS-1) || (COLS > 1 && c == COLS-1)))
                        weights[k][r][c] = 0;
                end
            end
            for (int c = 0; c < COLS; c++) begin
                seeds[k][c] = seeded ? (k*97 - c*211 - 500) : 0;
                if (padded && COLS > 1 && c == COLS-1) seeds[k][c] = 0;
                dot = longint'($signed(seeds[k][c]));
                for (int r = 0; r < ROWS; r++)
                    dot += longint'({1'b0,pixels[k][r]}) * longint'($signed(weights[k][r][c]));
                expected[k][c] = dot;
            end
        end
    endtask

    // Testbench-only feeder. step=0 is the first sampling edge (edge 1 in README).
    task drive_step(input integer step, input bit drop_weight);
        integer k;
        idle_inputs();
        for (int r = 0; r < ROWS; r++) begin
            k = chunk_at(step - 2*r);
            if (k >= 0) begin
                pixel_left[r] = pixels[k][r];
                pixel_left_valid[r] = 1;
            end
            for (int c = 0; c < COLS; c++) begin
                k = chunk_at(step - 2*(r+c));
                if (k >= 0) begin
                    weight_in[r][c] = weights[k][r][c];
                    weight_valid_in[r][c] = 1;
                    // Drop one weight-valid to test propagation of invalid sums.
                    if (drop_weight && k == 2 && r == ROWS/2 && c == COLS/2)
                        weight_valid_in[r][c] = 0;
                end
            end
        end
        for (int c = 0; c < COLS; c++) begin
            k = chunk_at(step - 2*c);
            if (k >= 0) begin
                psum_top[c] = seeds[k][c];
                psum_top_valid[c] = 1;
            end
        end
    endtask

    // Check values and valid timing on every clock, including bubbles.
    task check_step(input integer step, input bit drop_weight);
        integer k;
        bit want_valid;
        for (int c = 0; c < COLS; c++) begin
            k = chunk_at(step - (2*ROWS + 2*c - 1));
            want_valid = k >= 0;
            if (drop_weight && k == 2 && c == COLS/2) want_valid = 0;
            if (result_bottom_valid[c] !== want_valid)
                $fatal(1, "Valid mismatch step=%0d column=%0d chunk=%0d expected=%0b got=%0b",
                       step, c, k, want_valid, result_bottom_valid[c]);
            if (want_valid) begin
                if (result_bottom[c] !== expected[k][c])
                    $fatal(1, "Dot product mismatch step=%0d column=%0d chunk=%0d expected=%0d got=%0d",
                           step, c, k, expected[k][c], result_bottom[c]);
                seen[c]++;
                collected[c] += longint'($signed(result_bottom[c]));
                total_results++;
                if ($test$plusargs("TRACE"))
                    $display("step=%0d column=%0d chunk=%0d result=%0d", step, c, k, result_bottom[c]);
            end
        end
        checked_edges++;
    endtask

    task run_case(input string name, input integer count, input bit gaps, seeded, padded, drop_weight);
        longint total;
        integer wanted;
        prepare_data(seeded, padded);
        for (int s = 0; s < STEPS; s++) launch_at[s] = -1;
        for (int k = 0; k < count; k++) launch_at[gaps ? 3*k+(k%3) : k] = k;
        for (int c = 0; c < COLS; c++) begin
            seen[c] = 0;
            collected[c] = 0;
        end
        for (int step = 0; step < STEPS; step++) begin
            @(negedge clk);
            drive_step(step, drop_weight);
            @(posedge clk);
            #1;
            check_step(step, drop_weight);
        end
        for (int c = 0; c < COLS; c++) begin
            total = 0;
            wanted = 0;
            for (int k = 0; k < count; k++)
                if (!(drop_weight && k == 2 && c == COLS/2)) begin
                    total += longint'($signed(expected[k][c]));
                    wanted++;
                end
            if (seen[c] != wanted || collected[c] != total)
                $fatal(1, "Collector mismatch column=%0d", c);
        end
        $display("PASS: %s (%0dx%0d)", name, ROWS, COLS);
    endtask

    initial begin
        unused_random = $urandom(random_seed);
        if ($test$plusargs("WAVES")) begin
            $dumpfile("systolic_array.vcd");
            $dumpvars(0, tb_systolic_array);
        end
        reset_array();
        run_case("single chunk", 1, 0, 0, 0, 0);
        run_case("consecutive overlapping chunks", CHUNKS, 0, 0, 0, 0);
        run_case("gaps and nonzero top seeds", CHUNKS, 1, 1, 0, 0);
        run_case("padded row and column", CHUNKS, 0, 0, 1, 0);
        run_case("one missing weight-valid", CHUNKS, 0, 0, 0, 1);

        // Reset during active work and check that no stale results escape.
        for (int s = 0; s < STEPS; s++) launch_at[s] = (s < CHUNKS) ? s : -1;
        for (int step = 0; step < 2*ROWS; step++) begin
            @(negedge clk);
            drive_step(step, 0);
            @(posedge clk);
            #1;
        end
        reset_array();
        for (int s = 0; s < STEPS; s++) launch_at[s] = -1;
        for (int step = 0; step < STEPS; step++) begin
            @(negedge clk);
            idle_inputs();
            @(posedge clk);
            #1;
            check_step(step, 0);
        end
        run_case("fresh stream after reset", CHUNKS, 0, 1, 0, 0);
        $display("PASS: array %0dx%0d widths %0d/%0d/%0d; %0d checked edges, %0d column results",
                 ROWS, COLS, PIXEL_W, WEIGHT_W, SUM_W, checked_edges, total_results);
        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "Array test timed out");
    end
endmodule
