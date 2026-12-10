. "$PSScriptRoot/sim_common.ps1"
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    Invoke-Simulation -Top tb_inference_trace -Group trace -Sources ($coreSources + '../tb/tb_inference_trace.sv')
} finally {Pop-Location}
& "$projectRoot/.venv/Scripts/python.exe" "$projectRoot/software/check_inference_trace.py"
if($LASTEXITCODE -ne 0){throw 'Trace verification failed'}
