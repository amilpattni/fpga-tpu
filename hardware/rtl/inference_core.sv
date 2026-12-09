`timescale 1ns/1ps

// Current 784 -> 64 -> 10 model, using one shared 8x8 array for both layers.
module inference_core (
    input logic clk, reset, start, write_en,
    input logic [9:0] write_address,
    input logic [7:0] write_data,
    output logic busy, done, outputs_valid,
    output wire error, write_ready,
    output logic [3:0] predicted_digit,
    output logic signed [31:0] scores [0:9]
);
    typedef enum logic [3:0] {IDLE, LAUNCH, WAIT_SUM, WAIT_FINISH, STORE,
                              LAYER2, PICK, SCAN} state_t;
    state_t state;
    logic layer;
    logic [2:0] group_index;
    wire launch=state==LAUNCH;
    wire [6:0] chunk_count=layer ? 7'd8 : 7'd98;
    wire [9:0] weight_base=layer ? 10'd784+10'(group_index)*10'd8 : 10'(group_index)*10'd98;
    wire [6:0] input_address;
    wire input_read, input_valid, image_valid, hidden_valid;
    wire [63:0] input_data, image_data, hidden_data;
    wire [9:0] weight_address [0:14];
    wire weight_read [0:14];
    wire signed [7:0] weight_in [0:7][0:7];
    wire weight_valid_in [0:7][0:7];
    wire [7:0] pixel_left [0:7];
    wire pixel_left_valid [0:7];
    wire signed [31:0] psum_top [0:7], result_bottom [0:7], totals [0:7];
    wire psum_top_valid [0:7], result_bottom_valid [0:7];
    wire feed_busy, feed_done, feed_error, collect_busy, collect_done, collect_error;
    wire totals_valid, finish_busy, finish_done, finish_error, finish_valid;
    wire [7:0] lane_valid, hidden [0:7];
    wire signed [31:0] finished_scores [0:7];
    wire [63:0] hidden_write_data;
    wire hidden_write=state==STORE && !layer;
    assign write_ready=!busy && !reset;
    assign input_data=layer ? hidden_data : image_data;
    assign input_valid=layer ? hidden_valid : image_valid;
    assign error=feed_error || collect_error || finish_error;

    // Separate image and hidden RAMs; select the input source only between layers.
    input_buffer image_memory (
        .clk(clk),.reset(reset),.write_en(write_en && write_ready),
        .write_address(write_address),.write_data(write_data),
        .read_en(input_read && !layer),.read_address(input_address),
        .read_data(image_data),.read_valid(image_valid));
    genvar c;
    generate for(c=0;c<8;c=c+1) begin : pack_hidden
        assign hidden_write_data[8*c +: 8]=hidden[c];
    end endgenerate
    hidden_buffer hidden_memory (
        .clk(clk),.reset(reset),.write_en(hidden_write),.write_address(group_index),
        .write_data(hidden_write_data),.read_en(input_read && layer),
        .read_address(input_address[2:0]),.read_data(hidden_data),.read_valid(hidden_valid));

    // Existing compute blocks remain shared by both layers.
    weight_roms weights (.clk(clk),.reset(reset),.address(weight_address),
        .read_valid(weight_read),.weight_out(weight_in),.weight_valid(weight_valid_in));
    stream_feeder feeder (.clk(clk),.reset(reset),.start(launch),.chunk_count(chunk_count),
        .weight_base(weight_base),.busy(feed_busy),.done(feed_done),.error(feed_error),
        .input_address(input_address),.input_read(input_read),.input_data(input_data),
        .input_valid(input_valid),.weight_address(weight_address),.weight_read(weight_read),
        .pixel_left(pixel_left),.pixel_left_valid(pixel_left_valid),
        .psum_top(psum_top),.psum_top_valid(psum_top_valid));
    systolic_array #(.ROWS(8),.COLS(8)) array (.*);
    result_collector collector (.clk(clk),.reset(reset),.start(launch),.chunk_count(chunk_count),
        .result_bottom(result_bottom),.result_bottom_valid(result_bottom_valid),
        .busy(collect_busy),.done(collect_done),.error(collect_error),.totals_valid(totals_valid),.totals(totals));
    layer_finish finish (.clk(clk),.reset(reset),.start(collect_done),.output_layer(layer),
        .neuron_group(group_index),.totals(totals),.busy(finish_busy),.done(finish_done),
        .error(finish_error),.outputs_valid(finish_valid),.lane_valid(lane_valid),
        .hidden(hidden),.scores(finished_scores));

    // Compare one score per clock; equal scores retain the lowest digit.
    logic signed [31:0] best_score;
    logic [3:0] best_digit, scan_index;

    // Run eight hidden groups, save each group, switch source, then run two score groups.
    integer i;
    always_ff @(posedge clk) begin
        if(reset) begin
            state<=IDLE;busy<=0;done<=0;outputs_valid<=0;layer<=0;group_index<=0;predicted_digit<=0;
            best_score<=0;best_digit<=0;scan_index<=0;
            for(i=0;i<10;i=i+1) scores[i]<=0;
        end else begin
            done<=0;
            case(state)
                IDLE: if(start) begin
                    busy<=1;outputs_valid<=0;layer<=0;group_index<=0;state<=LAUNCH;
                end
                LAUNCH: state<=WAIT_SUM;
                WAIT_SUM: if(collect_done) state<=WAIT_FINISH;
                WAIT_FINISH: if(finish_done) state<=STORE;
                STORE: begin
                    if(!layer) begin
                        if(group_index==7) state<=LAYER2;
                        else begin group_index<=group_index+1'b1;state<=LAUNCH; end
                    end else begin
                        for(i=0;i<8;i=i+1)
                            if(group_index==0 || i<2) scores[4'(group_index)*8+i]<=finished_scores[i];
                        if(group_index==1) state<=PICK;
                        else begin group_index<=group_index+1'b1;state<=LAUNCH; end
                    end
                end
                LAYER2: begin layer<=1;group_index<=0;state<=LAUNCH; end
                PICK: begin
                    best_score<=scores[0];best_digit<=0;scan_index<=1;state<=SCAN;
                end
                SCAN: begin
                    if(scores[scan_index]>best_score) begin
                        best_score<=scores[scan_index];best_digit<=scan_index;
                    end
                    if(scan_index==9) begin
                        predicted_digit<=scores[scan_index]>best_score ? scan_index : best_digit;
                        outputs_valid<=1;busy<=0;done<=1;state<=IDLE;
                    end else scan_index<=scan_index+1'b1;
                end
                default: begin state<=IDLE;busy<=0; end
            endcase
        end
    end
endmodule
