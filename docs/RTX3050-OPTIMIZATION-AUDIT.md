# RTX 3050 (GA107) optimization audit

Date: 2026-12-08

## Hardware and installed baseline

The user's 1401 screenshot confirms:

- macOS Sequoia 15.8.3
- Installed NullMoth driver package: **3.2**
- NVIDIA GeForce RTX 3050, GA107-A, 6 GB
- 1401 reports the NullMoth driver as **running**
- NVIDIA Metal device is visible
- BAR1 memory window: 8 GB, with 256 MB reported by firmware
- Resizable BAR supported but currently off; Above 4G Decoding enabled

Earlier system output reports PCI device ID 10DE:2584, Metal 3, PCIe x8, and 1920x1080 at 75 Hz.

This confirms enumeration and Metal exposure. It does **not** establish benchmark performance, full feature correctness, or sustained-load stability.

## 3.2 versus upstream 3.3

The latest upstream commit found during this audit is NullMoth driver 3.3:

- Repository: https://github.com/nullmoth/nvidia-macos-driver
- Commit: `8e5351e1367fa00663312415f3a371cf7aebfa05`
- Commit date: 2026-12-07
- 3.2 base commit: `f9e3dd03c05ad4c8d42bf33bed1134653d3529b2`
- Changelog: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/CHANGELOG.md

The 3.2-to-3.3 comparison is one release commit. The 3.3 changelog emphasizes local CUDA/AI support, legacy/AMD/Intel GPU experiments, installer/security work, and other fixes. It does not document a measured AIR-to-SPIR-V, NVK/NAK, or Metal command-path performance improvement for RTX 30/Ampere.

**Decision:** do not recommend installing 3.3 solely as an RTX 3050 performance upgrade. It may contain useful fixes and security changes, but no evidence found establishes that it is faster for this Metal/NVK workload.

The upstream support matrix says Ampere (including RTX 30) is present in the device table, but physical validation for Ampere is still pending in that release. The documented physical validation examples are primarily RTX 5060 (Blackwell), not this RTX 3050.

Relevant upstream documentation:

- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/CARD-SUPPORT.md
- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/HOW-IT-WORKS.md
- https://github.com/nullmoth/nvidia-macos-driver/tree/main/nvk/speed267

## Architecture-specific opportunities

The optimization target is the Ampere GA107 path, while preserving the existing kernel modules, GSP firmware, and low-level hardware initialization.

Priority order:

1. Establish a reproducible performance baseline on this exact 3.2 installation.
2. Profile AIR-to-SPIR-V translation and NVK/NAK shader compilation on this actual GPU.
3. Audit pretranslation queue pressure. The worker count is bounded (1–4), but the generic job queue has no explicit queue-length cap in the inspected implementation. Each queued library job retains the library and function name. This is a candidate for bounded admission, but needs workload measurements before changing behavior.
4. Evaluate existing NAK optimizations one by one. The upstream speed267 notes include optimizations whose measurements are on Apple M-series/GB7 or other proxies; those results must not be treated as RTX 3050 evidence.
5. Check memory placement, upload/copy-engine selection, synchronization, and command submission costs with targeted tests.
6. Validate correctness and stability after each isolated change.

## Guardrails

- Do not modify kexts, GSP firmware, or NVIDIA kernel modules for these user-space optimization experiments.
- Do not enable experimental compiler switches globally without an A/B test and rollback path.
- Do not claim a performance gain without before/after measurements on the RTX 3050.
- Preserve upstream attribution and license notices. The upstream repository identifies its license as PolyForm Noncommercial 1.0.0; review the license before redistributing derivatives.
- GitHub Actions can run source checks and portable tests, but cannot validate Metal/NVK behavior on the user's GPU unless a self-hosted macOS runner with that hardware is configured.

## Next baseline capture

Use the same small, repeatable Metal workload several times on package 3.2. Save the driver/plugin logs and note GPU temperature, clocks, and whether the desktop remains responsive. Compare identical settings and workloads; do not mix results from different macOS or driver builds.
