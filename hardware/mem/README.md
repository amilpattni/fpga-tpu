# Model memory inputs

These files are required inputs to simulation and synthesis, rather than tool
outputs under build/. Retain the selected model export with the design.

Generate a configuration from the repository root:

```powershell
.venv/Scripts/python.exe software/export_weights.py --rows 8 --cols 8
```

Each `weights_ROWSxCOLS/` contains:

- `diagonal_N.hex`: synchronous ROM words, including zero-filled physical tail.
- `weight_roms.sv`: generated wiring from diagonal words to PE weight ports.
- `reference_tiles.hex`: row-major words used by the simulation checker only.
- `manifest.json`: checkpoint identity, file hashes, address rules and lane order.

The Quartus weight_rom_check revision selects the 8x8 generated wrapper only.
Never compile multiple generated wrappers together: each defines weight_roms
for its own array dimensions. Simulations and Quartus run from hardware/quartus
so the wrapper's relative initialization paths resolve consistently. Use
hardware/scripts/test_weight_rom.ps1 to export and test all supported examples.

These exports contain both layers' weights. `finish_8/` contains packed biases,
rescaling constants, and small reference fixtures exported by
`software/export_finish.py`. Its checkpoint hash must match the weight export.
