# Software

`model.py` defines the floating-point digit network. Each input image is flattened
into 784 pixel values. The first layer produces 64 values, ReLU replaces negative
values with zero, and the second layer produces ten scores for digits 0 through 9.
Both layers include learned biases. Training will teach the weights and biases.

The model accepts a floating-point tensor shaped `(batch_size, 784)` and returns
raw scores shaped `(batch_size, 10)`. The digit with the highest score is the
prediction. These scores are called logits and can be passed directly to
PyTorch's cross-entropy loss during training.

To try the model from the repository root in PowerShell, run:

```powershell
.\.venv\Scripts\python.exe -c "import torch; from software.model import DigitModel; model = DigitModel(); print(model); print('Output shape:', model(torch.zeros(1, 784)).shape)"
```

The output shape should be `torch.Size([1, 10])`. The weights are initialized
randomly, so meaningful digit predictions require training.

## MNIST inputs

Run the data preview from the repository root:

```powershell
.\.venv\Scripts\python.exe -m software.data
```

The first run downloads MNIST into `data/`, which Git ignores. Later runs reuse
those files. MNIST provides 60,000 training images and 10,000 test images with
their correct digit labels. We will use the test set to measure accuracy.

Each image has 28 rows and 28 columns. `prepare_image` divides pixel brightness
by 255 and flattens the image row by row into 784 floating-point values. Black
becomes 0, white becomes 1, and gray becomes a value between them. Labels remain
integers from 0 through 9.

The preview groups 64 images into an input tensor shaped `(64, 784)`, alongside
64 labels. It also saves `data/mnist-example.png` so you can inspect the first
image. This batch size is a preview setting and can be adjusted during training.

## Train the floating-point baseline

From the repository root, run:

```powershell
.\.venv\Scripts\python.exe -m software.train
```

This reserves 5,000 of the original 60,000 training images for validation and
trains on the remaining 55,000 for ten epochs, using Adam with a learning rate
of 0.001 and batches of 64. Cross-entropy
loss compares the ten raw scores with each image's correct label. Backpropagation
and the optimizer adjust the weights and biases to reduce that loss.

The training images are shuffled each epoch. Seed 42 fixes the training/validation
split, initial weights, and shuffle sequence for repeat runs in the same
environment. Four CPU threads
are used by default. Results can vary across library versions and computers.

After every epoch, the script measures validation loss and accuracy without
updating weights. It keeps the weights with the highest validation accuracy,
using lower validation loss to break a tie. After all ten epochs, it restores
those selected weights and measures accuracy once on the separate 10,000-image
test set. This selection allows us to keep an earlier epoch if later training
generalizes less well. Validation and test images never update the weights.
The checkpoint is saved to
`artifacts/mnist-float.pt`, including weights, biases, training settings, losses,
preprocessing description, and test accuracy. Git ignores this generated folder.
Rerunning the command replaces the checkpoint after the new run completes.

The initial run on December 7, 2026 used five epochs and all 60,000 training
images, without a validation split. It achieved **96.84%
test accuracy (9,684 of 10,000 correct)**, with test cross-entropy loss 0.103256.
Mean training loss fell from 0.3972 in epoch 1 to 0.0946 in epoch 5. Reloading the
saved checkpoint and evaluating the full test set reproduced that accuracy.
That original checkpoint is retained as `artifacts/mnist-float-5epochs.pt`.

The ten-epoch run on the same date used the 55,000/5,000 training/validation
split and selected epoch 10, with **97.12% validation accuracy** and validation
loss 0.100302. Its final test accuracy was **97.29% (9,729 of 10,000 correct)**,
with test loss 0.087817. Reloading the selected checkpoint reproduced both
validation and test results. Validation loss was nearly flat between epochs
9 and 10 (0.1002 and 0.1003), while validation accuracy rose from 97.08% to
97.12%. The selected epoch follows the validation-accuracy rule described above.
This measures performance on MNIST; drawings from the future application will
also need preprocessing checks and testing.

Settings can be adjusted with `--epochs`, `--batch-size`, `--learning-rate`,
`--seed`, `--threads`, and `--output`. Use a different output path to keep another
run, for example `--output artifacts/experiment.pt`.

To load the trained weights in Python from the repository root:

