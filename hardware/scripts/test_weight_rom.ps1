# Run from any directory. Both tools use hardware/quartus as their working dir
# so initialization paths have the same meaning in simulation and synthesis.
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$python = Join-Path $projectRoot '.venv/Scripts/python.exe'
$exporter = Join-Path $projectRoot 'software/export_weights.py'
$compiler = 'C:/iverilog/bin/iverilog.exe'
$simulator = 'C:/iverilog/bin/vvp.exe'
$configurations = @(@(8,8), @(4,4), @(5,3))
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/rom -Force | Out-Null
    foreach ($configuration in $configurations) {
        $rows, $cols = $configuration
        & $python $exporter --rows $rows --cols $cols
        if ($LASTEXITCODE -ne 0) { throw 'Weight export failed.' }
        $name = 'weights_{0}x{1}' -f $rows,$cols
        $manifest = Get-Content ('../mem/' + $name + '/manifest.json') -Raw | ConvertFrom-Json
        $addressWidth = $manifest.address_width
        $compiled = '../build/sim/rom/' + $name + '.vvp'
        $wrapper = '../mem/' + $name + '/weight_roms.sv'
        $reference = '../mem/' + $name + '/reference_tiles.hex'
        & $compiler -g2012 -Wall -s tb_weight_roms "-Ptb_weight_roms.ROWS=$rows" "-Ptb_weight_roms.COLS=$cols" "-Ptb_weight_roms.ADDR_W=$addressWidth" "-Ptb_weight_roms.REFERENCE_FILE=`"$reference`"" -o $compiled ../rtl/rom.sv $wrapper ../tb/tb_weight_roms.sv
        if ($LASTEXITCODE -ne 0) { throw 'ROM compilation failed.' }
        & $simulator $compiled
        if ($LASTEXITCODE -ne 0) { throw 'ROM simulation failed.' }
    }
} finally {
    Pop-Location
}
