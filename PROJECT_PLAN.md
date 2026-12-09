# Project plan

The goal is a parameterized FPGA handwritten-digit recognition accelerator,
with a working drawing app and integer software reference that matches hardware.

## Completed

- [x] Train and evaluate the 784 → 64 → 10 floating-point model.
- [x] Convert it to integer arithmetic and verify accuracy.
- [x] Build the drawing app with manual prediction and a processed-image preview.
- [x] Build and verify the PE and systolic array.
- [x] Add model ROMs, input RAM, feeder, result collector, and layer finishing.
- [x] Sequence both layers and store hidden values and final scores automatically.
- [x] Add UART communication and a complete DE10-Lite top.
- [x] Compile at 50 MHz and verify physical FPGA scores against the reference.
- [x] Connect live drawings to the FPGA and verify the app end to end.
- [x] Establish CPU compute benchmarks and simulated FPGA cycle counts.

## Next work

- [ ] Improve the drawing app's appearance and fullscreen layout.
- [ ] Refine the README and project presentation together.
- [ ] Add a verified physical compute-latency measurement.
- [ ] Explore faster clocks after recording the current working baseline.
- [ ] Extend full-system configuration and compare other array sizes.

The [RTL build reference plan](hardware/docs/rtl-build-plan.md) remains available
for extending or rebuilding hardware blocks. The usual order is RTL → testbench
→ simulation → Quartus resource and timing checks. Keep future work consistent
with the project goal and exact integer arithmetic.
