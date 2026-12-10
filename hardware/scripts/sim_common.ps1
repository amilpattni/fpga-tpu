# Shared tool discovery and compile/run steps. Sources are relative to hardware/quartus.
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent

function Find-SimulatorTool([string]$Name) {
    if ($env:IVERILOG_BIN) {
        $candidate = Join-Path $env:IVERILOG_BIN "$Name.exe"
        if (Test-Path -LiteralPath $candidate) { return $candidate }
        throw "Cannot find $Name.exe in IVERILOG_BIN=$env:IVERILOG_BIN"
    }
    $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidate = "C:/iverilog/bin/$Name.exe"
    if (Test-Path -LiteralPath $candidate) { return $candidate }
    throw "Install Icarus Verilog and add it to PATH, or set IVERILOG_BIN. Missing: $Name"
}

$iverilog = Find-SimulatorTool 'iverilog'
$vvp = Find-SimulatorTool 'vvp'
$coreSources = @(
    '../rtl/pe.sv', '../rtl/systolic_array.sv', '../rtl/input_buffer.sv',
    '../rtl/hidden_buffer.sv', '../rtl/rom.sv', '../rtl/stream_feeder.sv',
    '../rtl/result_collector.sv', '../rtl/layer_finish.sv', '../rtl/inference_core.sv',
    '../mem/weights_8x8/weight_roms.sv'
)

function Invoke-Simulation {
    param(
        [string]$Top,
        [string[]]$Sources,
        [string[]]$Parameters = @(),
        [ValidateSet('blocks', 'standalone_core', 'full_system', 'trace')]
        [string]$Group = 'blocks'
    )
    $outputFolder = "../build/sim/$Group"
    if ($Group -eq 'blocks') { $outputFolder += "/$Top" }
    New-Item -ItemType Directory -Path $outputFolder -Force | Out-Null
    $compiled = "$outputFolder/$Top.vvp"
    & $iverilog -g2012 -Wall -s $Top @Parameters -o $compiled @Sources
    if ($LASTEXITCODE -ne 0) { throw "$Top compilation failed." }
    & $vvp $compiled
    if ($LASTEXITCODE -ne 0) { throw "$Top simulation failed." }
}
