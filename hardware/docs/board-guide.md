# Board connection and UART

## Physical connections

Use the DE10-Lite's USB-Blaster USB connection for board power and programming,
and a separate **3.3 V logic USB-to-TTL UART adapter** for image transfer.
The verified adapter is a DTECH KJ-6883-1M / PL2303 cable
([purchased model](https://www.amazon.ca/dp/B0FBM6D3PL)).

Disconnect power while changing header wiring. For this cable:

| UART lead | DE10-Lite connection | FPGA signal |
| --- | --- | --- |
| White TX | JP1 physical pin 1, GPIO 0 | RX, FPGA pin V10 |
| Green RX | JP1 physical pin 2, GPIO 1 | TX, FPGA pin W10 |
| Black GND | JP1 physical pin 12 | Ground |
| Red 5 V | Leave disconnected and insulated | Unused |

Confirm the marked pin-1 end before counting pins. JP1 pin 11 is 5 V, beside
pin 12 GND. Remove any TX-to-RX loopback jumper before connecting the board.
Other adapters can use different wire colors. Pin assignments follow the
[DE10-Lite manual](https://digsys.upc.edu/csd/chips/Terasic/DE10-Lite_User_Manual.pdf).

The current Windows port is COM3, which can differ on another PC or USB port.
Use **115200 baud, 8 data bits, no parity, one stop bit, no flow control**.
At 50 MHz the UART uses 434 clock cycles per bit.

Compile/program revision `full_system` as described in the [hardware guide](../README.md).
The main design holds LEDR0–2 off. KEY0 resets it. Reload the `.sof` after power
loss; programming this temporary image does not update configuration flash.

## Run and check

From the repository root:

```powershell
.\.venv\Scripts\python.exe -m software.draw --fpga --port COM3
```

Draw, then click Predict. For a repeatable test using included reference images,
disconnect the app first and run:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

Only one program can own the serial port. If no complete response arrives,
check that the main inference image is programmed, the COM port is correct,
KEY0 is released, and TX/RX/GND are connected correctly. After a failed transfer,
let the receiver timeout finish, reset with KEY0 if necessary, and reconnect.

## Packet format

`software/fpga.py` implements version 1 of the protocol. Send one request, wait
for its response, then send the next. Requests are not pipelined. Bytes arriving
during inference or response transmission are ignored.

| Request field | Bytes | Encoding |
| --- | ---: | --- |
| Magic | 2 | ASCII `IM` |
| Version | 1 | `01` |
| Request ID | 1 | Caller-selected byte, echoed in response |
| Image | 784 | uint8, row-major 28×28 pixels |
| CRC | 2 | High byte first; covers version, ID, and image |

| Response field | Bytes | Encoding |
| --- | ---: | --- |
| Magic | 2 | ASCII `RS` |
| Version | 1 | `01` |
| Request ID | 1 | Echoed ID |
| Status | 1 | Zero on success; error codes below |
| Predicted digit | 1 | 0–9 on success; `FF` on error |
| Scores | 40 | Ten signed int32 values, little-endian; zeros on error |
| CRC | 2 | High byte first; covers version through scores |

Requests total 790 bytes and responses 48 bytes. CRC-16/CCITT-FALSE uses
polynomial 0x1021, initial value 0xFFFF, and no final XOR. Its standard
`123456789` check value is 0x29B1. Counting pixels avoids any ambiguity between
image values and end markers. Inference starts only after a valid complete image.

| Status | Meaning |
| --- | --- |
| 1 | Unsupported version |
| 2 | Image CRC mismatch |
| 3 | UART framing error |
| 4 | Incomplete image / receive timeout |
| 5 | Core error / inference watchdog timeout |

Receive gaps of 100 ms abort incomplete frames. Unsupported versions or framing
errors drain input until a 100 ms quiet interval before an error response.
A 10 ms core watchdog resets the core if inference fails to finish. The ordinary
core latency is 24.02 µs at 50 MHz. The client validates response CRC, ID, status,
and agreement between the returned scores and predicted digit. It closes the
port on a failed transaction rather than automatically resending.
