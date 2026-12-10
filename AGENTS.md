# Working preferences

- Read PROJECT_PLAN.md and inspect the existing setup before making changes.
- Keep all implementation, setup, and design decisions consistent with the project goal: a parameterized FPGA handwritten-digit recognition accelerator, supported by working software and integer inference that matches the FPGA arithmetic. Use PROJECT_PLAN.md to guide each milestone.
- Reuse the existing .venv environment.
- Handle software implementation and routine setup with simple, readable code and minimal abstractions.
- Work one small milestone at a time. Explain it briefly, implement and verify it, then explain the result and how to try it.
- After completing and checking repo-worthy changes, commit and push them to GitHub as part of the task without asking again. Keep datasets, local checkpoints, temporary files, and generated build outputs excluded. Report any push failure explicitly.
- Curate GitHub updates around the main RTL, software, required project settings, and useful documentation. Keep one-off exploratory/debug checks and generated traces local rather than publishing every extra check. Retain essential project tests, and do not delete previously published files without a reason within the requested task.
- Keep the hardware at 50 MHz while completing and verifying the full hardware setup. Revisit faster clocks after that milestone.
- Use 8x8 for future hardware simulation and Quartus checks. Keep the RTL parameterized, but do not routinely repeat 4x4 or 5x3 checks unless the user requests them.
- Prefer simple, clear RTL and real synthesizable storage/control for the complete design; use testbenches to drive external inputs and verify results. Save the detailed walkthrough of all SV files for the end.
- Keep the main board design focused on necessary inference/communication functions. Leave optional heartbeat and LED status logic out unless requested or needed for a specific diagnostic.
- Preserve the interactive inference-core explorer as a reference for explanations and future improvements. Its location and trace regeneration commands are documented in hardware/README.md. Keep its cycle behavior consistent with verified RTL when updating it.
- Keep the user involved in hardware and tool setup. Before creating or changing those files, explain the proposed filenames, each file's role, and important settings or assumptions. Introduce new Quartus concepts in plain language and keep changes small enough to review together.
- Bring meaningful design choices to the user with a clear explanation before proceeding.
- Keep explanations brief. Use full_system and standalone_core for the two active Quartus revisions; keep generated outputs separate from source/settings and historical checks under ignored hardware/build/previous_checks/.
- Use short, plain commit messages, such as "add uart" or "update readme". Keep setup instructions brief and put technical reference details in separate docs.
- Maintain the working 784 → 64 → 10 model, integer reference, and complete 8x8 FPGA design. Verify changes against the exact integer arithmetic before updating the baseline.
- Keep downloaded datasets and temporary files out of Git.
