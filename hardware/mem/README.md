# Model memory files

These are required inputs to the current hardware build and its tests.
They are kept in Git so the design can be compiled and simulated without
retraining or downloading MNIST.

## Current 8×8 model

| File | Purpose |
| --- | --- |
| `weights_8x8/diagonal_N.hex` | Packed signed weights for each of the 15 array diagonals |
| `weights_8x8/weight_roms.sv` | Generated ROM instances and wiring to PE weight inputs |
| `weights_8x8/reference_tiles.hex` | Independent row-major reference words for ROM tests |
| `weights_8x8/manifest.json` | Model identity, file hashes, dimensions, addresses, and byte ordering |
| `finish_8/biases.hex` | Packed hidden/output biases |
| `finish_8/constants.svh` | Hidden-layer integer multiplier and shift |
| `finish_8/pixels.hex`, `hidden.hex`, `scores.hex` | Sixteen input images and expected intermediate/final values |
| `finish_8/vectors.hex` | Reference finishing cases, including boundary conditions |
| `finish_8/manifest.json` | Matching model identity, hashes, fixture count, and score display scale |

Weights, biases, and constants are hardware build inputs. Reference images and
expected values are only used by tests; they are not used to generate predictions
inside the FPGA. `output_scale` is used on the PC to display score percentages.

Each diagonal word contains the weights needed by its PEs for one eight-input
set and neuron group. Its address is:

```text
layer base + neuron group × input-set count + input-set index
```

Layer 1 uses addresses 0–783; layer 2 uses 784–799. The physical ROM depth is
1024, with zero-filled tail words. Unused output-neuron lanes are also zero.
Synchronous ROM reads take one clock. The exporter arranges the packed words
before synthesis; the FPGA reads and wires them directly to PEs.

## Regeneration

With a local integer checkpoint and MNIST test data prepared as described in
the [software guide](../../software/README.md#train-and-export):

```powershell
.\.venv\Scripts\python.exe software/export_weights.py --rows 8 --cols 8
.\.venv\Scripts\python.exe software/export_finish.py
```

Run from the repository root. The weight and finishing manifests must identify
the same checkpoint. Verify all exports, then recompile/program after a model
change. The normal regression scripts read the included fixtures without
overwriting them.

Only the active 8×8 export is maintained in Git. Other array dimensions can be
exported for local experiments, but the complete controller/finishing layout
also needs adaptation before those dimensions can run the full model.
Compile only one generated `weight_roms` module per design. Simulations use
`hardware/quartus/` as their working directory so ROM initialization paths match
the Quartus build.
