# fpga-tpu

FPGA accelerator for handwritten digit recognition on the **DE10-Lite**
(MAX 10 10M50DAF484C7G), using integer arithmetic and an **8x8 systolic array**.

The current model is **784 inputs -> 64 hidden neurons -> 10 digit scores**.
The same array runs both layers. The building blocks expose size/width parameters;
the complete inference controller and finishing layout currently target this
specific two-layer model and 8x8 configuration.

## Current status

- Working trained floating-point and integer software models, plus a drawing app.
- Complete synthesizable inference core: image RAM, streamed weight ROMs, feeder,
  systolic array, result collector, bias/ReLU/rescaling, hidden RAM, and controller.
- Automatic group/layer sequencing, ten stored scores, and predicted-digit selection.
- 23 inference simulation runs passed, including real MNIST images and reset/restart.
- All tested hidden values and final scores match the integer Python reference.
- Quartus Lite 25.1 compilation meets the 50 MHz target: 9,363 logic elements,
  128 embedded 9-bit multiplier elements, and 82 of 182 M9K memory blocks.
- Simulated inference latency: **1,201 cycles / 24.02 us at 50 MHz**, excluding
  image loading and communication.
- UART RX/TX and echo integration pass simulation and Quartus checks. The board
  echo image was programmed and all 768 physical PC-to-FPGA echo bytes matched
  on COM3 at 115200 baud (8N1).
- The main `de10_lite_top.sv` now connects UART packets to automatic inference.
  All ten scores for each of 16 real MNIST images matched the reference on the
  physical FPGA (160 exact scores). Latest UART round trip averaged 74.6 ms at 115200 baud.
- The complete board design meets 50 MHz timing: 9,996 logic elements, 128
  embedded 9-bit multiplier elements, and 82 M9Ks.
- The drawing app now supports live FPGA predictions over UART. Physical-board
  results for test drawings match the integer software reference exactly, and
  transfers run without freezing the interface.

## Project map

| Location | Contents |
| --- | --- |
| [software/](software/README.md) | Training, integer conversion, prediction, drawing app, and ROM/reference exporters |
| [hardware/rtl/](hardware/rtl/) | Synthesizable modules; `inference_core.sv` connects the complete calculation |
| [hardware/tb/](hardware/tb/) | Self-checking block and integration testbenches |
| [hardware/quartus/](hardware/quartus/) | One Quartus project with separate milestone-check revisions |
| [hardware/mem/](hardware/mem/README.md) | Selected trained-model ROM initialization and small reference-vector exports |
| [hardware/scripts/](hardware/scripts/) | Repeatable simulation and trace checks |
| [hardware documentation](hardware/README.md) | Interfaces, timing, resources, architecture, and build reference plan |
| [project plan](PROJECT_PLAN.md) | Overall development milestones |

## Inspect the hardware

Open `hardware/quartus/fpga_tpu.qpf` in Quartus Prime Lite with MAX 10 support.
Use **inference_check** to inspect the standalone core with virtual pins, or
**de10_lite** for the complete real-pin UART inference design. Program the latter's
`hardware/build/quartus/de10_lite/de10_lite.sof` through USB-Blaster for temporary
board configuration. See the hardware guide for wiring and protocol details.
Generated reports remain under `hardware/build/`.

With the full image programmed and the UART wiring connected:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

To draw and predict on the board:

```powershell
.\.venv\Scripts\python.exe -m software.draw --fpga --port COM3
```

The app opens the port, then waits for you to draw and click **Predict**. CPU
floating-point and integer modes remain available for comparison. Close other
serial clients before connecting.

## Interactive architecture walkthrough

The [standalone walkthrough](hardware/docs/inference-core-explorer.html) follows
an actual RTL prediction through every clock edge. Download/open the HTML in a
browser to step through cycles and inspect modules, connections, PEs, RAM writes,
weight addressing, and final scores. GitHub displays the HTML source rather than
running it. The [inline source](hardware/docs/inference-core-explorer.fragment.html)
is also retained for future updates.

## Reproduction notes

The current setup uses Windows PowerShell, Quartus Prime Lite 25.1, and Icarus
Verilog. Simulation scripts currently point to Icarus under `C:/iverilog/bin`.
See the software and hardware READMEs for environment setup and individual tests.

Downloaded MNIST data, `.venv`, trained PyTorch checkpoints, and compiler outputs
are intentionally excluded. The selected ROM exports are included, so Quartus
can compile the current model without retraining. FPGA mode in the drawing app
also works without local checkpoints. Scripts that regenerate exports or run CPU
inference require local checkpoints/data; follow the software guide to recreate
them. Retraining may select different weights, so regenerate all
model-dependent ROMs and references together when changing checkpoints.
