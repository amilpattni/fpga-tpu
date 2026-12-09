# FPGA TPU Project Plan

This is the general build order. Detailed architecture decisions will be worked out as each part is built and tested.

The flexible [RTL build reference plan](hardware/README.md#rtl-build-reference-plan)
lists hardware blocks, testbenches, and Quartus verification checkpoints.

## 1. Set up Git

- Create the repository and basic project setup.
- Keep software and hardware separate; refine the folders as we build.

## 2. Build the floating-point model

- Train a **784 → 64 → 10** network in PyTorch.
- Measure its accuracy and save the trained weights.
- Confirm the network is suitable before converting it.

## 3. Build the drawing application

- Draw a digit and convert it into the model's 784 input values.
- Show the processed image and prediction.
- Keep the interface separate from whatever performs inference.

## 4. Build the integer software version

- Convert weights, inputs, biases, and intermediate values into hardware-friendly formats.
- Perform normal software calculations using the exact integer rules intended for the FPGA.
- Compare accuracy with the floating-point model; use quantization-aware training if needed.

## 5. Establish the working software baseline

- Connect the drawing app to integer inference.
- Check that preprocessing, both layers, and predictions work together.
- Keep this version as the reference for checking FPGA calculations.

## 6. Build and test one processing element

- Consume aligned pixel, weight, and partial-sum inputs in a two-stage pipeline.
- Use independent input valid signals; accept a new calculation every clock.
- Check its results and clock-by-clock behavior in simulation.

## 7. Build the parameterized systolic array

- Connect the PEs into an initial **4×4 array**.
- Make rows, columns, and number widths configurable.
- Test data movement, partial sums, and another array size early.

## 8. Add memory and data access

- Store inputs, weights, biases, and running sums.
- Export ordered weight streams grouped by array diagonal and define synchronous
  ROM reads, pixel delivery, and result storage.
- Test those reads and writes before running an entire layer.

## 9. Build the tile-controller FSM

- Coordinate **start streams → overlapping compute/collect → drain → finish group**.
- Move through input groups and neuron groups while preserving their sums.
- Check a complete layer against the integer software version.

## 10. Run both layers on the same hardware

- Add the control needed to switch layers and select their weights.
- Apply bias, ReLU, and integer rescaling where required.
- Store the 64 hidden values, use them as layer 2's inputs, and produce ten scores.
- Handle unused rows or columns in incomplete tiles.

## 11. Build and test UART communication

- Implement the UART receiver and transmitter.
- Test sending known data between the PC and FPGA.
- Define how an image request and its returned results are packaged.

## 12. Integrate the complete FPGA system

- Coordinate **receive image → run inference → return scores**.
- Connect UART, memory, controllers, and the array.
- Verify that the FPGA's ten scores exactly match integer software results.

## 13. Connect the live drawing application

- Send the processed drawing to the FPGA.
- Receive its scores and display the predicted digit without freezing the interface.
- Allow CPU and FPGA inference to be selected for comparison.

## 14. Measure and scale up

- Measure correctness, resource usage, clock speed, and overall response time.
- Try larger array configurations using the same parameterized design.
- Improve whichever part actually limits performance.
