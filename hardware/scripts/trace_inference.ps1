$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
& "$projectRoot/.venv/Scripts/python.exe" "$projectRoot/software/export_finish.py"
if($LASTEXITCODE -ne 0){throw 'Reference export failed'}
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/inference -Force | Out-Null
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_inference_trace -o ../build/sim/inference/trace.vvp ../rtl/pe.sv ../rtl/systolic_array.sv ../rtl/input_buffer.sv ../rtl/hidden_buffer.sv ../rtl/rom.sv ../rtl/stream_feeder.sv ../rtl/result_collector.sv ../rtl/layer_finish.sv ../rtl/inference_core.sv ../mem/weights_8x8/weight_roms.sv ../tb/tb_inference_trace.sv
    if($LASTEXITCODE -ne 0){throw 'Trace compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/inference/trace.vvp
    if($LASTEXITCODE -ne 0){throw 'Trace simulation failed'}
} finally {Pop-Location}
& "$projectRoot/.venv/Scripts/python.exe" "$projectRoot/software/check_inference_trace.py"
if($LASTEXITCODE -ne 0){throw 'Trace verification failed'}
