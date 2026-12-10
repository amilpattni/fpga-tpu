# UART packet format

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
