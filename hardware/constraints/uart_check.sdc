# Internal UART check at 50 MHz. RX is asynchronous only up to its first synchronizer.
create_clock -name core_clk -period 20.000 [get_ports clk]
derive_clock_uncertainty
set_input_delay -clock core_clk -max 2.000 [get_ports reset]
set_input_delay -clock core_clk -min 0.000 [get_ports reset]
set_false_path -from [get_ports rx] -to [get_registers {*|rx_meta}]
set_output_delay -clock core_clk -max 2.000 [all_outputs]
set_output_delay -clock core_clk -min 0.000 [all_outputs]
