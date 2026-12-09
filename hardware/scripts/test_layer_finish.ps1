$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
& "$projectRoot/.venv/Scripts/python.exe" "$projectRoot/software/export_finish.py"
if($LASTEXITCODE -ne 0){throw 'Finishing export failed'}
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/finish -Force | Out-Null
    $count=(Get-Content ../mem/finish_8/manifest.json -Raw | ConvertFrom-Json).vectors
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_layer_finish "-Ptb_layer_finish.VECTORS=$count" -o ../build/sim/finish/unit.vvp ../rtl/rom.sv ../rtl/layer_finish.sv ../tb/tb_layer_finish.sv
    if($LASTEXITCODE -ne 0){throw 'Finishing compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/finish/unit.vvp
    if($LASTEXITCODE -ne 0){throw 'Finishing simulation failed'}
    & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_finish_path -o ../build/sim/finish/path.vvp ../rtl/pe.sv ../rtl/systolic_array.sv ../rtl/input_buffer.sv ../rtl/rom.sv ../rtl/stream_feeder.sv ../rtl/result_collector.sv ../rtl/layer_finish.sv ../mem/weights_8x8/weight_roms.sv ../synth/feeder_check_top.sv ../synth/collector_check_top.sv ../synth/finish_check_top.sv ../tb/tb_finish_path.sv
    if($LASTEXITCODE -ne 0){throw 'Finishing path compilation failed'}
    & C:/iverilog/bin/vvp.exe ../build/sim/finish/path.vvp
    if($LASTEXITCODE -ne 0){throw 'Finishing path simulation failed'}
} finally {Pop-Location}
