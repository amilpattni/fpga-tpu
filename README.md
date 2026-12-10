# FPGA TPU

A handwritten-digit recognizer running on a DE10-Lite FPGA. Draw a digit in the
Python app, hit Predict, and the board sends back its prediction.

<p>
  <img src="hardware/docs/media/board-setup.jpg" alt="DE10-Lite board connected to USB-Blaster and a USB-to-UART cable" width="390">
  <img src="hardware/docs/media/drawing-app.png" alt="Drawing app receiving a prediction of 7 from the FPGA over UART" width="360">
</p>

The app turns the drawing into 28×28 grayscale pixels and sends them over UART.
The FPGA runs a 784 → 64 → 10 neural network using integer weights and biases
stored on the board. One 8×8 systolic array handles both layers, with RAM holding
the values between them. The app also has CPU float and integer modes for comparison.

This is a recorded RTL prediction, slowed down so you can follow the data:

![Data moving through the inference core, including hidden RAM writes and the final prediction](hardware/docs/media/inference-walkthrough.gif)

| Current 8×8 board design | Result |
| --- | --- |
| FPGA | MAX 10 10M50DAF484C7G |
| Clock | 50 MHz; Quartus timing requirements met |
| Logic elements | 9,996 / 49,760 |
| Embedded 9-bit multiplier elements | 128 / 288 |
| M9K memory blocks | 82 / 182 |
| Simulated core calculation time | 1,201 cycles / 24.02 µs |
| Measured PC–FPGA round trip | About 75 ms at 115200 baud, including UART |

Both the float and integer models reached **97.29% accuracy on the MNIST test
set**. The FPGA matched all 160 software-reference scores across 16 test images.
The compute time above excludes image transfer; UART accounts for most of the
round trip.

To try it, follow the [Python setup](software/README.md#setup),
[Quartus walkthrough](hardware/docs/quartus-walkthrough.md), and
[UART wiring guide](hardware/docs/board-guide.md). Once the board is programmed,
double-click **Start Drawing App.cmd**. It opens FPGA mode on COM3; you can pick
a different port in the app.

- [software/](software/README.md) — drawing app, UART client, training, integer model, and benchmarks.
- [hardware/rtl/](hardware/rtl/) — the SystemVerilog design.
- [hardware/quartus/](hardware/quartus/) — project settings for the full system and standalone core.
- [hardware/mem/](hardware/mem/README.md) — model ROM files and reference data.
- [hardware/tb/](hardware/tb/README.md) and [scripts/](hardware/scripts/) — tests and commands to run them.
- [hardware/docs/](hardware/docs/) — architecture notes, setup guides, and the interactive explorer. Download/open its HTML in a browser to use it.
