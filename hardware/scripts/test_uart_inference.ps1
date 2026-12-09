$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/uart_inference -Force | Out-Null
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_uart_inference -o ../build/sim/uart_inference/system.vvp ../rtl/pe.sv ../rtl/systolic_array.sv ../rtl/input_buffer.sv ../rtl/hidden_buffer.sv ../rtl/rom.sv ../rtl/stream_feeder.sv ../rtl/result_collector.sv ../rtl/layer_finish.sv ../rtl/inference_core.sv ../rtl/uart_rx.sv ../rtl/uart_tx.sv ../rtl/uart_inference_controller.sv ../rtl/de10_lite_top.sv ../mem/weights_8x8/weight_roms.sv ../tb/tb_uart_inference.sv
    if($LASTEXITCODE -ne 0){throw 'UART inference compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/uart_inference/system.vvp
    if($LASTEXITCODE -ne 0){throw 'UART inference simulation failed'}
} finally {Pop-Location}
