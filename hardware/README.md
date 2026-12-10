# Hardware

The working design receives an image over UART, runs both neural-network layers
on one 8×8 systolic array, and returns ten scores plus the predicted digit.
It targets the DE10-Lite's MAX 10 10M50DAF484C7G at 50 MHz.

## Build and program

For a guided first run, follow the [step-by-step Quartus walkthrough](docs/quartus-walkthrough.md).

Use **Quartus Prime Lite 25.1** with MAX 10 device support, the toolchain used to
verify this design. Open `hardware/quartus/fpga_tpu.qpf`.

| Revision | Use |
| --- | --- |
| `full_system` | Complete design with physical board pins; use this to program the board |
| `standalone_core` | Standalone inference core with virtual I/O pins; useful for resource and timing checks |

1. Select revision **full_system** and choose **Start Compilation**.
2. Check the compilation report and Timing Analyzer: setup and hold requirements
   should be met, with no unconstrained paths or critical warnings.
3. Open **Tools → Programmer**. Select **USB-Blaster**, mode **JTAG**.
4. Auto Detect the board and assign
   `hardware/build/quartus/full_system/full_system.sof` to its 10M50DA device.
5. Enable **Program/Configure** and click **Start**.

The `.sof` temporarily configures the FPGA. Reload it after power loss.
KEY0 resets the running design. LEDR0–2 are held off in the main design.

The [wiring guide](docs/board-guide.md) shows the connections.
[UART packet details](docs/uart-protocol.md) are separate. With the board programmed and the drawing app disconnected,
check its results from the repository root:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

## Files and connections

```text
de10_lite_top.sv
  ├─ uart_rx.sv / uart_tx.sv
  ├─ uart_inference_controller.sv
  └─ inference_core.sv
       ├─ input_buffer.sv / hidden_buffer.sv
       ├─ stream_feeder.sv
       ├─ weight_roms.sv → rom.sv
       ├─ systolic_array.sv → pe.sv
       ├─ result_collector.sv
       └─ layer_finish.sv → rom.sv (biases)
```

`weight_roms.sv` is generated under `mem/weights_8x8/`; the other modules are
under `rtl/`. The [architecture guide](docs/architecture.md) explains who sends
data to whom and how the two layers share the array.

| Location | Contents |
| --- | --- |
| `rtl/` | Synthesizable working modules |
| `quartus/` | Shared device settings and the two maintained revisions |
| `constraints/` | Board pins, board timing, and core-check timing |
| `mem/` | Current weights, biases, finishing constants, and reference fixtures |
| `tb/` | Current block and integration testbenches |
| `scripts/` | Simulation commands and optional trace capture |
| `build/` | Ignored reports, simulator files, and local experiments |

The active output folders are:

```text
build/
  quartus/
    full_system/       Complete board reports and full_system.sof
    standalone_core/   Standalone inference-core reports
  sim/
    blocks/            Current unit-test outputs
    standalone_core/   Complete core simulation
    full_system/       UART/controller/core integration simulation
    trace/             Recorded architecture trace and checked dataset
  previous_checks/     Historical outputs and one-off experiments, local only
```

The `.qpf` and `.qsf` files under `quartus/` define what to build. Generated
outputs stay under `build/` so the maintained project files remain easy to find.
`previous_checks/` is an archive, not another working checkout. Edit the source
files in this repository; the launcher and active Quartus revisions use them.

## Verify the design

Install Icarus Verilog, then run from the repository root:

```powershell
./hardware/scripts/test_all.ps1
```

This checks important blocks, both-layer inference, and UART packet handling.
The normal tests use the included fixtures and do not regenerate ROM files or
need Python checkpoints. See the [test guide](tb/README.md) for individual checks
and tool-path settings. These simulations do not program or access the board.

The current complete-board compilation uses 9,996 logic elements, 128 embedded
9-bit multiplier elements, and 82 M9Ks. It meets the 50 MHz target. The core
simulation takes 1,201 cycles, or 24.02 µs, excluding communication. Physical
UART checks matched all 160 scores from 16 reference images, and live drawings
have been verified through the app.

## Interactive reference

Open [inference-core-explorer.html](docs/inference-core-explorer.html) in a browser
to inspect the recorded cycle-by-cycle trace. Its editable inline source is
[inference-core-explorer.fragment.html](docs/inference-core-explorer.fragment.html).
Both are kept as project references.

To capture and independently check a new trace:

```powershell
./hardware/scripts/trace_inference.ps1
```

Trace checking additionally needs the Python environment and matching local
integer checkpoint. Outputs stay under `build/sim/trace/`. Capturing a trace
does not automatically update the explorer's embedded data; update and verify
the explorer when the RTL schedule changes.

The [RTL build reference plan](docs/rtl-build-plan.md) remains available for
future changes. Older milestone-only builds and diagnostic designs are no longer
part of the maintained project; previously committed versions remain in Git history.
