# Hardware

## Purchased UART adapter

Purchased December 7, 2026 for this project.

- DTECH 3ft USB-to-TTL serial adapter with TX/RX LED indicators.
- Model KJ-6883, Amazon ASIN B0FBM6D3PL.
- [Exact product listing](https://www.amazon.ca/dp/B0FBM6D3PL).
- Listed TX/RX logic level is 3.3 V. The red VCC lead supplies 5 V.
- Listed pinout is white TXD → FPGA RX, green RXD → FPGA TX, and black GND
  → FPGA GND. Insulate the red VCC lead and leave it unused. Power the board
  through its normal connection.
- The listing claims Windows 11 support. The precise PL2303 revision is
  unspecified. Verify COM-port operation and a loopback test when it arrives.
- Select the FPGA GPIO pins when preparing the board constraints and verify
  the supplied cable's labelled pinout before wiring.

### Adapter arrival and first loopback

The received package on December 9, 2026 identifies model **KJ-6883-1M** and
confirms 3.3 V logic, a PL2303 chip, white TXD, green RXD, black GND, and red
VCC 5 V. Windows enumerated the adapter as **COM3** (`ProlificSerial0`); the COM
number can change on another computer or USB connection. Enumeration confirms
driver detection, not yet correct serial data transfer.

For an adapter-only loopback, keep the FPGA disconnected. Join white TX to green
RX with a jumper, leave red and black separate, and close other serial programs.
Run from the repository root, substituting the current adapter port if needed:

```powershell
./hardware/scripts/test_uart_adapter.ps1 -Port COM3
```

The script uses 115200 baud, 8 data bits, no parity, one stop bit and no flow
control. It sends 768 bytes covering every byte value and alternating-bit
patterns, checking returned bytes in small blocks. It closes the port on both
success and failure. A successful loopback validates the cable/driver path;
FPGA UART logic, GPIO wiring and real PC-to-FPGA communication remain separate
milestones. Do not keep the TX-to-RX jumper in place for the later FPGA wiring.

The adapter-only test **passed on COM3 at 115200 baud** on December 9, 2026:
all 768 bytes echoed exactly with the user-confirmed white-to-green jumper.
The FPGA was not involved. Serial-port access from the assistant required
execution outside the filesystem sandbox; the script itself does not require
administrator privileges under normal Windows serial-port permissions.

### UART byte modules and echo check

`rtl/uart_rx.sv` and `rtl/uart_tx.sv` implement 8 data bits, no parity, one stop
bit, LSB first, idle high, no flow control. CLOCK_HZ and BAUD are compile-time
parameters. At the verified 50 MHz / 115200 setting, nearest-integer division
gives 434 clocks per bit: approximately 115207 baud, +0.0064% from nominal.
Other parameter combinations need their own baud/timing checks; no runtime
baud selection, parity, or alternate word format is implemented.

| Module/interface | Operation |
| --- | --- |
| RX `rx` | Asynchronous input passes through two synchronizer registers |
| RX `data`, `data_valid` | Completed byte and one-clock valid pulse; later packet logic must consume it |
| RX `framing_error` | One-clock pulse when the sampled stop bit is low; invalid byte is discarded |
| TX `data`, `data_valid`, `data_ready` | Byte is latched only on a rising edge with both valid and ready high |
| TX `tx`, `busy`, `done` | Serial waveform, frame activity, and one-clock frame-complete pulse |

RX confirms a low start bit near its middle, samples each data bit at one-bit
intervals, and checks the stop bit. Short false starts are rejected. After an
invalid stop it waits for the line to return high, preventing repeated errors
through a held-low break. It has no byte FIFO or ready input. At 115200 baud,
future image reception has thousands of clock cycles per byte to perform a RAM
write. The packet receiver must still check complete images and framing errors.

TX holds each frame bit for exactly 434 clocks at the default setting. Data and
valid should be held until accepted. Ready is high while idle and on the final
clock of the stop bit, allowing an immediately following frame without an added
idle cycle. Consequently ready can be high while busy on that final clock.
Done reports the preceding frame's completion even when the next byte is
accepted on the same edge. Reset aborts work; TX returns high, RX status clears.
Reset is synchronous here; board-button conditioning belongs in the board top.

`synth/uart_echo_check_top.sv` connects RX to TX with one pending-byte register.
It echoes received bytes independently of inference. `overrun` stays high until
reset if another byte arrives when the pending register cannot accept it.
This is a bounded-buffer echo test, not an arbitrarily large serial FIFO;
indefinitely receiving faster than transmitting eventually overruns it. The PC
loopback script uses small 32-byte blocks and waits for the returned block.

Run the simulations from the repository root:

```powershell
./hardware/scripts/test_uart.ps1
```

All three tests passed:

- `tb_uart_rx.sv`: 322 valid bytes, including every byte value, continuous frames,
  asynchronous edge alignment, +/-2% sender bit-period variation, false start,
  invalid stop, held-low break, and reset/recovery.
- `tb_uart_tx.sv`: every output bit checked against an independent elapsed-clock
  reference; all byte values, uninterrupted frames, latched data, invalid busy
  attempt, complete stop-bit duration, done and reset/recovery.
- `tb_uart_echo.sv`: 256 continuous nominal-rate frames checked by an independent
  serial decoder, then deliberate faster-source overload detection and reset recovery.

In the existing Quartus project choose **uart_check** and Start Compilation.
The top is the echo wrapper; signal pins are virtual and are not GPIO assignments.
`constraints/uart_check.sdc` targets 50 MHz and excludes only the asynchronous
RX input-to-first-synchronizer path from synchronous timing. The subsequent
synchronizer stages and UART logic remain timed. Reset/output virtual-interface
budgets retain the 0..2 ns assumptions used in earlier checks.

Full compilation passed with 125 logic elements, 71 registers, zero multipliers,
and zero memory blocks. Worst setup slack was +10.470 ns and worst hold slack
+0.148 ns. Quartus identified one two-register synchronizer chain, with no
unconstrained paths or critical warnings. Only the familiar LogicLock-license
and MAX 10 3.3 V interface notices remain. Reports are under
`build/quartus/uart_check/`.

### Physical DE10-Lite UART echo

`rtl/de10_lite_uart_echo.sv` is the board programming top. It instantiates RX/TX
directly, echoes bytes through one pending register, and provides diagnostic LEDs.
KEY0 asserts reset asynchronously; three registers release reset synchronously.
Their initialized reset state also resets the UART after configuration without
requiring an initial button press. The heartbeat uses the existing 50 MHz clock.

| Board signal | FPGA pin | Physical connection / role |
| --- | --- | --- |
| clk | P11 | Onboard MAX10_CLK1_50 |
| key0_n | B8 | KEY0 reset button, active low |
| uart_rx | V10 | JP1 pin 1, GPIO 0; cable WHITE TX |
| uart_tx | W10 | JP1 pin 2, GPIO 1; cable GREEN RX |
| Ground | Not an FPGA I/O | JP1 pin 12; cable BLACK GND |
| led[0] | A8 | LEDR0 heartbeat |
| led[1] | A9 | LEDR1 stays on after any valid received byte |
| led[2] | A10 | LEDR2 stays on after framing error or pending-byte overrun |

The cable's RED 5 V lead stays disconnected and insulated. Remove the cable-only
white/green jumper. Confirm the marked JP1 pin-1 end before counting pins; do not
infer header orientation from an assumed top/bottom. JP1 pin 11 is 5 V, adjacent
to pin 12 GND. Disconnect both USB cables while changing wiring. Pin assignments
come from tables 3-2, 3-3, 3-5 and figure 3-18/table 3-7 of the
[Terasic DE10-Lite manual](https://digsys.upc.edu/csd/chips/Terasic/DE10-Lite_User_Manual.pdf).

Choose revision **de10_lite_uart_echo** and Start Compilation in the existing
Quartus project. `constraints/de10_lite_pins.qsf` sets real pins, 3.3 V
interfaces, a UART RX pull-up, and explicit output drive strength.
`constraints/de10_lite.sdc` times the 50 MHz logic, excludes only the
asynchronous RX/reset entry paths, and bounds register-to-UART/LED-pin delays
to 0..20 ns. These outputs have asynchronous observers, not an external 50 MHz
capture clock. There are no virtual pins in this revision. Unused device pins
are reserved as tri-stated inputs.

Full compilation passed: 152 logic elements, 100 registers, no RAM, no DSPs,
zero unconstrained paths, two recognized synchronizer chains, no critical
warnings. The only warnings are the familiar LogicLock and 3.3 V interface
notices. A local board-top simulation checked configuration-time reset,
heartbeat, 17 echo bytes, traffic/error LEDs, KEY0 reset and recovery; that
one-off debug test stays under ignored build/ rather than in the main source tree.

To program through the board's onboard USB-Blaster:

1. Tools > Programmer > Hardware Setup: select USB-Blaster [USB-0], mode JTAG.
2. Auto Detect and choose 10M50DA if prompted.
3. Assign `build/quartus/de10_lite_uart_echo/de10_lite_uart_echo.sof` to that device.
4. Check Program/Configure and click Start; wait for 100% Successful.
5. Check LEDR0 blinks and LEDR1/2 are off. KEY0 clears diagnostic status.

Use the **.sof**, not a flash .pof. This is temporary configuration: power loss
restores the image in flash. If powering down to wire the header, reload the echo
.sof after reconnecting power and before running the serial test.

After confirming UART wiring and reloading the echo image, run:

```powershell
./hardware/scripts/test_uart_adapter.ps1 -Port COM3 -FpgaEcho
```

The same 768-byte comparison now tests PC -> cable TX -> FPGA RX -> FPGA TX ->
cable RX -> PC. The `-FpgaEcho` flag changes diagnostics to board-echo mode;
it does not program the device. Keep the cable TX/RX jumper removed so a pass
cannot come from bypassing the board. Expected LEDs after a successful test:
LEDR0 blinking, LEDR1 on, LEDR2 off.

On December 9, 2026 the user successfully detected 10M50DA in Quartus Programmer
and loaded the echo image, reporting LEDR0 blinking and LEDR1/2 off. Board
configuration/clock startup is therefore observed. The physical PC-to-FPGA UART
echo subsequently **passed on COM3 at 115200 baud (8N1): all 768 bytes matched**
using `test_uart_adapter.ps1 -Port COM3 -FpgaEcho`, with the user-confirmed
separate TX/RX/GND wiring and echo image loaded. This verifies serial byte
transfer through the programmed FPGA; it does not yet verify inference on the
physical board. Image request/score response integration is the next milestone.

## Main UART inference design

`rtl/de10_lite_top.sv` is the main physical board top. It connects the UART RX/TX
byte interfaces to `rtl/uart_inference_controller.sv` and the unchanged
`inference_core.sv`. The controller writes image bytes into core RAM, starts only
a complete CRC-checked image, waits for core completion, and serializes scores.
No inference results come from the PC or testbench in this design.

Select Quartus revision **de10_lite**, compile, and program the temporary
`build/quartus/de10_lite/de10_lite.sof`. The main and diagnostic echo revisions
share `constraints/de10_lite_pins.qsf` and `constraints/de10_lite.sdc`;
these replace the earlier echo-specific constraint filenames. GPIO wiring,
50 MHz clock, KEY0 reset, and voltage levels are unchanged. The main design holds
LEDR0..2 off: the temporary heartbeat counter and sticky LED status registers
have been removed. Completion and errors are reported through the UART protocol.
KEY0 resets the design. Power
loss requires loading the .sof again; configuration flash is not modified.

### Version-1 stop-and-wait packets

UART remains 115200 baud, 8N1, no flow control. Send exactly one request, wait for
the complete response, then send the next. No requests are pipelined. Bytes
received during inference/response are ignored; image writes occur only in the
pixel-receive state. There is no acknowledgement between each image byte.

| Request field | Bytes | Encoding |
| --- | ---: | --- |
| Magic | 2 | ASCII `IM` |
| Version | 1 | `01` |
| Request ID | 1 | Caller-selected byte, echoed in response |
| Image | 784 | uint8 pixels, row-major, 28x28 |
| CRC | 2 | CRC-16/CCITT-FALSE, high byte first, over version + ID + image |

| Response field | Bytes | Encoding |
| --- | ---: | --- |
| Magic | 2 | ASCII `RS` |
| Version | 1 | `01` |
| Request ID | 1 | Echoed request ID |
| Status | 1 | 0 success, 1 version, 2 CRC, 3 framing, 4 receive timeout, 5 core/watchdog error |
| Predicted digit | 1 | 0..9 on success, `FF` on error |
| Scores | 40 | Ten signed int32 words, little-endian; zeros on error |
| CRC | 2 | High byte first, over version through scores |

Requests are 790 bytes and responses 48 bytes. CRC uses polynomial 0x1021,
initial 0xFFFF, no final XOR (standard `123456789` check value 0x29B1).
There is no end-marker ambiguity with arbitrary image bytes: the receiver counts
exactly 784 pixels. A bad CRC cannot trigger inference. Receive gaps of 100 ms
abort incomplete frames. Malformed versions/framing errors drain input until a
100 ms quiet interval before returning an error. A 10 ms inference watchdog
resets only the core before returning a core-error response if progress stops.
This watchdog exceeds the ordinary 24.02 us core latency. Partial RAM contents
are safe because every later successful request overwrites all 784 pixels.

### Verification and physical result

`scripts/test_uart_inference.ps1` runs the essential decoded-byte integration
test, `tb/tb_uart_inference.sv`. It uses the real controller, memories and 8x8 core,
with a backpressured TX-byte sink, and passed 19 good predictions / 190 exact
scores. Tests also reject bad CRCs, versions, framing errors and incomplete
images without launching inference; they check reset during image reception
and recovery from an intentionally stalled core. A local serial-bit board-top
test additionally passed one full 790-byte request and 48-byte response using
accelerated UART bits; that exploratory test remains under ignored build/.
The standalone UART bit-level tests remain available separately.

Full Quartus compilation passed at 50 MHz: 9,996/49,760 logic elements (20%),
128/288 embedded 9-bit multipliers (44%), 82/182 M9Ks (45%), no unconstrained
paths, two recognized synchronizer chains, and no critical warnings. Worst
internal setup slack was +5.422 ns; worst hold slack +0.095 ns. The 54 warnings
are existing unused ROM write-port tie-offs, the two tool/interface notices,
and expected constant-output warnings for the three LEDs held low.

On December 9, 2026 the main .sof was loaded through USB-Blaster into JTAG
device 0x031050DD. `python -m software.test_fpga --port COM3` passed all 16 real
MNIST fixture images with **all 160 scores exactly matching the Python reference**
and matching argmax predictions. After removing the main LED diagnostics and
reloading the board, all 160 scores passed again; mean PC/UART round trip on
that run was **74.6 ms**.
The inference core's 1,201-cycle / 24.02 us computation is distinct from that
communication-inclusive round trip; no direct hardware latency counter is
returned by this protocol yet. Live drawing-app integration is the next step.

## Project organization

Use one shared RTL source tree for simulation, synthesis checks, and the board
build. Introduce the files below as their corresponding milestones are built.

```text
hardware/
  README.md
  rtl/                    Synthesizable SystemVerilog modules
    pe.sv
    systolic_array.sv
    ...
    de10_lite_top.sv
  tb/                     Self-checking simulation testbenches
    tb_pe.sv
    tb_systolic_array.sv
    ...
  sim/                    Simulator run and waveform configuration files
  synth/                  Small synthesis-check top-level wrappers
    pe_check_top.sv
    array_check_top.sv
  quartus/                Versioned Quartus project and revision settings
    fpga_tpu.qpf
    common.qsf
    rtl_sources.tcl
    pe_check.qsf
    array_4x4.qsf
    array_8x8.qsf
    de10_lite.qsf
  constraints/            Clock/timing constraints and board pin assignments
    core.sdc
    de10_lite.sdc
    de10_lite_pins.qsf
  mem/                    Model initialization and small golden test vectors
  scripts/                Repeatable simulation and Quartus build commands
  build/                  Generated outputs, separated by tool and target
    sim/pe/
    sim/array_8x8/
    quartus/pe_check/
    quartus/array_8x8/
    quartus/de10_lite/
```

Keep RTL modules flat within `rtl/` initially. Add subdirectories when the module
count makes navigation difficult. Each testbench checks its module or integration
boundary and reports pass/fail automatically. Keep testbenches in simulator file
lists. The synthesis source list contains synthesizable modules only.

Use one Quartus project with named revisions for milestone checks and array
sizes. Shared device settings belong in `common.qsf`; the common source list
belongs in `rtl_sources.tcl`. Revision settings select the top module, top-level
parameters, applicable constraints, and a separate output directory. Scripts
resolve paths relative to their own location so runs work from different folders.
Use the actual DE10-Lite device, 10M50DAF484C7G, for resource and timing checks.

Synthesis wrappers expose useful signals and preserve the arithmetic being
measured. Use virtual pins for internal block checks where appropriate. Apply
physical board pin assignments to the board revision. Establish clock and I/O
timing assumptions explicitly, and review unconstrained paths in timing reports.

For each milestone, edit RTL, run its self-checking testbench, inspect waveforms
when needed, and compile the corresponding Quartus revision. Perform fitter and
timing checks at the checkpoints in the build plan. Reports for each revision
remain alongside that revision's generated outputs for comparison.

Track RTL, testbenches, scripts, project/revision files, constraints, and the model
initialization and golden-vector files used by a build. Record model identity
when exporting those initialization files. Git ignores generated build outputs,
simulator working libraries, waveforms, and Quartus databases.

### Free toolchain recommendation

Quartus Prime Lite 25.1std.0 build 1129 is installed under
`C:\altera_lite\25.1std` with MAX 10 support and has compiled the PE check.
The older Lite 16.1 installation is separate.

- Quartus Lite performs synthesis, fitting, timing analysis, and programming.
  It is free and requires no license file.
- Icarus Verilog is already installed and can run our initial portable,
  self-checking SystemVerilog tests. Validate language support as tests are added.
- Questa FPGA Starter is an optional free simulator with a GUI and vendor-library
  support. It requires a zero-cost license file. Check OS compatibility before
  depending on it; the 25.1 release notes list Windows 10 64-bit for Questa 2025.2.

Create further Quartus revisions and run scripts alongside their RTL milestones
so each target can be tested immediately.

Sources reviewed for the toolchain recommendation:

- [Quartus Lite 25.1 Windows downloads and MAX 10 support](https://www.altera.com/downloads/fpga-development-tools/quartus-prime-lite-edition-design-software-version-25-1-windows)
- [Free and licensed software editions](https://docs.altera.com/r/docs/683472/26.1/altera-fpga-software-installation-and-licensing/licensing-altera-fpga-software?contentId=U_aMQjUv9EhClEP2~JzfoQ)
- [Questa 2025.2 compatibility](https://docs.altera.com/r/docs/683593/25.1std/quartus-prime-standard-and-lite-editions-version-25.1std-software-and-device-support-release-notes/eda-interface-information?contentId=_5w5JjyZ8f9HQoPdMQvHRw)

## PE implementation

### Quartus PE check

Open `quartus/fpga_tpu.qpf` and use revision `pe_check`. This revision uses `pe`
directly as its top module. Its non-clock ports are virtual pins representing
internal connections. It is an internal-block compilation target. Board
programming uses the later board-level revision and physical interface wiring.

The clock is assigned to the board's 50 MHz input on P11. The initial timing
target is 20 ns. Input/output delay assumptions are 0 ns minimum and 2 ns
maximum at the virtual block interface. These assumptions will be revisited
when the PE is integrated with neighbouring registers and the feeder.

In the GUI, use Processing > Start > Start Analysis & Synthesis to
repeat synthesis, or Start Compilation to run the complete flow. Reports are
written to `build/quartus/pe_check/`.

The revised streaming-weight PE passed full Quartus Lite 25.1 compilation on
December 8, 2026: 105 logic elements, 101 logic registers, and one embedded
9-bit multiplier element. At 50 MHz, worst setup slack was +12.128 ns and worst
hold slack was +0.160 ns across the reported corners. Setup and hold paths were
fully constrained. The two compiler warnings concern the unused subscription
LogicLock feature and the standard MAX 10 3.3 V interface notice. These timing
results cover the isolated PE under the interface assumptions above.

To validate the project configuration from the repository root:

```powershell
& 'C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe' -t hardware/scripts/check_pe_project.tcl
```

The first RTL block is `rtl/pe.sv`, with a self-checking testbench in
`tb/tb_pe.sv`. Reset is synchronous and active-high, and clears the pipeline
registers, output registers, and valid flags. There is no stored weight or load
phase: `weight_in` is used directly by the multiplication stage and may change
every clock. `weight_valid_in` replaces the former `weight_we` port.
The parameters must have positive widths, with `SUM_W` large enough for the full
product. The default signed multiplier operands are 9 bits and its product is
18 bits, extended to the 32-bit sum width.

Stage 1 captures a calculation when pixel-valid, weight-valid, and partial-sum-valid
are all high on the same edge. Stage 2 outputs that calculation on the next rising
edge, while stage 1 can accept another triple. The caller must align the operands;
valid signals do not queue inputs or stall the PE. Pixel forwarding
has its own valid pipeline, allowing valid pixels to propagate independently of
weights and partial sums. Read outputs when their corresponding valid is asserted.
Invalid data values are unspecified and must be ignored.

From the repository root in PowerShell:

```powershell
New-Item -ItemType Directory -Path hardware/build/sim/pe -Force | Out-Null
iverilog -g2012 -Wall -s tb_pe -o hardware/build/sim/pe/default.vvp hardware/rtl/pe.sv hardware/tb/tb_pe.sv
vvp hardware/build/sim/pe/default.vvp
```

The streaming-weight testbench passed 606 cycles and checked 138 valid sums for
each width configuration 8/8/32, 4/5/16, and 10/9/32 (pixel/weight/sum).
Checks include a 64-clock burst of changing triples, all eight input-valid
combinations, signed extrema, unsigned pixels above their signed range, zero
products, signed sum boundaries, invalid unknown payloads, reset during work,
immediate computation after reset, and reproducible randomized transactions.
The reference computes complete transactions in 64-bit arithmetic and then
truncates to SUM_W; the network's separate bounds checks prohibit sum overflow.

## Array implementation and simulation

`rtl/systolic_array.sv` creates the grid of identical streaming PEs. Read its
numbered comments in order: horizontal connections, vertical connections, edge
wiring, then the generated PE instances. `[r][c]` uses zero-based row and column
indices; the user's PE 1A is `[0][0]`. Generate loops instantiate parallel
hardware and add no pipeline stages. The array has no memory, controller,
stall mechanism, or running neuron accumulators.

`tb/tb_systolic_array.sv` supplies weight/pixel/seed streams and compares each
valid bottom result with a separate scalar dot product. Read `prepare_data`
for the reference arithmetic, `drive_step` for operand timing, and `check_step`
for the expected output timing. The testbench samples new outputs just after
the rising edge; a hardware collector samples them on the following edge.

From the repository root, compile and run the default 4x4 test:

```powershell
New-Item -ItemType Directory -Path hardware/build/sim/array -Force | Out-Null
iverilog -g2012 -Wall -s tb_systolic_array -o hardware/build/sim/array/array4.vvp hardware/rtl/pe.sv hardware/rtl/systolic_array.sv hardware/tb/tb_systolic_array.sv
vvp hardware/build/sim/array/array4.vvp
```

For 8x8, add `'-Ptb_systolic_array.ROWS=8'` and
`'-Ptb_systolic_array.COLS=8'` to the compiler command and choose a separate
output filename. Add `+TRACE` to the vvp command to print column/chunk results.
For waveforms, run vvp from the ignored build directory with `+WAVES`; the VCD
is written to the simulator's working directory.

Simulation passed 4x4 and 8x8 at widths 8/8/32 and 5x3 at widths 4/5/16.
Cases cover a single chunk, 16 consecutive overlapping chunks, irregular gaps,
nonzero top seeds, zero-padded row/column, a missing weight-valid in one PE,
reset during active waves, and a fresh stream after reset. Every output valid
is checked, including idle clocks, and chunk totals are accumulated separately.
The installed Icarus version fails to elaborate single-element unpacked port
arrays for the attempted 1x1 case; single-row/column simulations are unverified.
After these passes, generate indices were moved outside the loops for Quartus
compatibility. The final source was subsequently recompiled and all three
simulation configurations passed again; the previously blocked rerun is complete.

Open `quartus/fpga_tpu.qpf` for all maintained Quartus checks. In Project >
Revisions, select `pe_check`, `array_4x4`, or `array_8x8` and set it current.
Then use Processing > Start Compilation. Array revisions use `systolic_array`
as top, with ROWS/COLS set in the revision's QSF. The shared `array_common.qsf`
defines virtual data ports and the clock pin. `constraints/array_check.sdc`
sets 50 MHz and 0/2 ns interface delay assumptions.

Generated reports go to `build/quartus/<revision>/`; all settings needed to
recreate them are outside build/. The earlier `build/quartus/array_probe/`
directory is a disposable historical experiment and is no longer the project
to open. The PE-only revision continues to select `pe` as its top.

For command-line compilation, run from `hardware/quartus/`:

```powershell
& 'C:\altera_lite\25.1std\quartus\bin64\quartus_sh.exe' --flow compile fpga_tpu -c array_8x8
```

The earlier isolated 8x8 source passed full Quartus compilation: 6,497 logic elements (13%),
64 embedded 9-bit multiplier elements (22%), +8.649 ns worst setup slack, and
+0.159 ns worst hold slack. Setup and hold paths are fully constrained. Only
the same LogicLock-license and 3.3 V interface notices as the PE check remain.
These figures cover the array alone, without memories, feeder, or collector.
The maintained `array_8x8` revision was subsequently fully compiled in the main
project and reproduced those resource/timing results. The maintained `array_4x4`
revision passed Analysis & Synthesis with 16 DSP elements; its fitter/timing
check has not yet been run. All three revisions' source and constraint paths
were checked to resolve outside build/.

## Trained weight ROMs

`rtl/rom.sv` is one synchronous ROM with configurable word width and
address width. It registers read data and read-valid at a rising edge. The
consumer PE samples that returned data on the next rising edge. Reset clears
only read-valid, preserving the programmed model. Invalid read data is ignored.

`software/export_weights.py` exports both integer model layers for ROWS/COLS.
For 8x8, `mem/weights_8x8/` contains 15 diagonal hex files, generated
`weight_roms.sv` wiring, a row-major reference file, and `manifest.json`.
The generated wrapper instantiates one logical ROM per diagonal and wires its
byte lanes to `[row][column]` PE weight outputs. It has no stream controller:
the later feeder must supply one address and read-valid per diagonal.
Only this wrapper's source is selected for the chosen array size.

Address = layer base + neuron group * chunks per group + pixel chunk.
All indices are zero-based. In 8x8, layer 1 uses addresses 0..783 (98 chunks,
8 groups), layer 2 uses 784..799 (8 chunks, 2 groups). The physical ROM depth
is 1024. Unused rows/neurons and physical tail addresses are zero. Within each
diagonal, rows increase and the first lane occupies the least-significant byte;
signed int8 weights are represented in two's complement.

The exporter reconstructs every trained matrix from the packed diagonal words
and verifies all padded lanes. The manifest records the checkpoint SHA-256,
file hashes, dimensions, layers, address offsets, and lane order. The trained
checkpoint remains in ignored artifacts/; the exported memory contents and
wrapper are build inputs under mem/, so they can be retained with the design.
Only weights are exported at this milestone; bias/rescaling memories and working
input/output buffers will be added at their respective milestones.

Run the repeatable export and ROM simulation checks from the repository root:

```powershell
./hardware/scripts/test_weight_rom.ps1
```

This uses the project .venv and installed Icarus tools. It runs from
hardware/quartus so memory paths match Quartus. `tb/tb_weight_roms.sv` checks
every physical address and lane against independently row-packed reference
words, plus valid gaps, reset during reads, and absence of asynchronous output
changes. 8x8, 4x4, and 5x3 passed, including both layers and padded addresses.
Export one layout with `.venv/Scripts/python.exe software/export_weights.py
--rows 8 --cols 8` from the repository root.

In the same Quartus project, select revision `weight_rom_check` and compile.
It checks the generated 8x8 wrapper and generic ROM, with memory initialization
enabled, virtual data pins, and the same 50 MHz/0..2 ns block-interface assumptions.
Reports go to build/quartus/weight_rom_check/. This revision measures weight
storage only, not ROM-to-array integration or full inference.

Full Quartus compilation of this maintained revision passed: 64/182 M9Ks
(35%), 16 logic elements, and 15 validity registers. At 50 MHz, worst setup
slack was +8.075 ns and worst hold slack +0.587 ns; paths were fully constrained.
The 45 synthesis warnings describe unused inferred-ROM write-interface signals
(data, write address, write enable) tied to zero. No write operation is present.
The two fitter notices are the familiar LogicLock-license and 3.3 V notices.
There were no errors or critical warnings.

## Pixel input buffer

`rtl/input_buffer.sv` stores unsigned pixels with one pixel write per clock and
one parallel chunk read per clock. Default parameters are PIXEL_COUNT=784,
LANES=8, PIXEL_W=8; LANES should match the array's ROWS. The same module can
store hidden activations with PIXEL_COUNT=64. Address widths are derived from
these sizes (minimum one bit).

`write_address` indexes individual pixels. For LANES=8, pixel 0 goes to bank 0,
chunk 0; pixel 7 to bank 7, chunk 0; pixel 8 to bank 0, chunk 1. Each bank
is byte-wide with a power-of-two physical depth. `read_address` indexes chunks:
chunk 0 returns pixels 0..7. The first pixel is in read_data[7:0], the next
in [15:8], and so on. This is logically 98 words of 64 bits for the image;
physical M9K allocation includes bank/depth padding.

Present read_address/read_en before edge N; read_data/read_valid update after
edge N and a downstream clocked feeder consumes them at N+1. When read_en=0,
data may still change but read_valid=0. The final partial chunk pads missing
pixels with zeros. Out-of-range writes are ignored and out-of-range reads are
invalid. Reset suppresses writes and clears read_valid, preserving RAM contents.
It does not clear RAM or establish which pixels have been loaded.

The controller must load all real pixels before inference. The buffer has no
full/empty counter and no UART logic. Concurrent reads/writes of DIFFERENT chunks
are supported; a read of a chunk being written on the same edge is invalid,
even if the write affects a different lane. Its data must be discarded. The
normal receive-then-infer schedule does not require overlapping reads/writes.

Run `./hardware/scripts/test_input_buffer.ps1` from the repository root or any
directory. `tb/tb_input_buffer.sv` uses an independent ordinary byte-array model.
It checks reverse-order loading, all chunks in both read orders, repeated reads,
new images, reset preservation/write suppression, collisions, invalid addresses,
valid gaps, clocked output stability, padding, and randomized transactions.
Configurations 784x8, 784x4, 784x5, 64x8, 13x5, and 1x1 passed (pixels x lanes).

In the same Quartus project, select `input_buffer_check` and Start Compilation.
It measures the 784-pixel / eight-lane buffer alone at 50 MHz, with the existing
0..2 ns virtual-interface delay assumptions. Reports go under
build/quartus/input_buffer_check/. No memory initialization setting is needed:
the incoming pixels will be written at runtime.

The final source passed full Quartus compilation at 50 MHz: 8/182 M9Ks (4%),
21 logic elements, and zero multipliers. Worst setup slack was +10.263 ns;
worst hold slack was +0.556 ns, with setup/hold fully constrained. Only the
familiar LogicLock-license and 3.3 V notices remain (no critical warnings).
The eight banks use more physical block capacity than the 784-byte payload;
this provides simple independent byte writes and parallel reads with ample
device memory remaining. Figures cover this buffer alone.

## Stream feeder

`rtl/stream_feeder.sv` runs one neuron group through the existing memories and
array. It requests a new chunk each clock, delays row r's pixels by 2*r clocks,
starts diagonal d's weight reads 2*d clocks after diagonal zero, and staggers
zero partial-sum valid signals by 2*c clocks for column c. Weights go directly
from the synchronous ROM outputs to the PEs; there is no separate weight-load
stage. These delays match the existing two-stage PE.

The command interface is:

| Signal | Meaning |
| --- | --- |
| `start` | One-clock request while idle; ignored during busy |
| `chunk_count` | Number of input chunks for this group |
| `weight_base` | First weight-ROM address for this group |
| `busy` | Command accepted; feeding or draining is in progress |
| `done` | One-clock pulse when the final column result can be captured |
| `error` | One-clock pulse for zero/excessive chunks or an overflowing ROM address range |

Commands latch count and base, so later changes cannot alter active work.
Reset is synchronous and must be shared by the buffer, ROMs, feeder, and array.
It aborts the operation and clears valid pipelines. Input storage is preserved.
The caller must finish loading pixels first; there is no stall/backpressure
support. Memories must return data and valid after one clock. `error` checks
command bounds only, not whether pixels were loaded or a base belongs to a layer.

For 8x8, layer 1 uses 98 chunks for each of eight neuron groups, with bases
0, 98, ..., 686. Layer 2 uses eight chunks for each of two groups, with bases
784 and 792. Its input buffer must contain the 64 hidden activations first.
Other shapes use the generated manifest's layout. Padded weights are zero;
the eventual layer controller will discard padded output neurons.

Taking the accepted-start edge as S: memory captures the first request at S+1,
PE[0][0] samples its operands at S+2, and a clocked collector captures chunk k
from column c at S+2*ROWS+2*c+2+k. `done` rises after the last capture edge,
S+chunk_count+2*(ROWS+COLS)-1. At 8x8 this is 129 clocks for a layer-1 group.
Launch the next group after busy goes low; groups currently drain separately.

`synth/feeder_check_top.sv` connects the pixel buffer, trained-weight ROMs,
feeder, and array. It blocks pixel writes while busy and exposes the column
results for checking. It is a synthesis/integration wrapper, not a board top.
`tb/tb_stream_feeder.sv` checks every column result and valid clock against
ordinary dot products using independent reference tiles and deterministic
unsigned pixels. It exercises every group in both layers, padding, changed
inputs, busy starts, command bounds, reset during work, and restart after reset.
This does not yet run full inference: accumulation, bias and rescaling come later.

Run from the repository root:

```powershell
./hardware/scripts/test_feeder.ps1
```

The 8x8, 4x4, and 5x3 configurations passed, checking 6,472, 12,804, and 10,560
column results respectively. In Quartus, open `quartus/fpga_tpu.qpf`, select
revision `feeder_check` under Project > Revisions, then Start Compilation.
This checks the integrated 8x8 path at 50 MHz with the existing 0..2 ns virtual
interface assumptions. Reports are in `build/quartus/feeder_check/`.

Full Quartus Lite compilation passed: 6,275/49,760 logic elements (13%),
64/288 embedded 9-bit multiplier elements (22%), and 72/182 M9Ks (40%).
Worst setup slack was +7.623 ns and worst hold slack +0.148 ns, with no
unconstrained paths. There were no errors or critical warnings. The 47 warnings
are the 45 existing ROM unused-write-port tie-offs, plus the familiar LogicLock
license and 3.3 V interface notices. These figures cover the integrated feeder
check; the collector, layer finishing, and UART are still to be added.

## Result collector

`rtl/result_collector.sv` adds the array's chunk results into complete neuron
totals. It has one signed SUM_W-bit accumulator and one chunk counter per
column. Each valid result is added once; columns operate independently and may
have different valid timing. At 8x8, a layer-1 group adds 98 results into each
of eight totals; a layer-2 group adds eight results into each total.

Pulse `start` while idle with `chunk_count` set. The collector clears its totals
and counters and latches the count. Results begin on later clock edges; results
on the start edge are ignored. Starts while busy are ignored. Zero or excessive
counts produce a one-clock `error` pulse without starting a new group.
`busy` stays high until every column has received the requested number of
results. Extra results for a completed column are ignored. Missing results
leave it waiting; the upstream controller must reset to abort a failed operation.

On the edge capturing the final required result, the final totals update,
`busy` drops, `done` pulses, and `totals_valid` becomes high. Totals and
`totals_valid` remain available until the next accepted start or shared reset.
A downstream clocked block consumes them on the following edge. The caller must
save/process them before starting another group. Reset clears totals and state.

Arithmetic is signed fixed-width addition. It wraps on overflow, as the PE does;
the current network's dot products fit safely in 32 bits (even the worst possible
784-term uint8/int8 dot product has magnitude at most 25,589,760). Bias is added
later, once per neuron. This module does not perform ReLU or rescaling.
All eight columns are collected, including zero-padded neurons in the last
layer-2 group; a later layer controller will discard those padded outputs.

`synth/collector_check_top.sv` connects the existing feeder-check path to this
collector. It accepts commands only while both blocks are idle, starts them
together for valid commands, and exposes totals, completion, and errors.
This wrapper is for integration/synthesis checks, not board programming.

Run the 8x8 checks from the repository root:

```powershell
./hardware/scripts/test_collector.ps1
```

`tb/tb_result_collector.sv` checks signed accumulation, fixed-width wraparound,
zero results, skewed columns, valid gaps, extra results, busy starts, invalid
counts, repeated groups, retained totals, and reset during work.
`tb/tb_collector_path.sv` checks 6,472 chunk-column results and the completed
group totals using trained weights and deterministic unsigned input data.
It exercises every group in both layers, padded outputs, reset, and command
handling. Both testbenches passed. Bias, hidden-value conversion, and automatic
layer switching are still future milestones.

In the existing Quartus project select `collector_check`, then Start Compilation.
This checks the complete 8x8 buffer → weight ROMs/feeder → array → collector
path at 50 MHz using the existing 0..2 ns virtual interface assumptions.
Reports are under `build/quartus/collector_check/`.

Full Quartus Lite compilation passed at 50 MHz: 6,757/49,760 logic elements
(14%), 64/288 embedded 9-bit multiplier elements (22%), and 72/182 M9Ks (40%).
Worst setup slack was +8.647 ns and worst hold slack +0.147 ns, with no
unconstrained paths. There were no errors or critical warnings. The 47 warnings
are the same 45 unused ROM write-port tie-offs and two tool/interface notices
seen in the feeder check. These figures cover the integrated path through the
collector, before bias/rescaling, layer control, or UART.

## Bias, ReLU, and integer rescaling

`rtl/layer_finish.sv` finishes eight collected totals together. On `start` while
idle it latches `totals`, `output_layer`, and `neuron_group`. The trained bias
ROM is read first, then separate stages perform bias addition, multiplication,
and rounding/shift/saturation. Completion is four clocks after the accepted
start. Starts while busy are ignored. Hidden group indices are 0..7; output
group indices are 0..1. Invalid output groups generate a one-clock error pulse.

For layer 1, each lane computes exactly:

```text
biased = total + hidden_bias
positive = max(biased, 0)
hidden = min(255, (positive * 414080 + 2^29) >> 30)
```

The addition uses 33 signed bits to preserve carry; product and rounding use
64 unsigned bits. This agrees with the Python int64 reference. For layer 2,
each score is simply `total + output_bias`, returned as signed 32 bits under
the checkpoint's proven range bounds. No ReLU, rescaling or softmax is applied
to scores. Inactive outputs are zero; `lane_valid` masks the six padded lanes
in the final output group. `done` pulses, while `outputs_valid`, the mask and
outputs remain available until the next accepted start or reset.

`software/export_finish.py` reads the integer checkpoint, verifies that its hash
matches the existing 8x8 weight ROM export, and writes `mem/finish_8/`:

- `biases.hex`: eight packed hidden-bias groups, two output-bias groups, then padding.
- `constants.svh`: multiplier and shift included by the RTL.
- `vectors.hex`: Python-reference totals and finished outputs, including boundaries.
- `pixels.hex`, `hidden.hex`, `scores.hex`: 16 real MNIST test images and exact expected results.
- `manifest.json`: checkpoint identity, constants, vector count and file hashes.

`synth/finish_check_top.sv` connects the complete 8x8 arithmetic path. Its
command is a layer and neuron-group selection; it derives the existing weight
base/chunk count, runs the collector, then starts finishing. There is no gap
in busy between collecting and finishing, and pixel writes are blocked while
busy. Outputs remain available until the next group. This is a group-level
integration wrapper, not a board top or automatic full-inference controller.
These finishing files and bias layout currently target eight lanes.

Run from the repository root:

```powershell
./hardware/scripts/test_layer_finish.ps1
```

The script exports fixtures from the existing local MNIST dataset (no download),
then runs two self-checking simulations. `tb_layer_finish.sv` passed 336 groups
covering real-image totals, negative sums, half-step rounding transitions,
saturation boundaries, signed extrema, lane masks, retained results, busy
requests, invalid commands, and reset at each pipeline phase.
`tb_finish_path.sv` passed 16 real MNIST images through the connected buffer,
trained weight ROMs, feeder, array, collector, and finishing logic. All 1,024
hidden uint8 values and 160 signed final scores matched Python exactly.
The testbench saves actual RTL hidden outputs and loads those into the buffer
for layer 2. Automatic group sequencing and hidden-buffer writeback still need
an FPGA controller; this testbench performs that sequencing for now.

Select revision `finish_check` in the existing Quartus project and Start
Compilation. Reports are in `build/quartus/finish_check/`; timing uses the
existing 50 MHz clock and 0..2 ns virtual interface assumptions.
Full Quartus compilation passed: 8,794/49,760 logic elements (18%),
128/288 embedded 9-bit multiplier elements (44%), and 80/182 M9Ks (44%).
The multiplier count includes 64 elements for the array and 64 for the eight
parallel wide rescalers; the eight new M9Ks store the wide bias groups.
Worst setup slack was +7.281 ns and worst hold slack +0.148 ns, with no
unconstrained paths, errors, or critical warnings. The 50 warnings are 48
unused ROM write-port tie-offs and the two familiar tool/interface notices.
Sharing a rescaler between neurons is a possible later resource optimization
if larger arrays require more multipliers.
UART is unnecessary for simulation. A future stored-image board-test top can
also exercise inference without UART once the board controller is ready.

## Automatic inference core

`rtl/inference_core.sv` is the reusable accelerator module for the current
784 -> 64 -> 10 model and 8x8 configuration. It instantiates the existing RTL
blocks directly, with no dependency on the older synthesis-check wrappers.
The earlier revisions remain available as independent milestones. A later
UART/board top will write image bytes and pulse start at this module's interface.

### External interface

Load all 784 uint8 pixels through `write_en`, `write_address` (0..783), and
`write_data`, while `write_ready` is high. Finish loading before pulsing `start`.
The core does not track whether all pixels have been loaded. Invalid addresses
are ignored by the image buffer. Writes and starts while busy are ignored.
The image RAM is preserved, so a later start may repeat the same image.

`busy` covers the entire prediction, including hidden writes, group transitions,
and layer switching. On completion `done` pulses, `outputs_valid` becomes high,
and all ten signed `scores` plus `predicted_digit` are ready. Equal maximum
scores select the lowest digit. Outputs remain available until the next accepted
start or reset; scores must be consumed only when outputs_valid is high.
Scores may change internally while a new inference is busy. They are ten small
32-bit registers, rather than a separate RAM. `error` combines the existing
submodule command-error pulses; all controller-generated commands are fixed
valid model commands. There is no watchdog for hardware faults/missing results.

Reset is synchronous active-high and shared by every block. It aborts inference,
clears valid/control/output state, and suppresses RAM writes. Image and hidden
RAM contents are not cleared. Every hidden word is overwritten before layer 2,
so restarting after reset cannot consume stale hidden values. Load a complete
image before the first start after configuration.

### Controller flow and storage

| State | Operation |
| --- | --- |
| IDLE | Accept start; select layer 1, group 0 |
| LAUNCH | Start feeder and collector together |
| WAIT_SUM | Wait for all eight complete neuron totals; trigger layer finish |
| WAIT_FINISH | Wait for bias/ReLU/rescaling or score bias addition |
| STORE | Write a hidden group into RAM, or save valid final scores; advance group |
| LAYER2 | After the eighth hidden write, switch input RAM, weight base, count and finishing mode |
| PICK | Initialize the best score after both output groups are stored |
| SCAN | Compare one remaining score per clock, then report the predicted digit |

`rtl/hidden_buffer.sv` is synchronous RAM with packed 64-bit writes and reads:
eight words hold the 64 hidden bytes. Finished group g writes word g in one
clock. For layer 2, chunk k reads word k, returning its eight bytes to the same
feeder pixel ports. The image RAM remains separate and unchanged. Both memories
have the same one-clock read latency, so a small mux selects data/valid for the
active layer. There is no copying pass or byte-by-byte hidden-value transfer.
The model/finishing export and this core currently select the 8x8 configuration;
changing the array size later also requires extending their group/layout settings.

The hidden buffer has generic lane/width/depth parameters and an M9K inference
attribute. Reset clears read_valid, not RAM. Same-word read/write collisions
are marked invalid. The normal controller schedule never overlaps those
operations: layer 1 writes, layer 2 reads.

### Verification

```powershell
./hardware/scripts/test_inference.ps1
```

`tb/tb_inference_core.sv` only supplies image bytes, start, reset, and deliberate
busy-time invalid requests. It never writes hidden RAM, selects groups/layers,
or feeds hidden values. It observes the real RAM write interface, compares all
64 hidden bytes against Python, checks write order and completion before layer 2,
then compares ten final scores and argmax. It checks retained outputs, repeated
images without reloading, different consecutive images, blocked busy writes,
and reset during array calculation, finishing, hidden storage, and layer 2.
All 23 runs passed, including 16 real MNIST images and reset/restart repetitions, including
reset during digit selection. Argmax compares one score per clock to avoid a
long combinational chain. Every complete run takes 1,201 clocks from accepted
start to done: 24.02 us at
50 MHz, excluding image writes/communication. This is simulated computation
latency, not a measurement on the physical board.

Open the existing Quartus project, select `inference_check`, and Start Compilation.
Reports go in `build/quartus/inference_check/`, using the existing 50 MHz clock
and 0..2 ns virtual-port interface assumptions. This is the complete inference
core check, not a programming target: physical pins, synchronized board reset,
and an image-loading/result interface still belong in a later board top.

The final core passed full Quartus compilation at 50 MHz: 9,363/49,760 logic
elements (19%), 128/288 embedded 9-bit multiplier elements (44%), and 82/182
M9Ks (45%). The hidden RAM uses two physical M9Ks for its 64-bit-wide words.
Worst setup slack was +7.208 ns and worst hold slack +0.097 ns, with no
unconstrained paths or critical warnings. The 50 warnings are the existing 48
ROM unused-write-port tie-offs and two tool/interface notices.
An initial combinational argmax failed timing; the final one-comparison-per-clock
scan removes that chain, and the final regression and timing reports above
apply to the clocked version.

## Systolic dataflow

### Cycle-by-cycle architecture review

The interactive reference is preserved at
`C:/Users/amilp/.codex/visualizations/2026/12/07/01a2517c-bd95-7eb1-80aa-0003cb3bb9b2/inference-core-explorer.html`.
Keep this explorer for reference and future improvements. It contains its checked
trace data and runs without loading a separate dataset. When RTL changes, rerun
the trace verification below and update the embedded data and explanations;
do not present the old recorded schedule as the new design's behavior.

`scripts/trace_inference.ps1` captures a real RTL prediction and runs
`software/check_inference_trace.py` against it. Its observation-only testbench,
`tb/tb_inference_trace.sv`, loads one real MNIST image and pulses start. It does
not drive internal data or affect synthesis. Generated JSON and simulator output
stay under `build/sim/inference/`. The compact checked dataset supports the
interactive architecture walkthrough in this project chat.

The independent checker compares all 51,200 sampled PE operand triples and
their registered outputs against the trained model. It also checks each
diagonal ROM address window, all collector valid timing/counts/totals, all eight
hidden RAM writes, the layer switch, ten final scores, and predicted digit over
edges 0..1201. The check passed, together with the existing 23-run inference
regression. The complete trace includes padded layer-2 column calculations;
50,816 weight multiplications contribute to actual model neurons.

Review conclusions: the design streams new eight-input sets every clock within
a neuron group and has no memory-read bubbles in that stream. Synchronous
memory latency and two-cycle PE hops are correctly aligned. It deliberately
drains/finishes/stores between neuron groups; this is a clear working baseline,
not a claim of maximum possible throughput. Finishing uses 64 additional
9-bit multiplier elements for parallel rescaling; sharing that arithmetic is a
useful optional resource optimization before exploring larger arrays. Whole-core
network/array configuration remains fixed as documented above. The future
packet/board controller must enforce complete-image loading before start, which
is the core's existing interface contract. No functional RTL changes were needed
for this review. Physical board validation is still outstanding.

Target an 8 by 8 array with streamed weights. Keep rows, columns, pixel width, weight
width, and sum width parameterized. Also verify 4 by 4 and rectangular arrays.
Pixels are unsigned 8-bit values, weights are signed 8-bit values, and partial
sums are signed 32-bit values for the current model.

Pixels propagate east between adjacent PEs. Partial sums propagate south.
The feeder supplies each PE's current weight alongside its matching operands.
A PE has two registered stages.

1. Multiply the incoming pixel by the incoming weight. Capture the matching
   incoming partial sum and pixel alongside the product.
2. Add the registered product to the delayed partial sum, producing the south
   output. Forward the delayed pixel east on the same edge.

Zero-extend the unsigned pixel before signed multiplication. Extend the signed
weight and product appropriately. Keep the complete product before adding.
Delay pixel-valid through both stages. Sum-valid is the two-stage delay of
pixel-valid AND weight-valid AND incoming-sum-valid. Reset clears all valid registers. Invalid
cycles propagate bubbles. Values are consumed only when their valid is asserted.
The initial design has no per-PE stalls or backpressure.

## Compute-wave timing

Assume memory reads are complete and the first aligned triple is stable before
rising edge 1. This edge convention excludes the feeder's startup latency.

- Inject row r's pixel at edge 1 + 2*r.
- Inject column c's zero partial sum at edge 1 + 2*c.
- PE(r,c) samples matching inputs at edge 1 + 2*(r+c).
- Its registered outputs become valid immediately after edge 2 + 2*(r+c).
- The bottom output for column c is valid after edge 2*ROWS + 2*c.
- The final column is valid after edge 2*(ROWS + COLS - 1).

An 8 by 8 wave produces column outputs after edges 16, 18, ..., 30. The collector
must sample those newly registered outputs on the following rising edges,
17, 19, ..., 31, unless another interface convention is explicitly adopted.
ROM startup, collection, and group finishing add separate cycles. A following
tile can start on edge 2; every timing expression then shifts by one clock.

Each tile enters with zero top partial sums. Its column results are added to
running-sum registers outside the array, one accumulator per column. Stream all
input chunks for the current neuron group, then drain the array before finishing
that group or changing layers. Bias is applied once per neuron after all chunks. Layer 1
then applies ReLU and the integer reference's exact rescaling and saturation.
Layer 2 stores signed 32-bit scores. Pad unused rows/columns with zeros and mask
invalid outputs. The software checkpoint defines the arithmetic contract.

For size comparisons, measure accelerator cycles and end-to-end request time
separately. This timing is a proposed architecture, verified with a registered
software model and the array testbench above. The memory/feeder/array integration
and collector integration are now tested as described above.

### Diagonal weight streams

Keep memory addressing outside the PE. One logical ROM per diagonal returns
that diagonal's weights together. For row r and column c, diagonal r+c starts
its stream 2*(r+c) clocks after diagonal zero, accounting separately for the
synchronous ROM read latency. Each stream advances once per launched tile.
The exporter derives neuron/pixel indices and zero padding from ROWS and COLS.
Wide/banked input storage supplies ROWS pixels per clock with row alignment.
There are no long weight-delay chains or FIFO refills in this initial schedule.

The isolated feasibility probe in `build/diagonal_feasibility/` used the actual
weights for both layers. Its 15 ROMs for 8x8 fitted into 64 of 182 M9Ks at 50 MHz
with 7.572 ns worst setup slack and 0.598 ns worst hold slack. These figures
describe the ROM probe, not the integrated accelerator. Its software scheduling
model matched both integer layers at 8x8, 4x4, 4x8, and 5x3.
Initialized MAX 10 ROMs require the Quartus setting
`INTERNAL_FLASH_UPDATE_MODE "SINGLE IMAGE WITH ERAM"` in memory/board revisions;
the PE-only revision has no ROM and does not need it.

## RTL build reference plan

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

Initially, let the testbench supply aligned weight streams and correctly staggered
inputs. Compare complete tile results with ordinary integer dot products. Test
4 by 4, 8 by 8, and a rectangular configuration.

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
