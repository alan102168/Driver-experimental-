# Full macOS validation suite

Branch: `rtx3050-dev`

Run from the repository root on the macOS machine:

```bash
git pull origin rtx3050-dev
bash tools/run_macos_full_test_suite.sh
```

The runner executes the existing prototype suite first (portable C/C++ contract
tests, available sanitizers, and the Metal compute smoke test). Only if that
stage succeeds does it start the RTX 3050 Metal stress test.

The stress stage defaults to 10,800 seconds (3 hours). For a shorter validation:

```bash
NVMTL_STRESS_SECONDS=300 bash tools/run_macos_full_test_suite.sh
```

This example runs the stress stage for five minutes after the first stage passes.
To stop, press Control-C in Terminal. Keep the Mac supervised during prolonged
GPU load and stop if the system behaves abnormally.

The suite runs stages sequentially, not concurrently, to avoid tests competing
for GPU resources and to make failures easier to attribute. A PASS only applies
to the tests that actually completed. It does not establish full 3D acceleration,
game compatibility, DLSS, ray tracing, or production readiness.
