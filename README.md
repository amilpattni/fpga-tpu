# FPGA TPU — Handwritten Digit Recognition

A working FPGA accelerator that recognizes digits drawn in a desktop app.
The project uses an **8×8 systolic array** on a **Terasic DE10-Lite** board to
run a small neural network using integer arithmetic.

## How it works

**Draw a digit → click Predict → send pixels over UART → run the network on the FPGA → display the result.**

The app converts your drawing into a 28×28 grayscale image. The FPGA receives
those 784 pixel values and runs a **784 → 64 → 10** neural network using weights
and biases stored on the board. The same systolic array is reused for both layers.
The FPGA returns ten digit scores and the predicted digit.

The app also supports CPU floating-point and integer inference for comparison.

## What is working

- Live drawing-to-FPGA predictions over USB-to-UART.
- Complete RTL for communication, memory, calculation, and inference control.
- Exact agreement between the tested FPGA scores and the integer software reference.
- **97.29% MNIST test accuracy** for both the trained floating-point model and its
  integer version. Accuracy on mouse drawings can differ.

| Current 8×8 board design | Result |
| --- | --- |
| FPGA | MAX 10 10M50DAF484C7G |
| Clock | 50 MHz; Quartus timing requirements met |
| Logic elements | 9,996 / 49,760 |
| Embedded 9-bit multiplier elements | 128 / 288 |
| M9K memory blocks | 82 / 182 |
| Simulated core calculation time | 1,201 cycles / 24.02 µs |
| Measured PC–FPGA round trip | About 75 ms at 115200 baud, including UART |

The calculation time excludes image transfer. UART currently accounts for most
of the time you wait after clicking Predict. Physical-board checks passed all
160 scores from 16 reference images, followed by live drawing tests.

## Try it

1. Set up Python using the [software guide](software/README.md#setup).
2. Compile and program the board using the [Quartus walkthrough](hardware/docs/quartus-walkthrough.md).
3. Connect the UART adapter using the [wiring guide](hardware/docs/board-guide.md).
4. Double-click **Start Drawing App.cmd** in the repository root. On the current
   PC, the **FPGA TPU Drawing** desktop shortcut runs the same launcher.

The equivalent command is:

```powershell
.\.venv\Scripts\python.exe -m software.draw --fpga --port COM3
```

Use your adapter's COM port if it differs. Draw a digit and click **Predict**.
FPGA mode uses the included model ROM files and needs no local training checkpoint.
CPU modes require local checkpoints; see the software guide.

## Repository guide

| Folder | Purpose |
| --- | --- |
| [software/](software/README.md) | Drawing app, UART client, model training, integer reference, and benchmarks |
| [hardware/rtl/](hardware/rtl/) | Working SystemVerilog design |
| [hardware/quartus/](hardware/quartus/) | Board build and standalone inference-core check |
| [hardware/constraints/](hardware/constraints/) | FPGA pins and timing constraints |
| [hardware/mem/](hardware/mem/README.md) | Current model ROM contents and small reference fixtures |
| [hardware/tb/](hardware/tb/README.md) | Tests for the current design |
| [hardware/docs/](hardware/docs/) | Architecture, board connection, and development reference |

The [interactive architecture walkthrough](hardware/docs/inference-core-explorer.html)
shows data moving through an actual simulated prediction. Download/open the HTML
in a browser; GitHub shows its source. The [project plan](PROJECT_PLAN.md) tracks
completed work and possible next steps.

The building blocks are parameterized, but the complete controller and model
exports currently target this two-layer network and 8×8 array. Changing the
complete configuration requires updating their layouts and verifying the result.

Datasets, local checkpoints, compiler outputs, and retired experiments are kept
out of the current repository. Essential model files and tests are included so
the current hardware can be built and simulated without retraining.
