# Inference architecture

The current network has 784 input pixels, 64 hidden neurons, and ten output
scores. One 8×8 systolic array performs both layers. The surrounding controllers
choose the operands, store intermediate values, and return the final result.

## Complete prediction

1. **Receive the image.** `uart_rx.sv` supplies bytes to
   `uart_inference_controller.sv`. The controller writes the 784 pixels into
   `inference_core.sv`'s image buffer, validates the request CRC, and starts inference.
2. **Calculate a hidden group.** `inference_core.sv` gives `stream_feeder.sv`
   a starting weight address and the number of eight-input sets to process.
   The feeder requests pixels from `input_buffer.sv` and matching diagonal words
   from `weight_roms.sv`.
3. **Stream through the array.** The feeder aligns pixels, zero starting sums,
   and weight addresses. ROM data reaches the appropriate `pe.sv` instances in
   `systolic_array.sv`. Pixels move right; partial sums move down.
4. **Accumulate complete neurons.** `result_collector.sv` adds each valid bottom
   result to its column's running total. For layer 1, each neuron needs 98 sets
   of eight inputs. The collector signals completion after all results arrive.
5. **Finish and store.** The core starts `layer_finish.sv`, which adds one bias
   per completed neuron, applies ReLU, and rescales, rounds, and clamps to 0–255.
   The core writes the eight resulting bytes to one word of `hidden_buffer.sv`.
6. **Repeat for all 64 hidden values.** Eight neuron groups fill the hidden RAM.
7. **Reuse the array for layer 2.** The core selects hidden RAM as the input source,
   changes weight addresses and input counts, and uses the same feeder and array.
   Each output neuron now needs eight sets of eight hidden values.
8. **Save scores and select the digit.** Layer finish adds output biases, with
   no ReLU or rescaling. The core stores ten signed scores and scans them for
   the largest value. Equal scores select the lowest digit.
9. **Return the result.** The packet controller passes the digit and scores to
   `uart_tx.sv`. The app validates the response and displays it.

The output layer uses two groups: eight real neurons, then two real neurons and
six padded lanes. Only the ten real scores are stored and compared.

## Memory and number formats

| Storage | Contents | Written by | Read by |
| --- | --- | --- | --- |
| Image RAM | 784 unsigned 8-bit pixels | UART controller through the core | Feeder during layer 1 |
| Weight ROMs | Signed 8-bit weights, packed by array diagonal | Initialized when FPGA is programmed | Feeder-controlled reads for both layers |
| Bias ROM | Signed 32-bit biases, eight per word | Initialized when FPGA is programmed | Layer finish |
| Collector registers | Eight signed 32-bit running totals | Result collector | Layer finish after group completion |
| Hidden RAM | 64 unsigned 8-bit activations, eight per word | Core after layer finish | Feeder during layer 2 |
| Score registers | Ten signed 32-bit final scores | Core after output bias addition | Digit selection and UART controller |

`rom.sv` is a generic synchronous ROM. `weight_roms.sv` instantiates one ROM for
each of the 15 diagonals and connects each packed byte to its PE weight input.
The exporter arranges these words beforehand; there is no runtime rearrangement
of the trained matrices. ROMs and input RAMs return a requested word with
one-clock read latency.

The image and hidden RAMs expose matching eight-byte read interfaces. Layer
switching selects the source at the core, so no copying pass is needed.

## Continuous computation

A set of eight input values starts every clock within a neuron group. The
feeder does not wait for a set to reach the bottom before starting the next one.
It staggers input rows, starting sums, and diagonal ROM reads to match the PE
pipeline. Consecutive waves overlap throughout the array.

Each PE has two registered stages: multiply and retain the incoming sum, then
add and forward the pixel. It accepts a new aligned triple every clock when
pixel-valid, weight-valid, and sum-valid are all asserted. Valid signals mark
usable values; they do not queue or stall mismatched operands. Weights are
streamed directly into the multiply stage, with no separate PE loading phase.

After a neuron's full input range, the core drains the array, finishes and stores
that group, then starts the next group. These group-boundary cycles are part of
the verified 1,201-cycle inference time. Continuous streaming across group
boundaries would require a revised schedule and verification.

## Core control

| State | Purpose |
| --- | --- |
| IDLE | Wait for start after the caller has loaded a complete image |
| LAUNCH | Start the feeder and collector for the selected neuron group |
| WAIT_SUM | Wait for complete running totals; start layer finish |
| WAIT_FINISH | Wait for finished hidden values or output scores |
| STORE | Store the group and advance to the next group |
| LAYER2 | Select hidden RAM and output-layer settings |
| PICK / SCAN | Find the largest of the ten stored scores and report completion |

The core reports busy, done, outputs_valid, scores, predicted_digit, and error
to `de10_lite_top.sv`, which connects them to the UART controller. The core itself
does not count loaded image bytes; the UART controller enforces complete loading
before start and provides communication timeouts and a core watchdog.

Reset aborts work and clears control/valid state. Working RAM is not erased;
a new complete prediction overwrites its required image and hidden data.

The PE, array, buffers, feeder, and collector expose size or width parameters.
The integrated core, bias layout, and current exports target 784 → 64 → 10 with
an 8×8 array. Those layouts and control counts must be extended and tested when
changing the complete configuration.

Use the [interactive explorer](inference-core-explorer.html) to follow the
actual recorded clock edges and inspect individual operands and memory accesses.
