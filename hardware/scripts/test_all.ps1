$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/test_blocks.ps1"
& "$PSScriptRoot/test_inference.ps1"
& "$PSScriptRoot/test_uart_inference.ps1"
Write-Output 'PASS: current 8x8 block, inference, and UART integration checks.'
