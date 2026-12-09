# macOS host + Metal smoke prototype

This is a safe, read-only validation prototype for a macOS host. It does not
install kexts, change OpenCore, edit firmware, or modify system settings.

## Run

From the repository root on macOS:

```sh
chmod +x tools/run_macos_prototype_tests.sh
./tools/run_macos_prototype_tests.sh
```

The script compiles and runs the portable C/C++ tests already present in
`core/tests`, attempts an AddressSanitizer/UndefinedBehaviorSanitizer build,
then compiles and runs `tools/macos_metal_smoke.m`.

## What the Metal test does

It enumerates every Metal device macOS exposes, compiles a tiny Metal compute
kernel, submits 256 deterministic integer operations, waits for completion,
and verifies every output value. It reports the exact Metal device name.

If the RTX 3050 is not listed, the test did not exercise that card. If it is
listed and the compute test passes, that proves only that this small Metal
compute workload completed on that device. It does not prove correct 3D
rendering, game compatibility, frame pacing, DLSS, ray tracing, video encode
or decode, or long-term stability.

## Safety and scope

- No installer or privileged command is used.
- No kext, EFI, OpenCore, NVRAM, BIOS, or firmware setting is changed.
- No GPU clocks, voltage, power limits, or fan settings are changed.
- The test allocates two small buffers and submits one 256-element compute job
  per Metal device.
- A failure is diagnostic evidence, not permission to change boot settings.

This prototype is a host-side test harness, not an NVIDIA driver.
