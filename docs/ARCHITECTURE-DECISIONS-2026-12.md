# Architecture decision record — RTX 3050 experimental driver

Date: 2026-12-09
Target: NVIDIA GeForce RTX 3050 GA107 (PCI ID 10DE:2584)
Branch: rtx3050-dev

## Decision summary

Keep the upstream NullMoth/Mesa architecture and modernize it incrementally. Do not rewrite working subsystems merely to adopt newer languages or build tools. Every runtime optimization must have a correctness test and an A/B benchmark on the target GPU before it is enabled by default.

## Corrected language map

| Area | Preferred implementation | Decision |
|---|---|---|
| NVK Vulkan driver and low-level Mesa integration | C | Keep the upstream C implementation and its ABI. |
| NAK NVIDIA shader compiler | Rust | Keep Rust: Mesa 26.2 release notes show ongoing Rust work in NAK and Mesa's Rust compiler infrastructure. Do not rewrite NAK in C++. |
| AIR/SPIR-V translator | Existing Rust implementation | Keep it unless profiling identifies a concrete bottleneck. Rust 2024 is stable, but changing the edition is not itself a performance optimization. |
| Metal/macOS plugin | Objective-C; Objective-C++ only where C++ interop is actually needed | The current plugin is Objective-C. Avoid converting files wholesale. |
| Existing C++ code | C++ at the standard already supported by its dependency/toolchain | Consider C++23 only per-target after checking the exact Xcode/Clang baseline. |
| Build/test automation | Python and shell | Keep scripts simple, deterministic, and fail-closed. |

### Language-standard policy

- Do not globally switch Mesa or the plugin to C23/C++23. Apple documents these dialects, but language-mode availability does not guarantee all dependencies or upstream sources are compatible.
- Use the language standard required by the pinned upstream project. Raise a standard only for a self-contained target after compile and test coverage.
- Mesa 26.2 release notes specify Rust 1.85.0 as the minimum Rust version for that Mesa release. This is not a reason to change the separate NullMoth translator toolchain blindly.
- Pin toolchain versions in CI; avoid unpinned nightly compilers for release artifacts.

## Build-system decision

- **Mesa/NVK:** preserve Meson with Ninja backend. Mesa's official build documentation identifies Meson as its build system and Ninja as its normal backend.
- **NullMoth plugin and packaging:** preserve the upstream build/release scripts unless a measured maintenance issue justifies a scoped change.
- **CMake:** use only for a dependency/component that already uses CMake or requires it. Do not introduce a second top-level build system for Mesa.
- **LLVM/Clang:** use the compiler/tooling required by the upstream source. LLVM is not a replacement for NAK and should not be added as a new shader compiler without evidence.

## Modern engineering improvements to prioritize

1. Reproducible builds: pin source commits, compiler versions, SDK/target architecture, and dependency revisions.
2. Correctness before speed: test shader output, memory lifetime, synchronization, queue saturation, cache invalidation, and failure paths.
3. Observability: opt-in counters/timers for translation latency, cache hits/misses, queue depth, pipeline creation, memory copies, and GPU completion.
4. Benchmark discipline: identical workload/settings, warm and cold cache runs, multiple repetitions, median and spread, and a baseline from the same physical GA107.
5. Safe experiments: one optimization per branch/commit, runtime opt-in, known-good fallback, and automatic rollback path.
6. CI matrix: portable unit tests; macOS host tests; x86_64 packaging checks; artifact hash and package manifest checks.
7. Static/dynamic analysis: warnings-as-errors for new isolated code where practical; sanitizers for portable test harnesses when supported; fuzz parsers and cache-file inputs.
8. Compatibility: keep the user's known-good boot path and original driver package untouched until a target-machine test passes.

## RTX 3050-specific guardrails

- A successful source build or GitHub Actions run does not prove that Metal acceleration works on GA107.
- The previous experimental package was assembled from upstream NullMoth 3.3 with a rebuilt plugin and translator, but has not been validated on a physical RTX 3050.
- Do not change kernel modules, GSP firmware, RM, OpenCore/EFI, or the installed driver as part of user-space performance experiments.
- Do not enable NAK optimization candidates globally based on Apple/GB7 proxy measurements.
- No FPS or performance claim without before/after results on the user's exact GPU and macOS version.

## Evidence and references

- Mesa NVK documentation: https://docs.mesa3d.org/drivers/nvk.html
- Mesa 26.2 release notes (Rust compiler/NAK work; Rust minimum 1.85): https://docs.mesa3d.org/relnotes/26.2.0.html
- Mesa build instructions (Meson/Ninja): https://docs.mesa3d.org/meson.html
- Rust 1.85 release notes (Rust 2024 stable): https://doc.rust-lang.org/releases.html
- Cargo rust-version/MSRV behavior: https://doc.rust-lang.org/cargo/reference/rust-version.html
- Apple Xcode C/C++ language settings: https://developer.apple.com/documentation/xcode/build-settings-reference
- Apple C++23 feature availability by Xcode version: https://developer.apple.com/xcode/cpp/

## Acceptance criteria for future changes

A proposed change is accepted only if:
- it has a clear hypothesis and target subsystem;
- it does not silently change public ABI or upstream semantics;
- it includes a regression/correctness test;
- it builds with pinned toolchains;
- it has an A/B benchmark plan;
- it remains disabled by default until GA107 validation passes;
- it has a documented revert path.
