# Compile and program the FPGA yourself

This walkthrough uses the existing project files. You do not need to create a
new Quartus project or manually add each SystemVerilog file.

The two jobs are separate:

**Quartus builds and programs the FPGA. The drawing app sends images to the
already-programmed FPGA.**

## 1. Open the project

1. Open **Quartus Prime Lite 25.1** with MAX 10 support. This PC also has an
   older Quartus installation; check **Help → About** if you are unsure which
   one opened.
2. Choose **File → Open Project**.
3. Open `hardware/quartus/fpga_tpu.qpf` inside the repository. On the current PC:

   ```text
   C:\Users\amilp\Downloads\fpga-tpu\fpga-tpu\hardware\quartus\fpga_tpu.qpf
   ```

The `.qpf` identifies the project. Its revision-specific `.qsf` files supply the
source files, target chip, pin assignments, timing files, and output locations.
Keep the project folders together so their relative paths work.

## 2. Select the complete board design

Open **Project → Revisions** and make **full_system** the current revision.

| Setting | Expected value | Where it comes from |
| --- | --- | --- |
| Revision | `full_system` | `fpga_tpu.qpf` |
| Top-level entity | `de10_lite_top` | `full_system.qsf` |
| Device | `10M50DAF484C7G`, MAX 10 | `common.qsf` |
| Physical pins | Clock, KEY0, UART RX/TX, LEDR0–2 | `constraints/de10_lite_pins.qsf` |
| Timing | 50 MHz clock, 20 ns period | `constraints/de10_lite.sdc` |

You can inspect the top-level entity under **Assignments → Settings → General**
and the chip under **Assignments → Device**. These are already configured.

`de10_lite_top.sv` connects UART reception/transmission, packet handling, and the
complete inference core. The settings already include its supporting modules and
the generated 8×8 weight ROM wiring. Weights and biases are included in the repo;
compilation does not need Python, MNIST downloads, or local training checkpoints.

The other revision, **standalone_core**, checks the calculation core using
virtual I/O pins. Use **full_system** when you intend to program the board.

## 3. Compile

Choose **Processing → Start Compilation** and wait for the full compilation to
finish successfully. Analysis & Synthesis alone is not the full build.

| Compilation stage | What it does |
| --- | --- |
| Analysis & Synthesis | Turns the RTL into logic, registers, multipliers, and memories |
| Fitter | Places and connects those resources on the selected FPGA |
| Assembler | Creates the programming image |
| Timing Analyzer | Checks whether the fitted circuit meets its timing constraints |

The project writes generated files under:

```text
hardware/build/quartus/full_system/
```

The programming file you want is **full_system.sof**. Quartus creates it during
the build; it is intentionally excluded from GitHub.

## 4. Check the reports

In the Compilation Report:

1. Confirm **Full Compilation was successful** and there are no errors or
   critical warnings.
2. Look at **Fitter → Resource Section → Resource Usage Summary**. The verified
   baseline uses approximately these resources:

   | Resource | Current board design |
   | --- | ---: |
   | Logic elements | 9,996 / 49,760 |
   | Embedded 9-bit multiplier elements | 128 / 288 |
   | M9K memory blocks | 82 / 182 |

3. In **Timing Analyzer**, confirm setup and hold requirements are met. Positive
   slack means the path meets its constraint; negative slack means it fails.
   The verified build's worst internal setup slack is +5.422 ns and worst hold
   slack is +0.095 ns. Check for unconstrained paths as well; the baseline has none.
4. Read unexpected warnings. The current build has 54 known warnings, largely
   unused ROM write-port connections, tool/interface notices, and LEDs held low.
   A new warning needs inspection even if compilation finishes.

Resource figures can change when the RTL or tool settings change. These numbers
are a reference, not values you should force Quartus to reproduce after a change.

## 5. Connect the board for programming

1. Connect the DE10-Lite's onboard **USB-Blaster USB port** to the PC and confirm
   board power is on.
2. Open **Tools → Programmer**.
3. Click **Hardware Setup**, select **USB-Blaster** (for example `USB-0`), and
   close the Hardware Setup dialog.
4. Set the programming mode to **JTAG**.
5. Click **Auto Detect**. The FPGA should appear as **10M50DA**; select it if
   Quartus offers a device choice.

USB-Blaster carries programming data. The separate USB-to-UART adapter carries
images and predictions; it cannot replace USB-Blaster for this programming step.

## 6. Assign and program the .sof

1. Select the detected FPGA row. Use **Change File** or double-click its File
   entry to assign:

   ```text
   hardware/build/quartus/full_system/full_system.sof
   ```

2. Check **Program/Configure** for that row.
3. Click **Start** and wait for **100% (Successful)**.

There should be one FPGA in this board's chain. If a file is already assigned,
replace it on that row rather than adding a second copy of the device. Choose
the `.sof` for `full_system`, not a file from an older diagnostic build.

If an older Programmer chain file is open, assign the new `full_system.sof`
to its FPGA row. The previous revision's saved chain points to the old filename.

The main design keeps LEDR0–2 off, so blinking LEDs are not the success indicator.
Use the Programmer result and a successful prediction to verify it.

## 7. Open the drawing app

With the [UART wiring](board-guide.md) connected, double-click **FPGA TPU Drawing**
on the desktop, or **Start Drawing App.cmd** in the repository folder.

The launcher opens the app in FPGA mode on COM3. If your adapter uses a different
port, select it in the app and connect. Close another copy of the app or another
serial program first so the port is available.

Draw a digit and click **Predict**. A successful response confirms the image
reached the programmed FPGA and its scores came back to the app.

## When do you repeat these steps?

| Situation | What to do |
| --- | --- |
| Close and reopen the drawing app | Open the app and reconnect; no FPGA recompilation/programming needed |
| Press KEY0 | The FPGA resets its current work; no reprogramming needed |
| Unplug board power | Program the `.sof` again after reconnecting power |
| Change Python UI code | Restart the app; no FPGA build needed |
| Change RTL, ROM model data, FPGA pins, or timing settings | Recompile, check reports, then program the new `.sof` |

Loading a `.sof` is temporary configuration. It does not update the board's
nonvolatile configuration flash. You can reuse an existing `.sof` after power
loss if the hardware design has not changed; recompiling every power-up is unnecessary.

## If something does not work

- **USB-Blaster missing:** check board power, its programming USB cable, Hardware
  Setup, and USB-Blaster driver installation.
- **No .sof:** confirm the selected revision is `full_system` and full compilation
  succeeded. Look in that revision's output folder.
- **COM3 cannot open:** close other serial programs, check the UART adapter is
  plugged in, refresh the port list, and select its actual COM port.
- **Port opens but prediction times out:** confirm the main inference `.sof` is
  programmed, KEY0 is released, and UART TX/RX/GND wiring matches the board guide.

The [Quartus Programmer guide](https://docs.altera.com/r/docs/683039/25.3.1/quartus-prime-pro-edition-user-guide/basic-device-configuration-steps)
provides the vendor's programming reference. The settings and paths above are
specific to this project's verified board configuration.
