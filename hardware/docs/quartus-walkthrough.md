# Setup

You'll need Windows, Python 3.14, and Quartus Prime Lite 25.1 with MAX 10 support.

Run these once in PowerShell from the project folder:

```powershell
py -3.14 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r software/requirements.txt
```

Skip creating `.venv` if it already exists.

1. Connect the cables as shown in the [wiring guide](board-guide.md).
2. Open `hardware/quartus/fpga_tpu.qpf` in Quartus. Choose **full_system** in **Project → Revisions**.
3. Click **Start Compilation**. Wait for it to succeed and check that Timing Analyzer says the timing requirements are met.
4. Open **Tools → Programmer**. In **Hardware Setup**, choose **USB-Blaster**. Set the mode to **JTAG** and click **Auto Detect**.
5. Choose `hardware/build/quartus/full_system/full_system.sof` for the FPGA. Tick **Program/Configure**, click **Start**, and wait for **100% Successful**.
6. Double-click **Start Drawing App.cmd**. Pick the adapter's COM port, draw a digit, and click **Predict**.

If you unplug the board, load the `.sof` again. You only need to compile again after changing the hardware code or settings.
