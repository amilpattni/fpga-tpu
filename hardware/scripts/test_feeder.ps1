$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/feeder -Force | Out-Null
    foreach ($shape in @(@(8,8),@(4,4),@(5,3))) {
        $rows,$cols=$shape
        $folder='../mem/weights_{0}x{1}' -f $rows,$cols
        $manifest=Get-Content ($folder+'/manifest.json') -Raw | ConvertFrom-Json
        $aw=$manifest.address_width
        $output='../build/sim/feeder/{0}x{1}.vvp' -f $rows,$cols
        $ref=$folder+'/reference_tiles.hex'
        & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_stream_feeder "-Ptb_stream_feeder.ROWS=$rows" "-Ptb_stream_feeder.COLS=$cols" "-Ptb_stream_feeder.WEIGHT_ADDR_W=$aw" "-Ptb_stream_feeder.REFERENCE_FILE=`"$ref`"" -o $output ../rtl/pe.sv ../rtl/systolic_array.sv ../rtl/input_buffer.sv ../rtl/rom.sv ../rtl/stream_feeder.sv ($folder+'/weight_roms.sv') ../synth/feeder_check_top.sv ../tb/tb_stream_feeder.sv
        if($LASTEXITCODE -ne 0){throw 'Feeder compilation failed'}
        & C:/iverilog/bin/vvp.exe $output
        if($LASTEXITCODE -ne 0){throw 'Feeder simulation failed'}
    }
} finally {Pop-Location}
