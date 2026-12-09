. "$PSScriptRoot/sim_common.ps1"
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    Invoke-Simulation -Top tb_pe -Sources @('../rtl/pe.sv', '../tb/tb_pe.sv')
    Invoke-Simulation -Top tb_systolic_array -Parameters @(
        '-Ptb_systolic_array.ROWS=8', '-Ptb_systolic_array.COLS=8'
    ) -Sources @('../rtl/pe.sv', '../rtl/systolic_array.sv', '../tb/tb_systolic_array.sv')

    $addressWidth = (Get-Content ../mem/weights_8x8/manifest.json -Raw | ConvertFrom-Json).address_width
    Invoke-Simulation -Top tb_weight_roms -Parameters @(
        "-Ptb_weight_roms.ADDR_W=$addressWidth"
    ) -Sources @('../rtl/rom.sv', '../mem/weights_8x8/weight_roms.sv', '../tb/tb_weight_roms.sv')
    Invoke-Simulation -Top tb_input_buffer -Sources @('../rtl/input_buffer.sv', '../tb/tb_input_buffer.sv')
    Invoke-Simulation -Top tb_result_collector -Sources @('../rtl/result_collector.sv', '../tb/tb_result_collector.sv')

    $vectorCount = (Get-Content ../mem/finish_8/manifest.json -Raw | ConvertFrom-Json).vectors
    Invoke-Simulation -Top tb_layer_finish -Parameters @(
        "-Ptb_layer_finish.VECTORS=$vectorCount"
    ) -Sources @('../rtl/rom.sv', '../rtl/layer_finish.sv', '../tb/tb_layer_finish.sv')
    Invoke-Simulation -Top tb_uart_rx -Sources @('../rtl/uart_rx.sv', '../tb/tb_uart_rx.sv')
    Invoke-Simulation -Top tb_uart_tx -Sources @('../rtl/uart_tx.sv', '../tb/tb_uart_tx.sv')
} finally { Pop-Location }
