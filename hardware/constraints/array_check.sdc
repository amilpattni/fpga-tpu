# 50 MHz standalone array check; revisit interface delays during integration.
create_clock -name core_clk -period 20.000 [get_ports clk]
derive_clock_uncertainty
set data_inputs [remove_from_collection [all_inputs] [get_ports clk]]
set_input_delay -clock core_clk -max 2.000 $data_inputs
set_input_delay -clock core_clk -min 0.000 $data_inputs
set_output_delay -clock core_clk -max 2.000 [all_outputs]
set_output_delay -clock core_clk -min 0.000 [all_outputs]
