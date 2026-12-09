$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$cases = @(@(784,8), @(784,4), @(784,5), @(64,8), @(13,5), @(1,1))
Push-Location $projectRoot
try {
    New-Item -ItemType Directory -Path hardware/build/sim/input_buffer -Force | Out-Null
    foreach ($case in $cases) {
        $pixels,$lanes=$case
        $compiled='hardware/build/sim/input_buffer/{0}_{1}.vvp' -f $pixels,$lanes
        & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s tb_input_buffer "-Ptb_input_buffer.PIXEL_COUNT=$pixels" "-Ptb_input_buffer.LANES=$lanes" -o $compiled hardware/rtl/input_buffer.sv hardware/tb/tb_input_buffer.sv
        if ($LASTEXITCODE -ne 0) { throw 'Input-buffer compilation failed.' }
        & C:/iverilog/bin/vvp.exe $compiled
        if ($LASTEXITCODE -ne 0) { throw 'Input-buffer simulation failed.' }
    }
} finally { Pop-Location }
