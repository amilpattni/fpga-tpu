# Verification

Tests cover the current 8×8 design. They use the included model fixtures and
require no board connection, training checkpoint, or MNIST download.

## Run the main checks

Install Icarus Verilog and run from the repository root:

```powershell
./hardware/scripts/test_all.ps1
```

The scripts find `iverilog` and `vvp` on PATH, or use the existing Windows
installation at `C:/iverilog/bin`. To select another installation:

```powershell
$env:IVERILOG_BIN = 'D:/tools/iverilog/bin'
./hardware/scripts/test_all.ps1
```

A failed compile or test stops the run. Simulator outputs stay in ignored
`hardware/build/sim/`. No script here programs the board or opens its UART port.

Outputs are grouped into `blocks/`, `standalone_core/`, `full_system/`, and
`trace/`. Older simulation outputs live separately under
`hardware/build/previous_checks/simulation/` on the current PC.

| Command | Checks |
| --- | --- |
| `./hardware/scripts/test_blocks.ps1` | PE arithmetic, 8×8 streaming, weight ROMs, input RAM, result accumulation, layer finishing, UART RX/TX |
| `./hardware/scripts/test_inference.ps1` | Both layers, all hidden values, final scores, digit selection, repeated requests, and reset/restart |
| `./hardware/scripts/test_uart_inference.ps1` | Image packets through the real core, returned scores, CRC/version/framing errors, timeouts, and recovery |

## What the retained tests protect

- `tb_pe.sv`: signed/unsigned arithmetic, consecutive inputs, valid alignment,
  bubbles, and reset.
- `tb_systolic_array.sv`: overlapping waves through the current 8×8 array.
- `tb_weight_roms.sv`: packed diagonal weights and synchronous read timing.
- `tb_input_buffer.sv`: image RAM reads/writes, invalid addresses, and collisions.
- `tb_result_collector.sv`: complete running sums and command/error behavior.
- `tb_layer_finish.sv`: biases, ReLU, exact rounding/rescaling, saturation,
  output scores, and padded lanes.
- `tb_uart_rx.sv`, `tb_uart_tx.sv`: actual serial-bit timing, back-to-back bytes,
  reset, and RX error cases.
- `tb_inference_core.sv`: 23 complete predictions, including 16 real images;
  every hidden byte and score is checked against the exported Python reference.
- `tb_uart_inference.sv`: byte-level packet integration, including transmit
  backpressure, 19 successful predictions / 190 exact scores, and error recovery.

The packet integration test works at the decoded-byte boundary. The separate
RX/TX tests cover serial bits. Physical-board verification additionally checks
the actual programmed top, wiring, and real UART adapter.

## Physical verification

With the current board image loaded, wiring connected, and other serial clients
closed, run:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

This sends 16 reference images and compares all 160 returned scores. It needs
the Python environment but no local model checkpoint. It reports UART-inclusive
round-trip time. See the [board guide](../docs/board-guide.md) for wiring.

## Optional architecture trace

`tb_inference_trace.sv` observes a real RTL prediction for the interactive
explorer. Run `./hardware/scripts/trace_inference.ps1` with the Python environment
and matching local integer checkpoint. The checker validates individual PE
operands/results, ROM timing, accumulation, hidden writes, and final outputs.
This is optional and is not part of the normal regression command.
