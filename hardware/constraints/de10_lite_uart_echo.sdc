create_clock -name core_clk -period 20.000 [get_ports clk]
derive_clock_uncertainty
# External RX and reset assertion are asynchronous, up to their synchronizers only.
set_false_path -from [get_ports uart_rx] -to [get_registers {*|rx_meta}]
set_false_path -from [get_ports key0_n] -to [get_registers {*reset_release*}]
# UART/LED observers are asynchronous. Bound register-to-pin implementation delays.
set_max_delay 20.000 -from [all_registers] -to [all_outputs]
set_min_delay 0.000 -from [all_registers] -to [all_outputs]
