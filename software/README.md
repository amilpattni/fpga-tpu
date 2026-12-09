# Software

The desktop app turns a drawing into 784 pixel values and displays a digit
prediction. You can select **Floating point**, **Integer**, or **FPGA** inference.
All three modes use the same processed 28×28 drawing.

## Setup

The verified Windows environment uses Python 3.14.2 with Tkinter. From the
repository root, create an environment if one does not already exist:

```powershell
py -3.14 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r software/requirements.txt
```

Reuse an existing `.venv`. The requirements record the tested CPU PyTorch,
torchvision, and pySerial versions. Pillow is installed with torchvision.

## Draw and predict

On Windows, double-click **Start Drawing App.cmd** in the repository root, or
the **FPGA TPU Drawing** desktop shortcut on the current PC. The launcher uses
the project's `.venv`, starts FPGA mode on COM3, and opens no persistent console.
It does not compile or program the FPGA; follow the
[Quartus walkthrough](../hardware/docs/quartus-walkthrough.md) first. The shortcut
points to this checkout, so recreate it if you move the repository. On another
PC, right-click the launcher and choose **Show more options → Send to → Desktop
(create shortcut)**, or use the Windows shortcut wizard.

The launcher is equivalent to this command:

With the [board programmed and wired](../hardware/README.md):

```powershell
.\.venv\Scripts\python.exe -m software.draw --fpga --port COM3
```

This opens the serial port automatically. Draw one digit and click **Predict**.
The app sends the image to the FPGA, waits for its ten scores, and displays the
predicted digit. Network arithmetic runs entirely on the board. UART transfers
use a worker thread so the window stays responsive.

- **Connect / Disconnect** opens or releases the selected COM port.
- **Refresh** updates the available ports.
- Selecting a CPU mode releases the FPGA port and preserves the drawing.
- Editing the drawing clears the old result until you click Predict again.
- Drawing and mode changes pause during a transfer so results match the submitted image.
- A transfer error clears the result and disconnects; reconnect after correcting it.

Opening the COM port alone does not verify the board configuration. A successful
prediction verifies the link. Close other serial clients before connecting.
The displayed FPGA time includes UART transfer, rather than compute time alone.

To start with CPU floating-point inference:

```powershell
.\.venv\Scripts\python.exe -m software.draw
```

CPU floating-point mode needs `artifacts/mnist-float.pt`; CPU integer mode needs
`artifacts/mnist-integer.pt`. FPGA-only startup needs neither: the board contains
the model, and its display scale comes from the included finishing manifest.
Use `--checkpoint`, `--integer-checkpoint`, and `--port` to override local defaults.
Arguments passed to `Start Drawing App.cmd` are forwarded to the app; for example,
`"Start Drawing App.cmd" --port COM4` overrides its default COM3 when run from Command Prompt.

Preprocessing crops the ink, fits it within 20×20 pixels while preserving its
proportions, then centres its brightness on a 28×28 black image. Blank drawings
produce no prediction. The preview shows the exact input image.

The score bars use softmax to show relative preference among digits. They are
not calibrated probabilities of correctness. For integer and FPGA scores, the
PC first applies the model's output scale for this display calculation. The
predicted digit always comes from the largest raw score.

## Model and integer arithmetic

The network is **784 inputs → 64 hidden neurons with ReLU → 10 output scores**.
Both layers have learned biases. The saved training run used 55,000 training
images, 5,000 validation images, and ten epochs, selecting the checkpoint by
validation accuracy. A separate 10,000-image MNIST test set measured performance.

| Model | Validation accuracy | Test accuracy |
| --- | ---: | ---: |
| Floating point | 97.12% | 97.29% |
| Integer | 97.14% | 97.29% |

Test predictions agreed on 99.86% of images. Equal aggregate accuracy allows
individual predictions to differ. Mouse drawings can differ from MNIST inputs.

- Pixels and hidden activations: unsigned 8-bit, 0–255.
- Weights: signed 8-bit, -127 through 127, with one scale per layer.
- Biases, running totals, and final scores: signed 32-bit.
- Layer 1 finish: bias → ReLU → integer multiply → round/shift → clamp to 0–255.
- Layer 2 finish: bias addition only; no ReLU or output rescaling on the FPGA.
- The rescaling intermediate uses 64 bits; export checks arithmetic bounds.

The current hidden multiplier is 414080 with a 30-bit right shift. Rounding adds
`2**29` before the shift. Bias quantization rounds halfway values away from zero.
`integer.py` is the exact arithmetic reference used to check hardware results.

## Train and export

These commands require/download MNIST and create local checkpoints. They are
only needed to reproduce or change the model, not to run the included FPGA design.

```powershell
.\.venv\Scripts\python.exe -m software.train
.\.venv\Scripts\python.exe -m software.quantize
.\.venv\Scripts\python.exe software/export_weights.py --rows 8 --cols 8
.\.venv\Scripts\python.exe software/export_finish.py
```

Training uses seed 42, Adam, learning rate 0.001, and batches of 64. Quantization
calibrates hidden activations on the training split. Checkpoints and datasets
stay under ignored `artifacts/` and `data/`. Exported hardware model files are
kept in Git. Regenerate all model-dependent exports together after changing a
checkpoint, rerun verification, and recompile/program the FPGA. Retraining may
produce different weights and will not necessarily reproduce the included model.
See the [memory guide](../hardware/mem/README.md) for export contents and provenance.

## Verify and benchmark

For physical-board score comparisons, disconnect the app and run:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

This checks all ten scores for each of 16 included real-image fixtures, without
requiring a local checkpoint. Only one program can own the port at a time.
The [hardware test guide](../hardware/tb/README.md) covers simulation.

For CPU compute timing and comparison with the verified FPGA cycle estimate:

```powershell
.\.venv\Scripts\python.exe -m software.benchmark
```

The [benchmark guide](docs/benchmark.md) explains what is timed, the recorded
measurements, and the comparison's limits. Compute latency and UART round-trip
latency are separate measurements.

## File guide

| File | Purpose |
| --- | --- |
| `draw.py` | Canvas, mode selection, serial connection, and result display |
| `preprocessing.py` | Convert a drawing into the model's 28×28 input |
| `fpga.py` | UART request/response client and packet validation |
| `test_fpga.py` | Physical-board score check using included fixtures |
| `model.py`, `train.py`, `data.py` | Network, training, and MNIST preparation |
| `inference.py` | Floating-point CPU predictor |
| `quantize.py`, `integer.py` | Convert the model and run exact integer inference |
| `export_weights.py`, `export_finish.py` | Model ROM files, constants, and reference fixtures |
| `benchmark.py` | Single-image CPU timing and FPGA estimate comparison |
| `check_inference_trace.py` | Check a captured RTL trace for the interactive explorer |