```python
import torch
from software.model import DigitModel

checkpoint = torch.load("artifacts/mnist-float.pt", map_location="cpu", weights_only=True)
model = DigitModel()
model.load_state_dict(checkpoint["model_state_dict"])
model.eval()
# Pass batches prepared with software.data.prepare_image to model inside
# torch.inference_mode(). The highest-scoring digit is scores.argmax(dim=1).
```

The existing environment uses Python 3.14.2. To install the recorded CPU PyTorch
and torchvision versions in a fresh environment, run:

```powershell
.\.venv\Scripts\python.exe -m pip install -r software/requirements.txt
```

## Draw a digit

From the repository root, launch the local desktop app:

```powershell
.\.venv\Scripts\python.exe -m software.draw
```

Draw one digit using the left mouse button, then click Predict. That click
processes the finished drawing and runs inference. The input preview and scores
appear together. Starting another stroke clears the previous preview and result
until you click Predict again. Clear resets the drawing, input preview, and
results.

The Model input preview shows the exact grayscale image supplied to the model.
Preprocessing crops the ink, preserves its proportions while fitting it within
20 by 20 pixels, and centres its brightness on a 28 by 28 black image. The same
pixel scaling and row order used for MNIST then produce the 784 input values.
Blank drawings show no prediction.

The ten displayed percentages are softmax-normalized model scores. They show
how the model ranks the digits and are not calibrated estimates of correctness.
Accuracy on mouse drawings needs separate testing from the MNIST test result.

The app uses Tkinter supplied with the standard Windows Python installation,
Pillow already installed with torchvision, and the existing PyTorch environment.
It loads `artifacts/mnist-float.pt`. To use another checkpoint, pass
`--checkpoint artifacts/another-model.pt`.

- `draw.py` handles the canvas and result display.
- `preprocessing.py` produces a 28 by 28 image from a drawing.
- `inference.py` loads the floating-point model and returns ten raw scores from
  784 input values. Future integer and FPGA inference can use the same inputs
  and return scores to the interface.

## Integer software reference

Convert the trained floating-point model and measure accuracy:

```powershell
.\.venv\Scripts\python.exe -m software.quantize
```

The converter uses the original 55,000 training images to calibrate the hidden
range. The 5,000 validation images and 10,000 test images are evaluated separately.
It saves `artifacts/mnist-integer.pt` with integer parameters, scales, rescaling
constants, calibration details, and accuracy measurements. Rerunning replaces
this integer checkpoint. The floating-point checkpoint is read as the source.

The December 7, 2026 conversion achieved 97.14% validation accuracy and 97.29%
test accuracy. The floating-point results were 97.12% and 97.29%, respectively.
Test predictions agreed on 99.86% of images. Equal aggregate accuracy allows
individual predictions to differ.

The arithmetic contract is as follows.

- Input pixels and stored ReLU outputs are unsigned 8-bit values, from 0 to 255.
- Weights are signed 8-bit values, limited to -127 through 127, with one scale
  per layer. The scale is the layer's largest absolute weight divided by 127.
- The input scale is 1/255. The hidden scale is the largest floating-point ReLU
  output on the calibration images divided by 255.
- Biases are rounded to signed 32-bit integers using the product of that layer's
  input and weight scales. Conversion rounds to nearest with ties away from zero.
- Accumulate each dot product and bias in signed 32-bit range. Export checks an
  absolute-sum bound covering every possible input and every partial sum.
- After layer 1, apply ReLU, multiply by the exported integer multiplier, add
  `2**29`, and shift right 30 bits. The multiplier approximates
  `input_scale * hidden_weight_scale / hidden_scale * 2**30` rounded to nearest.
  This nonnegative calculation rounds halfway cases upward. Clamp to 0–255.
- The rescaling multiply uses a signed 64-bit temporary, with its bound checked
  during export. FPGA rescaling will need to implement the same operation.
- Keep layer 2's ten scores in signed 32-bit form. All ten share the exported
  output scale, so their integer values can be compared directly.

`integer.py` performs inference entirely with integer operations, using int64
software temporaries to calculate the specified results exactly. The bounds
checked during conversion establish that the dot products fit signed 32-bit
hardware accumulators. The converter uses floating-point arithmetic to select
scales and export parameters.

To run one image through the saved integer model:

