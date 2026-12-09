param(
    [Parameter(Mandatory=$true)]
    [ValidatePattern('^COM[0-9]+$')]
    [string]$Port,
    [ValidateRange(1200,3000000)]
    [int]$Baud=115200,
    [switch]$FpgaEcho
)

$ErrorActionPreference='Stop'

# Default: adapter TX/RX jumper. FpgaEcho: separate TX/RX/GND links to the programmed board.
$serial=[System.IO.Ports.SerialPort]::new(
    $Port,$Baud,[System.IO.Ports.Parity]::None,8,[System.IO.Ports.StopBits]::One)
$serial.Handshake=[System.IO.Ports.Handshake]::None
$serial.ReadTimeout=1000
$serial.WriteTimeout=1000
$serial.DtrEnable=$false
$serial.RtsEnable=$false
$checked=0
try {
    $serial.Open()
    $serial.DiscardInBuffer()
    $serial.DiscardOutBuffer()
    # Exercise every byte plus common alternating-bit and all-zero/all-one patterns.
    $payloads=@(
        [byte[]](0..255),
        [byte[]](255..0),
        [byte[]](@(0,255,85,170)*64)
    )
    foreach($payload in $payloads) {
        # Small blocks avoid depending on large UART/driver buffers.
        for($offset=0;$offset -lt $payload.Length;$offset+=32) {
            $length=[Math]::Min(32,$payload.Length-$offset)
            $received=[byte[]]::new($length)
            $serial.Write($payload,$offset,$length)
            $count=0
            while($count -lt $length) {
                try {$count+=$serial.Read($received,$count,$length-$count)}
                catch [System.TimeoutException] {
                    $hint=if($FpgaEcho){'FPGA programming, TX/RX/GND wiring, released KEY0, and baud rate'}else{'white TX-to-green RX jumper'}
                    throw "No complete echo on $Port (received $count of $length bytes in the block starting at $checked). Check the $hint and close other serial applications."
                }
            }
            for($i=0;$i -lt $length;$i++) {
                if($received[$i] -ne $payload[$offset+$i]) {
                    throw "Loopback mismatch at byte $checked on $Port."
                }
                $checked++
            }
        }
    }
    $mode=if($FpgaEcho){'FPGA UART echo'}else{'adapter loopback'}
    Write-Output "PASS: $mode; $checked bytes echoed exactly on $Port at $Baud baud (8 data bits, no parity, 1 stop bit)."
} finally {
    if($serial.IsOpen){$serial.Close()}
    $serial.Dispose()
}
