# RTL build reference plan

This is the retained development plan. The complete 8x8 board design is now working;
use this sequence when extending or rebuilding a block.


This is a flexible reference for building and verifying the hardware. Adjust
the order, module boundaries, and implementation details as the design develops.
Keep changes consistent with the project goal and exact integer arithmetic.

Build small blocks, verify them, then connect them into progressively larger
systems. Parameterize rows, columns, and number widths from the beginning.

The usual order for each block is:

**Write RTL → write testbench → simulate and fix failures → check synthesis in Quartus.**

At the integration checkpoints below, also run the fitter and timing analysis.

### 1. Establish the hardware interfaces

Define the clock, reset, number formats, memory layout, and meanings of `start`,
`busy`, `valid`, and `done`. Define memory-port ownership and read latency.

### 2. Build one processing element

**Write `pe.sv` → build its testbench → simulate → check Quartus mapping and timing.**

Verify multiplication, partial-sum addition, pixel forwarding, streamed weights,
and valid timing. Test negative weights, zero pixels, bubbles, consecutive inputs,
and reset. Confirm that Quartus uses an embedded multiplier.

### 3. Build the parameterized systolic array

**Connect PEs → build an array testbench → simulate → compile and fit in Quartus.**

Let the testbench supply aligned weight streams and correctly staggered
inputs. Compare complete tile results with ordinary integer dot products. Use 8 by 8 for routine regression; test other dimensions when changing the array configuration.

### 4. Build the memory blocks

**Write model ROM and working buffers → build memory testbenches → simulate → check Quartus memory mapping.**

Include model weights, biases, rescaling constants, image storage, hidden-value
storage, and final-score storage. Export initialization files from Python.
Verify addresses, contents, read latency, and writes. Confirm that large memories
map into block RAM.

### 5. Build the weight-stream controller and input feeder

**Write streaming and feeding logic → build its testbench → simulate → synthesize in Quartus.**

Verify weight and input selection, diagonal stream addresses, memory latency,
pixel and partial-sum staggering, and handling of unused rows and columns.

### 6. Build the result collector and running sums

**Write collection and accumulation logic → build its testbench → simulate → synthesize in Quartus.**

Capture each valid column result exactly once. Accumulate into the correct
neuron and preserve running sums across input tiles.

### 7. Build the layer-finishing unit

**Write bias/ReLU/rescaling logic → build its testbench → simulate → check Quartus arithmetic mapping and timing.**

Require exact agreement with the integer software rules, including rounding,
saturation, and intermediate widths. Layer 1 produces eight-bit hidden values.
Layer 2 produces thirty-two-bit scores.

### 8. Integrate one complete tile operation

**Write the stream-controller FSM → connect memory, feeder, array, and collector → build an integration testbench → simulate → fit and check timing.**

Verify startup, overlapping feed/collect/accumulate, drain, and completion.
Check that the independently tested blocks agree about timing.

### 9. Run one complete layer

**Add input-tile and neuron-group loops → build a layer testbench → simulate → synthesize.**

Compare every completed neuron with the integer software reference. Verify
running-sum clearing, bias application exactly once, memory addresses, and
incomplete groups.

### 10. Run both layers

**Add layer switching and hidden-buffer reuse → build a full-inference testbench → simulate → fit and check timing.**

Use real images and expected results exported from Python. Require all ten
scores to match integer software exactly. Test consecutive predictions to catch
stale state.

### 11. Build UART reception and transmission

**Write UART RX and TX → build their testbenches → simulate → synthesize.**

Test individual bytes, consecutive bytes, reset, receive framing errors, and
transmit busy/ready behaviour.

### 12. Build request and response handling

**Write the packet receiver and response sender → build protocol testbenches → simulate → synthesize.**

Verify image framing, pixel counting, buffer writes, checksums, timeouts, and
the byte order of returned scores.

### 13. Integrate the complete system controller

**Write the overarching FSM → connect communication and inference → build an end-to-end testbench → simulate → fit and check timing.**

Exercise `receive image → validate → start inference → wait → send scores → ready`.
Test malformed requests, reset during a request, and multiple complete prediction
cycles.

### 14. Bring it onto the board

**Add the board top level, pin assignments, clock constraints, and reset/input synchronization → compile fully → program the FPGA.**

Verify UART communication with known bytes, then one known image and its ten
expected scores, repeated requests, and finally the live drawing app. Confirm
UART wiring and the electrical interface before connecting it.

### 15. Compare array sizes

**Add cycle counters → test their accuracy in simulation → compile each configuration → measure on hardware.**

For each size, record exact score agreement, logic/multiplier/memory usage,
timing results, operating clock frequency, inference cycles, inference time,
and complete PC-to-FPGA response time.
