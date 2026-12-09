# Single-image compute benchmark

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
