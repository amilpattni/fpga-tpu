. "$PSScriptRoot/sim_common.ps1"
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    Invoke-Simulation -Top tb_inference_core -Group standalone_core -Sources ($coreSources + '../tb/tb_inference_core.sv')
} finally {Pop-Location}
