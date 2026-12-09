# RTX 3050 (GA107) optimization audit

Date: 2026-12-08

## Hardware and test baseline

The current test machine reports:

- macOS 15.8.3 (build 24H241)
- NVIDIA GeForce RTX 3050, PCI device ID 10DE:2584
- 6 GB VRAM
- Metal 3
- PCIe x8
- 1920x1080 at 75 Hz

Source: user-provided `system_profiler SPDisplaysDataType` and `sw_vers` output.

This confirms device enumeration and Metal exposure. It does **not** establish benchmark performance, full feature correctness, or sustained-load stability.

## Upstream version review

The latest upstream commit found during this audit is NullMoth driver 3.3:

- Repository: https://github.com/nullmoth/nvidia-macos-driver
- Commit: `8e5351e1367fa00663312415f3a371cf7aebfa05`
- Commit date: 2026-12-07
- Changelog: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/CHANGELOG.md

The upstream support matrix says Ampere (including RTX 30) is supported by the device table, but physical validation for Ampere is still pending in that release. The documented physical validation examples are primarily RTX 5060 (Blackwell), not this RTX 3050. Therefore, 3.3 is the newest candidate found, but it cannot honestly be called a proven faster or more stable RTX 3050 build.

Relevant upstream documentation:

- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/CARD-SUPPORT.md
- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/HOW-IT-WORKS.md
- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/nvk/speed267/README.md

## Architecture-specific opportunities

The optimization target is the Ampere GA107 path, while preserving the existing kernel modules, GSP firmware, and low-level hardware initialization.

Priority order:

1. Establish exact installed driver/package revision and reproducible performance baseline.
2. Profile AIR-to-SPIR-V translation and NVK/NAK shader compilation on this actual GPU.
3. Audit pretranslation queue pressure. The worker count is bounded (1–4), but the generic job queue has no explicit queue-length cap in the inspected implementation. Each queued library job retains the library and function name. This is a candidate for a bounded admission policy, but needs workload measurements before changing behavior.
4. Evaluate existing NAK optimizations one by one. The upstream speed267 notes include optimizations whose measurements are on Apple M-series/GB7 or other proxies; those results must not be treated as RTX 3050 evidence.
5. Check memory placement, upload/copy-engine selection, synchronization, and command submission costs with targeted tests.
6. Validate correctness and stability after each isolated change.

## Guardrails

- Do not modify kexts, GSP firmware, or NVIDIA kernel modules for these user-space optimization experiments.
- Do not enable experimental compiler switches globally without an A/B test and rollback path.
- Do not claim a performance gain without before/after measurements on the RTX 3050.
- Preserve upstream attribution and license notices. The upstream repository identifies its license as PolyForm Noncommercial 1.0.0; review the license before redistributing derivatives.
- GitHub Actions can run source checks and portable tests, but cannot validate Metal/NVK behavior on the user's GPU unless a self-hosted macOS runner with that hardware is configured.

## Next required baseline data

Before selecting a code change, record the installed package version/revision and run the same small, repeatable Metal workload several times. Save the driver/plugin logs and note GPU temperature, clocks, and whether the desktop remains responsive. Compare identical settings and workloads; do not mix results from different macOS or driver builds.
