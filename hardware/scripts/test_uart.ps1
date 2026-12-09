$ErrorActionPreference='Stop'
$projectRoot=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Push-Location (Join-Path $projectRoot 'hardware/quartus')
try {
    New-Item -ItemType Directory -Path ../build/sim/uart -Force | Out-Null
    foreach($test in @('rx','tx','echo')) {
        $top='tb_uart_'+$test
        $output='../build/sim/uart/'+$test+'.vvp'
        & C:/iverilog/bin/iverilog.exe -g2012 -Wall -s $top -o $output ../rtl/uart_rx.sv ../rtl/uart_tx.sv ../synth/uart_echo_check_top.sv ('../tb/'+$top+'.sv')
        if($LASTEXITCODE -ne 0){throw "UART $test compilation failed"}
        & C:/iverilog/bin/vvp.exe $output
        if($LASTEXITCODE -ne 0){throw "UART $test simulation failed"}
    }
} finally {Pop-Location}
