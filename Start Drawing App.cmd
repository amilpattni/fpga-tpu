@echo off
setlocal
cd /d "%~dp0" || exit /b 1

if not exist ".venv\Scripts\pythonw.exe" (
    echo The project's Python environment is missing.
    echo Follow Setup in software\README.md, then try again.
    pause
    exit /b 1
)

start "" ".venv\Scripts\pythonw.exe" -m software.draw --fpga --port COM3 %*
