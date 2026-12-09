$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/collector -Force | Out-Null
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_result_collector -o ../build/sim/collector/unit.vvp ../rtl/result_collector.sv ../tb/tb_result_collector.sv
    if($LASTEXITCODE -ne 0){throw 'Collector compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/collector/unit.vvp
    if($LASTEXITCODE -ne 0){throw 'Collector simulation failed'}
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_collector_path -o ../build/sim/collector/path.vvp ../rtl/pe.sv ../rtl/systolic_array.sv ../rtl/input_buffer.sv ../rtl/rom.sv ../rtl/stream_feeder.sv ../rtl/result_collector.sv ../mem/weights_8x8/weight_roms.sv ../synth/feeder_check_top.sv ../synth/collector_check_top.sv ../tb/tb_collector_path.sv
    if($LASTEXITCODE -ne 0){throw 'Collector path compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/collector/path.vvp
    if($LASTEXITCODE -ne 0){throw 'Collector path simulation failed'}
} finally {Pop-Location}