```python
from software.integer import IntegerPredictor

predictor = IntegerPredictor()
# pixels is a torch.uint8 tensor containing 784 processed grayscale image bytes.
scores = predictor.predict(pixels)
digit = scores.argmax().item()
```

The drawing app has an Inference selector for Floating point, Integer, and FPGA.
Draw once, select a mode, and click Predict. Switching modes preserves the
drawing and clears the old result, allowing you to compare both modes by
clicking Predict again. All three modes use the same processed 28 by 28 image.

Integer mode passes the 784 grayscale bytes directly to `IntegerPredictor`.
The predicted digit comes from the largest raw integer score. For displaying
softmax percentages, the app multiplies the scores by the exported output scale
on the PC. Integer network inference remains entirely integer arithmetic.
The integer checkpoint is loaded when you first select Integer. If it is
missing, the app explains how to generate it and returns to Floating point.
Use `--integer-checkpoint artifacts/another-integer.pt` for a different export.

## FPGA weight export

Run `.venv/Scripts/python.exe software/export_weights.py --rows 8 --cols 8`
from the repository root to export the integer checkpoint's weights for an
8x8 array. Change rows/cols and regenerate when changing array dimensions.
The exporter verifies every weight and padded lane and writes diagonal ROM
contents, wiring, reference words and a provenance manifest under
`hardware/mem/weights_8x8/`. See the hardware README for the address layout,
simulation command and Quartus weight_rom_check revision. Biases and finishing
constants are exported by `software/export_finish.py` into `hardware/mem/finish_8/`.

## Single-image compute benchmark

From the repository root:

```powershell
.\.venv\Scripts\python.exe -m software.benchmark
```

This measures the work corresponding to the FPGA core: one image's network
calculations through ten scores and selection of the predicted digit. It excludes
loading models/images from disk, drawing preprocessing, UART transfer, and GUI
updates. CPU measurements include Python/PyTorch dispatch, tensor allocation,
network arithmetic, and converting argmax to a Python scalar. This is a
single-image latency benchmark; no batch of images is processed in one timed call.

The benchmark reports three baselines:

- `integer_prepared`: caches parameters and int32 input representations before
  timing. Uses int32 dot products/biases, int64 rescaling, rounding and saturation,
  then returns scores and argmax. This avoids charging per-call weight conversion
  to the compute comparison. It is not an optimized packed-int8 CPU implementation.
- `integer_app`: calls the existing `integer_scores` reference, including its
  per-call int64 parameter/input conversions, then selects argmax. This represents
  the arithmetic path currently used by the integer drawing application.
- `float_prepared`: runs the floating-point CPU model with prepared normalized
  inputs, then selects argmax. This is a useful conventional CPU baseline, not
  bit-identical integer arithmetic. It is skipped if its checkpoint is absent.

Immutable parameter/input preparation is outside timing. The default uses one
PyTorch CPU thread, 200 warmup predictions per method, and seven rounds of 1,000
individually timed predictions per method, cycling through 16 real-image hardware
fixtures. Method order alternates between rounds. Python cyclic GC is disabled
only during timing and restored afterward; reference-count cleanup still occurs.
Prepared integer outputs/digits are checked before timing on those 16 images,
all-zero/all-255 inputs, and 16 reproducible random images. Accumulator/rescaling
bounds are checked for the loaded parameters.

Median, P95 and P05 latency, round medians, sample counts, environment versions,
checkpoint/fixture hashes, and comparison assumptions are saved to
`artifacts/benchmark-inference.json` (ignored by Git).

Measured December 9, 2026 on this Windows machine with Python 3.14.2,
PyTorch 2.15.0+cpu, one CPU thread and batch size one:

| Method | Median per image | P95 | CPU median / FPGA estimate |
| --- | ---: | ---: | ---: |
| Prepared integer CPU | 47.70 us | 50.80 us | 1.99x |
| Current integer app path | 84.70 us | 94.10 us | 3.53x |
| Prepared floating-point CPU | 27.40 us | 28.20 us | 1.14x |
| FPGA core estimate | 24.02 us | Not measured | 1.00x |

The hardware denominator is the verified 1,201-cycle start-to-done simulation
latency at the 50 MHz target that currently passes Quartus timing. It includes
group/layer control, hidden RAM writes, and argmax, but excludes external image
loading and result transfer. It is not a measurement on the physical board.
Ratios greater than one mean the FPGA estimate is faster than that particular
software baseline. They do not establish a speedup over every CPU implementation;
the floating-point comparison is especially close and timing varies with system
load, power state, libraries and implementation choices.

