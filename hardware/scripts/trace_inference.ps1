. "$PSScriptRoot/sim_common.ps1"
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/inference -Force | Out-Null
    Invoke-Simulation -Top tb_inference_trace -Sources ($coreSources + '../tb/tb_inference_trace.sv')
} finally {Pop-Location}
& "$projectRoot/.venv/Scripts/python.exe" "$projectRoot/software/check_inference_trace.py"
if($LASTEXITCODE -ne 0){throw 'Trace verification failed'}
