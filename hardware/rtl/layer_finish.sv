`timescale 1ns/1ps

module layer_finish #(
    `include "../mem/finish_8/constants.svh"
    parameter BIAS_FILE="../mem/finish_8/biases.hex"
) (
    input logic clk, reset, start, output_layer,
    input logic [2:0] neuron_group,
    input wire signed [31:0] totals [0:7],
    output logic busy, done, error, outputs_valid,
    output logic [7:0] lane_valid,
    output logic [7:0] hidden [0:7],
    output logic signed [31:0] scores [0:7]
);
    typedef enum logic [2:0] {IDLE, WAIT_BIAS, ADD_BIAS, SCALE, FINISH} state_t;
    state_t state;
    logic layer_reg;
    logic [2:0] group_reg;
    logic [3:0] bias_address;
    wire [255:0] biases;
    wire bias_valid;
    logic signed [31:0] totals_reg [0:7];
    logic signed [32:0] biased [0:7];
    logic [63:0] product [0:7];
    wire [63:0] rounded [0:7];
    localparam logic [63:0] ROUNDING=64'd1 << (SHIFT-1);

    // Read the trained biases for the selected eight-neuron group.
    rom #(.WIDTH(256),.ADDR_W(4),.INIT_FILE(BIAS_FILE)) bias_rom (
        .clk(clk),.reset(reset),.address(bias_address),.read_valid(1'b1),
        .data_out(biases),.data_valid(bias_valid));
    genvar c;
    generate for(c=0;c<8;c=c+1) begin : rounding
        assign rounded[c]=(product[c]+ROUNDING)>>SHIFT;
    end endgenerate

    // Latch, read ROM, add bias, multiply, then round/shift/saturate.
    integer i;
    always_ff @(posedge clk) begin
        if(reset) begin
            state<=IDLE; busy<=0; done<=0; error<=0; outputs_valid<=0;
            lane_valid<=0;layer_reg<=0;group_reg<=0;bias_address<=0;
            for(i=0;i<8;i=i+1) begin
                totals_reg[i]<=0;biased[i]<=0;product[i]<=0;hidden[i]<=0;scores[i]<=0;
            end
        end else begin
            done<=0;error<=0;
            case(state)
                IDLE: if(start) begin
                    if(output_layer && neuron_group>1) error<=1;
                    else begin
                        busy<=1;outputs_valid<=0;lane_valid<=0;
                        layer_reg<=output_layer;group_reg<=neuron_group;
                        bias_address<={output_layer,neuron_group};
                        for(i=0;i<8;i=i+1) totals_reg[i]<=totals[i];
                        state<=WAIT_BIAS;
                    end
                end
                WAIT_BIAS: state<=ADD_BIAS;
                ADD_BIAS: begin
                    for(i=0;i<8;i=i+1)
                        biased[i]<=$signed({totals_reg[i][31],totals_reg[i]})+
                            $signed({biases[32*i+31],biases[32*i +: 32]});
                    state<=SCALE;
                end
                SCALE: begin
                    for(i=0;i<8;i=i+1)
                        product[i]<=biased[i]>0 ? $unsigned(biased[i])*MULTIPLIER : 64'd0;
                    state<=FINISH;
                end
                FINISH: begin
                    for(i=0;i<8;i=i+1) begin
                        lane_valid[i]<=!layer_reg || group_reg==0 || i<2;
                        hidden[i]<=layer_reg ? 8'd0 : (rounded[i]>255 ? 8'd255 : rounded[i][7:0]);
                        scores[i]<=(layer_reg && (group_reg==0 || i<2)) ? biased[i][31:0] : 32'd0;
                    end
                    busy<=0;done<=1;outputs_valid<=1;state<=IDLE;
                end
                default: begin state<=IDLE;busy<=0; end
            endcase
        end
    end
endmodule
