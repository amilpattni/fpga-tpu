# Software

The drawing app, model training, and UART client.

## Setup

Install Python 3.14. From the project folder, run these in PowerShell once:

```powershell
py -3.14 -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r software/requirements.txt
```

Skip creating `.venv` if it already exists.

## Run

[Program the board](../hardware/docs/quartus-walkthrough.md), then double-click
**Start Drawing App.cmd**. Pick the UART adapter's COM port, draw a digit, and
click **Predict**.

FPGA mode needs no local model files. CPU modes need the models created below.

## Train and export

Only needed if you want to train or change the model:

```powershell
.\.venv\Scripts\python.exe -m software.train
.\.venv\Scripts\python.exe -m software.quantize
.\.venv\Scripts\python.exe software/export_weights.py --rows 8 --cols 8
.\.venv\Scripts\python.exe software/export_finish.py
```

[Testing](../hardware/tb/README.md) · [Benchmarks](docs/benchmark.md)
