`timescale 1ns/1ps

// Group-level integration; an outer controller will sequence groups and layers.
module finish_check_top (
    input logic clk, reset, start, write_en, output_layer,
    input logic [2:0] neuron_group,
    input logic [9:0] write_address,
    input logic [7:0] write_data,
    output wire busy, done, error, outputs_valid,
    output wire [7:0] lane_valid,
    output wire [7:0] hidden [0:7],
    output wire signed [31:0] scores [0:7]
);
    wire collect_busy, collect_done, collect_error, totals_valid;
    wire finish_busy, finish_error, finish_valid;
    wire signed [31:0] totals [0:7];
    logic layer_reg,command_error;
    logic [2:0] group_reg;
    wire request=start && !busy;
    wire accept=request && (!output_layer || neuron_group<2);
    wire [6:0] chunk_count=output_layer ? 7'd8 : 7'd98;
    wire [9:0] weight_base=output_layer ? 10'd784+10'(neuron_group)*10'd8 : 10'(neuron_group)*10'd98;
    assign busy=collect_busy || collect_done || finish_busy;
    assign error=command_error || collect_error || finish_error;
    assign outputs_valid=finish_valid && !busy;

    // Preserve the layer/group selection while the array processes its chunks.
    always_ff @(posedge clk) begin
        if(reset) begin layer_reg<=0;group_reg<=0;command_error<=0; end
        else begin
            command_error<=request && !accept;
            if(accept) begin layer_reg<=output_layer;group_reg<=neuron_group; end
        end
    end
    collector_check_top path (
        .clk(clk),.reset(reset),.start(accept),.write_en(write_en && !busy),
        .write_address(write_address),.write_data(write_data),
        .chunk_count(chunk_count),.weight_base(weight_base),
        .busy(collect_busy),.done(collect_done),.error(collect_error),
        .totals_valid(totals_valid),.totals(totals));
    layer_finish finish (
        .clk(clk),.reset(reset),.start(collect_done),
        .output_layer(layer_reg),.neuron_group(group_reg),.totals(totals),
        .busy(finish_busy),.done(done),.error(finish_error),
        .outputs_valid(finish_valid),.lane_valid(lane_valid),.hidden(hidden),.scores(scores));
endmodule
