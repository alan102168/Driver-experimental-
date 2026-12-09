# Claude review brief — RTX 3050 / GA107 user-space optimization

## Objective

Perform a source-level engineering review of NullMoth's NVIDIA macOS driver for the user's NVIDIA GeForce RTX 3050 6 GB (GA107, PCI ID 10DE:2584), then propose the safest high-value optimization plan. Do not promise performance gains without measurements on this exact GPU.

## User's confirmed test machine

- macOS Sequoia 15.8.3 (build 24H241)
- NullMoth driver package installed: 3.2
- 1401 reports driver state: running
- NVIDIA GeForce RTX 3050 GA107-A, 6 GB
- NVIDIA Metal device visible
- Earlier system report: Metal 3, PCIe x8, 1920x1080 at 75 Hz
- CPU: AMD Ryzen 7 5700; motherboard: ASRock A520M-HVS; RAM: 16 GB

The display proves device enumeration/Metal exposure only. No repeatable performance benchmark, sustained-load test, or full correctness certification has yet been supplied.

## Repositories and branches

- Upstream: https://github.com/nullmoth/nvidia-macos-driver
- Upstream 3.2 commit: `f9e3dd03c05ad4c8d42bf33bed1134653d3529b2`
- Upstream 3.3 commit: `8e5351e1367fa00663312415f3a371cf7aebfa05`
- User project: https://github.com/alan102168/Driver-experimental-
- Work branch: `rtx3050-dev`
- Preserve `main`; do not merge or rewrite it.
- User project currently contains documentation only; upstream driver source has NOT been imported. Do not assume source files exist in the user repo.

## Scope constraints

Focus on user-space components and the Ampere/GA107 execution path:

1. AIR-to-SPIR-V translation and translation/cache behavior.
2. Metal-to-NVK command submission, resource binding, synchronization, and memory management.
3. Mesa NVK/NAK compiler behavior for Ampere.
4. Shader compilation, pipeline creation, and pretranslation scheduling.

Do not change NVIDIA kernel modules/kexts, GSP firmware, low-level RM code, OpenCore, or unrelated installer components as part of performance experiments. Avoid global experimental compiler flags. Do not change multiple optimization variables in one patch.

## Existing findings to verify independently

1. The 3.2-to-3.3 comparison is one release commit. The 3.3 changelog does not document a measured RTX 30/Ampere Metal/NVK performance improvement. Do not recommend 3.3 as a proven speed upgrade.
2. Upstream's card-support matrix lists Ampere/RTX 30 but says physical validation is pending. Treat RTX 3050 support as unvalidated until tested on this exact card.
3. `plugin/nvmtl_pretranslate.h` implements single-flight duplicate avoidance and a worker pool capped at 1–4 workers (default 2 in the caller).
4. `plugin/NVMTLLibraryLoad.m` submits one job for each eligible function entry point when `NVMTL_PRETRANSLATE=1`. The worker count is bounded, but the inspected queue has no explicit maximum queue depth. Jobs retain references to the library and function name. Determine whether this can cause real memory/latency pressure in realistic workloads before proposing a queue cap; a cap could also starve useful pretranslation.
5. `tools/test_pretranslate.c` is a portable concurrency test using a stub translator. Its documented build command is:
   ```sh
   cc -O1 -pthread -I plugin tools/test_pretranslate.c -o /tmp/test_pretranslate && /tmp/test_pretranslate
   ```
   It checks single-flight behavior, failures, and worker-count limits, but does not test Metal, NVK, GPU correctness, or real shader performance.
6. Existing persistent shader cache has integrity checks and atomic temp+rename writes; do not duplicate it.
7. Existing NAK patch notes in `nvk/speed267/README.md` include shared-memory cap, u2f magic, prepass scheduling, pin-uniform pointers, predicated loads, weak stores, and small-array-to-register changes. Measurements are not RTX 3050 proof. Audit applicability to Ampere and correctness implications individually.
8. Upstream license is PolyForm Noncommercial 1.0.0 with NullMoth copyright/notice requirements. Preserve all notices and do not propose commercial redistribution.

## Required review tasks

A. Clone/read the exact upstream 3.2 baseline and 3.3 head. Identify all changes between them relevant to the user-space Metal/NVK path. Explain why each relevant change is or is not useful for GA107. Ignore unrelated platform support unless it affects shared components.

B. Trace the complete pretranslation lifecycle:
- call sites and activation conditions;
- queue data structure, ownership, memory lifetime and drain/shutdown behavior;
- library/function retain/release balance;
- behavior when submission fails;
- interaction with synchronous pipeline requests and single-flight;
- whether the unbounded queue is a demonstrated issue or merely theoretical.
Propose a bounded/adaptive design only if supported by evidence, including starvation/backpressure behavior and tests.

C. Audit existing NAK patches for NVIDIA Ampere/GA107 specifically. For each candidate, report source location, required compiler/Mesa version, hardware assumptions, correctness risks, expected workload relevance, and a test that could falsify the expected benefit. Do not transplant patches measured only on Apple/GB7 proxies as if they were GA107 results.

D. Identify the top three measurable bottlenecks in the user-space path and the minimum instrumentation needed to distinguish translation time, pipeline creation, queue wait, command submission, synchronization, memory copies, and GPU execution. Avoid high-overhead logging in hot paths.

E. Recommend one first patch only. It must be small, isolated, reversible, and testable. If there is insufficient evidence for a code patch, explicitly recommend instrumentation/baseline work instead.

## Required deliverables

1. Findings with exact file paths and line references from the checked-out upstream revision.
2. A ranked optimization table: hypothesis, evidence, expected benefit, risk, GA107 relevance, validation method.
3. One recommended first change, or a clear explanation why no code change is justified yet.
4. A patch diff only if the evidence supports it; do not edit source code just to produce activity.
5. Portable tests and macOS/RTX 3050 hardware tests, clearly separated.
6. Rollback instructions.
7. A short list of exact logs/metrics the user should capture on their machine.

## Hard rules

- Never claim a speedup without before/after measurements on this RTX 3050 under the same macOS build, workload, settings, and thermal conditions.
- Never claim physical Ampere validation based solely on PCI enumeration or Metal device visibility.
- Never change kext/RM/GSP/OpenCore layers.
- Never overwrite or merge into `main`.
- Do not silently change the user's installed 3.2 driver.
- Preserve upstream license/attribution.
- Separate verified facts, hypotheses, and recommendations.
