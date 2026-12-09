# Hardware validation and safe tuning protocol

Date: 2026-12-09
Target host: AMD Ryzen 7 5700, ASRock A520M-HVS, 16 GB RAM, GeForce RTX 3050 6 GB GA107 (10DE:2584)
Project branch: rtx3050-dev

## Purpose

Define a repeatable validation process before any experimental driver, GPU tuning, CPU tuning, or memory tuning is considered usable. The goal is measurable sustained performance with a known recovery path, not a one-run benchmark record.

This document is a test protocol, not permission for the driver to change firmware, voltage, clocks, power limits, or boot configuration.

## 1. Strict separation of responsibilities

The graphics driver must never silently tune CPU or GPU voltage, clocks, power limits, fan curves, memory timings, PBO, Curve Optimizer, or firmware settings.

CPU tuning (PBO/Curve Optimizer), GPU tuning (frequency/voltage/power curve), and RAM tuning are separate host-level experiments. They must be performed manually through supported vendor/firmware tools, one subsystem at a time, with the user choosing each change. The driver itself remains at stock host settings during initial validation.

No automatic BIOS/UEFI writes, voltage writes, overclock application at boot, firmware flashing, or persistent tuning profiles are permitted in project code.

## 2. Establish a stock baseline first

Before changing anything, record:
- motherboard model and BIOS version;
- CPU model, core/thread count, stock boost behavior, package temperature and power telemetry;
- GPU PCI vendor/device IDs, VBIOS version if available, driver/package hashes, temperature, hotspot if exposed, clock, memory clock, power, fan and VRAM use;
- RAM capacity, channel mode, frequency and reported timings;
- OS build, kernel, graphics stack versions, display resolution/refresh rate;
- ambient temperature and case/fan configuration where known.

Run the same workloads at stock settings at least three times after a warm-up. Record median, p95 and p99 frame time, average FPS, GPU/CPU utilization, peak temperatures, peak VRAM/RAM use, power and errors. Preserve raw logs.

## 3. Sensor and safety telemetry

Collect read-only telemetry at a modest interval and timestamp it against workload phases. Avoid high-frequency polling that itself creates overhead.

Stop a test immediately if any of the following occurs:
- thermal throttling that was not present in baseline, temperature reaches the hardware/vendor limit, or cooling behaves abnormally;
- GPU reset, driver timeout, visual corruption, machine check, WHEA error, kernel panic, freeze, unexpected reboot, or application crash;
- memory-test error, filesystem error, or unexplained sensor discontinuity;
- fan failure, abnormal electrical smell/noise, or other physical warning.

Do not infer a safe voltage or temperature limit from a generic internet value. Use the exact CPU/GPU vendor specifications and motherboard/board-vendor limits for the specific component and firmware revision. If a sensor or limit is unavailable, do not guess.

## 4. Test stages

### Stage A — software correctness at stock settings
1. Build from pinned source and dependency hashes.
2. Run static checks and portable unit tests.
3. Verify package manifests and signatures/checksums.
4. Run on a non-production test installation or a known-good bootable copy.
5. Test basic display, multiple resolutions, application launch/exit, sleep/wake and recovery.
6. Keep a known-good boot entry and a backup of EFI/OpenCore before any system-level driver test.

### Stage B — controlled graphics validation
Use deterministic workloads and fixed settings:
- shader/pipeline compilation cold and warm;
- sustained 3D rendering;
- VRAM allocation/release and memory pressure;
- texture upload/readback and shared-memory paths;
- presentation and frame pacing;
- video decode and encode as separate test groups;
- DLSS/MetalFX only when the runtime explicitly reports the capability.

Run short smoke tests first, then progressively longer tests. A successful load or one frame is not acceptance.

### Stage C — host stability
At stock settings, test CPU, RAM and GPU independently before combined workloads. Then test combined CPU+GPU load while monitoring temperatures, power, errors and system responsiveness. Do not run simultaneous stress tests as the first diagnostic step because they obscure the failing component.

### Stage D — optional tuning experiments
Only after the stock baseline and stock stability tests pass:
1. Save the exact baseline and recovery instructions.
2. Change one variable in one subsystem.
3. Keep the other subsystems at stock settings.
4. Use the platform/vendor-supported control path; never write undocumented registers.
5. Start with a small, reversible change; do not copy settings from another CPU, GPU board, BIOS, or user.
6. Run the relevant stability test, then a mixed workload, then normal real-world use.
7. Compare repeated runs against baseline, including p95/p99 frame times and errors.
8. If performance does not improve consistently, revert.
9. Never auto-apply an unvalidated profile at boot.

For CPU experiments, PBO/Curve Optimizer behavior is motherboard- and BIOS-dependent and must be validated independently of this graphics driver. For GPU experiments, the RTX 3050 board's power delivery, cooling and VBIOS matter; do not assume all RTX 3050 cards share the same safe curve or power limit. RAM changes require dedicated memory testing and a clean error-free result before graphics tests.

## 5. Acceptance gates

A change is accepted only if:
- the exact source/configuration is recorded;
- the test is repeatable across at least three runs;
- no new correctness, stability, thermal, memory or system errors appear;
- performance improvement exceeds run-to-run noise;
- p95/p99 frame times do not regress materially;
- idle, load, sleep/wake, application exit/relaunch and recovery are checked where applicable;
- a documented opt-out and rollback exist.

A benchmark score alone never proves stability. A test that passes in a VM or CI does not prove physical GA107 stability.

## 6. Rollback and recovery

Maintain:
- untouched known-good package;
- checksum of each experimental package;
- backup of EFI/OpenCore and a bootable recovery option before system driver changes;
- recorded stock BIOS settings before manual tuning;
- a clear uninstall/disable path;
- logs from the last known-good and failing run.

If a tuning change prevents normal boot, use the motherboard's documented recovery procedure or reset settings through its documented method; do not repeatedly force power cycles or guess at firmware options.

## 7. Project-specific constraints

- Target CPU: Ryzen 7 5700 (8 cores / 16 threads).
- Target GPU: GeForce RTX 3050 6 GB GA107, PCI ID 10DE:2584, Ampere / SM 8.6.
- Memory: 16 GB system RAM.
- Motherboard: ASRock A520M-HVS.
- The driver project is not a CPU overclocking utility and must not become one.
- The current CI workflow is source/build/host-test validation only; it cannot validate the user's physical Ryzen/GA107 system.
- No physical hardware test has been performed by CI.
- Keep all optional acceleration and tuning paths disabled by default until the applicable gates pass.

## Final rule

Stock stability first. Driver correctness second. Performance tuning third. Any change that cannot be measured, reproduced, and rolled back does not ship as an enabled default.
