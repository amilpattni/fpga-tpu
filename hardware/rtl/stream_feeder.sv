`timescale 1ns/1ps

// Run one neuron group through synchronous memories and a two-stage PE array.
module stream_feeder #(
    parameter int ROWS=8, COLS=8, MAX_INPUTS=784,
    parameter int PIXEL_W=8, SUM_W=32, WEIGHT_ADDR_W=10,
    parameter int INPUT_ADDR_W=(((MAX_INPUTS+ROWS-1)/ROWS)>1) ? $clog2((MAX_INPUTS+ROWS-1)/ROWS) : 1,
    parameter int COUNT_W=$clog2((MAX_INPUTS+ROWS-1)/ROWS+1)
) (
    input logic clk, reset, start,
    input logic [COUNT_W-1:0] chunk_count,
    input logic [WEIGHT_ADDR_W-1:0] weight_base,
    output logic busy, done, error,
    output logic [INPUT_ADDR_W-1:0] input_address,
    output logic input_read,
    input logic [ROWS*PIXEL_W-1:0] input_data,
    input logic input_valid,
    output logic [WEIGHT_ADDR_W-1:0] weight_address [0:ROWS+COLS-2],
    output logic weight_read [0:ROWS+COLS-2],
    output wire [PIXEL_W-1:0] pixel_left [0:ROWS-1],
    output wire pixel_left_valid [0:ROWS-1],
    output wire signed [SUM_W-1:0] psum_top [0:COLS-1],
    output wire psum_top_valid [0:COLS-1]
);
    localparam int MAX_CHUNKS=(MAX_INPUTS+ROWS-1)/ROWS;
    localparam int TICK_W=$clog2(MAX_CHUNKS+2*(ROWS+COLS)+1);
    logic [TICK_W-1:0] tick;
    logic [COUNT_W-1:0] count_reg;
    logic [WEIGHT_ADDR_W-1:0] base_reg;

    // Latch a command while idle; busy starts are ignored. Done includes drain.
    always_ff @(posedge clk) begin
        if (reset) begin
            busy<=0; done<=0; error<=0; tick<=0; count_reg<=0; base_reg<=0;
        end else begin
            done<=0; error<=0;
            if (!busy) begin
                if (start) begin
                    if (chunk_count==0 || chunk_count>MAX_CHUNKS ||
                        ({1'b0,weight_base}+{1'b0,chunk_count}) > (2**WEIGHT_ADDR_W))
                        error<=1;
                    else begin
                        count_reg<=chunk_count; base_reg<=weight_base;
                        tick<=0; busy<=1;
                    end
                end
            end else if (tick == count_reg+2*(ROWS+COLS)-2) begin
                busy<=0; done<=1;
            end else tick<=tick+1'b1;
        end
    end

    // One input chunk per clock; diagonal d requests the same chunk 2*d later.
    integer d;
    always_comb begin
        input_address='0;
        input_read=busy && !reset && tick<count_reg;
        if (input_read) input_address=INPUT_ADDR_W'(tick);
        for (d=0; d<ROWS+COLS-1; d=d+1) begin
            weight_address[d]='0;
            weight_read[d]=busy && !reset && tick>=2*d && tick<2*d+count_reg;
            if (weight_read[d]) weight_address[d]=WEIGHT_ADDR_W'(base_reg+tick-2*d);
        end
    end

    // Pixel row alignment. Only pixels are delayed; weights are read on time.
    genvar r,c;
    generate
        for (r=0; r<ROWS; r=r+1) begin : row_delay
            if (r==0) begin : direct
                assign pixel_left[r]=input_data[r*PIXEL_W +: PIXEL_W];
                assign pixel_left_valid[r]=input_valid && !reset;
            end else begin : delayed
                logic [PIXEL_W-1:0] data_pipe [0:2*r-1];
                logic [2*r-1:0] valid_pipe;
                integer j;
                always_ff @(posedge clk) begin
                    if (reset) begin
                        valid_pipe<='0;
                        for(j=0;j<2*r;j=j+1) data_pipe[j]<='0;
                    end else begin
                        data_pipe[0]<=input_data[r*PIXEL_W +: PIXEL_W];
                        valid_pipe[0]<=input_valid;
                        for(j=1;j<2*r;j=j+1) begin
                            data_pipe[j]<=data_pipe[j-1];
                            valid_pipe[j]<=valid_pipe[j-1];
                        end
                    end
                end
                assign pixel_left[r]=data_pipe[2*r-1];
                assign pixel_left_valid[r]=valid_pipe[2*r-1] && !reset;
            end
        end
        // Top sums are always zero; their valid pulses follow column timing.
        for (c=0;c<COLS;c=c+1) begin : seed_delay
            assign psum_top[c]='0;
            if(c==0) begin : direct
                assign psum_top_valid[c]=input_valid && !reset;
            end else begin : delayed
                logic [2*c-1:0] valid_pipe;
                always_ff @(posedge clk) begin
                    if(reset) valid_pipe<='0;
                    else valid_pipe<={valid_pipe[2*c-2:0],input_valid};
                end
                assign psum_top_valid[c]=valid_pipe[2*c-1] && !reset;
            end
        end
    endgenerate
endmodule