A four-thread run produced medians of 49.10 / 83.20 / 27.80 us for the same three
CPU methods. More threads did not materially improve this small batch-one model.
To repeat or change sampling:

```powershell
.\.venv\Scripts\python.exe -m software.benchmark --threads 4 --output artifacts/benchmark-inference-4threads.json
.\.venv\Scripts\python.exe -m software.benchmark --rounds 10 --samples 2000
```

`--fpga-cycles` and `--fpga-mhz` override the comparison assumptions. Update them
from verified RTL cycle counts and achieved timing when changing the hardware;
changing these options does not change the actual FPGA design.

## Physical FPGA client

`fpga.py` provides `FpgaPredictor(port='COM3')` with the same uint8[784] input
and signed int32[10] score output as integer software inference. It returns the
hardware scores and exposes the returned prediction as `last_digit`. Weights,
biases, rescaling and layer control all run on the FPGA. The PC performs packet
encoding/CRC validation and checks that hardware argmax agrees with its scores.
The drawing app's FPGA mode uses this client directly; CPU inference is only
used when you select a CPU mode.

The client uses [pySerial 3.5](https://pypi.org/project/pyserial/), pinned in
requirements.txt. Install into the existing environment if needed:

```powershell
.\.venv\Scripts\python.exe -m pip install --index-url https://pypi.org/simple pyserial==3.5
```

With the `de10_lite` .sof loaded and UART wiring connected, run:

```powershell
.\.venv\Scripts\python.exe -m software.test_fpga --port COM3
```

This sends the included 16 real-image hardware fixtures, checks every returned
score against the included golden scores, and prints communication-inclusive
round-trip times. It does not require the local PyTorch model checkpoints or
MNIST download. Weight and finishing manifests must identify the same checkpoint.
Use `--images 1` for a first smoke test. The physical 16-image run passed on
December 9, 2026: 160 exact scores. The latest run after removing optional board
LED diagnostics averaged 74.6 ms for the UART round trip.

### Live drawing on the FPGA

With the same board image and wiring, start the drawing app in FPGA mode:

```powershell
.\.venv\Scripts\python.exe -m software.draw --fpga --port COM3
```

This opens COM3 automatically. Draw a digit and click **Predict**. The PC
preprocesses the drawing into 784 unsigned pixel bytes, sends them to the FPGA,
and displays the ten returned scores and predicted digit. All network arithmetic
runs on the board. Transfers run in a background thread so the window stays
responsive. The displayed time includes sending the image and receiving the
response; it is not a measurement of FPGA compute time alone.

You can also select **FPGA** in the existing app, choose the adapter's COM port,
and click **Connect**. **Refresh** updates the available ports. Opening the port
does not verify the programmed design; a successful prediction verifies the link.
**Disconnect**, selecting a CPU mode, or closing the window releases the port.
Drawing, mode changes, and additional predictions are temporarily disabled during
a transfer so the displayed result always belongs to the submitted drawing.

FPGA-only startup needs no local PyTorch model checkpoints: weights and biases
are already on the board. For display percentages, the PC reads `output_scale`
from `hardware/mem/finish_8/manifest.json` and applies softmax to the returned
integer scores. This display calculation does not change the hardware prediction.
The manifest must belong to the model programmed into the FPGA. Regenerating
finishing exports also updates this scale. CPU modes still need their respective
local checkpoints.

On a transfer error, the app clears the result and disconnects. Check the board
configuration/wiring, then reconnect; the app does not substitute a CPU result.
The live GUI path was checked against physical FPGA scores on December 9, 2026,
including CPU mode switching, reconnect, timeout recovery, and closing during a
transfer.

The protocol is fixed-size, CRC-protected and stop-and-wait; see hardware/README.md
for the byte layout, status codes and reset behavior. One client owns the serial
port at a time. Close other serial programs. A response timeout, corrupt packet,
or error status closes the client instead of silently retrying into an incomplete
transaction; reset/re-establish the link before retrying. KEY0 or FPGA power loss
aborts a transaction; power loss also requires reloading the temporary .sof.
