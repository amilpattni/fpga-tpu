. "$PSScriptRoot/sim_common.ps1"
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    Invoke-Simulation -Top tb_uart_inference -Group full_system -Sources ($coreSources + @(
        '../rtl/uart_rx.sv', '../rtl/uart_tx.sv', '../rtl/uart_inference_controller.sv',
        '../rtl/de10_lite_top.sv', '../tb/tb_uart_inference.sv'
    ))
} finally {Pop-Location}
