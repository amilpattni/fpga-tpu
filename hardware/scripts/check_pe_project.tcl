package require ::quartus::project

set project_directory [file normalize [file join [file dirname [info script]] .. quartus]]
project_open -revision pe_check [file join $project_directory fpga_tpu]

puts "Device: [get_global_assignment -name DEVICE]"
puts "Top module: [get_global_assignment -name TOP_LEVEL_ENTITY]"
puts "RTL source: [get_global_assignment -name SYSTEMVERILOG_FILE]"
puts "Timing constraints: [get_global_assignment -name SDC_FILE]"

project_close
