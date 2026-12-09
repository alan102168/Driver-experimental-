# Claude engineering handoff — modular RTX 3050 Metal stack

Updated: 2026-12-09  
Project branch: `rtx3050-dev`

## Mission and selected direction

Design and progressively build a **new modular macOS graphics/Metal compatibility stack for the NVIDIA RTX 3050 GA107**, reusing only components whose source, license, contracts and tests have been audited.

The user selected:
- architecture option 2: new architecture with selectively reused proven components;
- all three priorities equally: compatibility, performance and stability/balance.

Do not treat this as a request to make a few tweaks to NullMoth forever. The aim is to own the Metal-facing architecture progressively while preserving known-good backends until replacements prove themselves. Do not promise a fully native NVIDIA driver, full RTX feature support, or a 100% utilization target. GPU utilization is workload-dependent; the goal is correct hardware execution without avoidable bottlenecks.

## Hardware and development/test environment

Target GPU:
- ASUS NVIDIA GeForce RTX 3050 6 GB, GA107
- PCI ID `10DE:2584`
- expected Ampere / SM 8.6 family (confirm from actual hardware/runtime before feature decisions)

Host:
- AMD Ryzen 7 5700, 8 cores / 16 threads
- ASRock A520M-HVS
- 16 GB RAM

The user currently develops on Windows 11. macOS Sequoia 15.8.3 is the intended first physical validation target, with Tahoe 26 deferred until Sequoia is stable. Earlier conversations reported Sequoia 15.8.3 and NullMoth 3.2 with a visible Metal device, but the current installed macOS/EFI state is not confirmed. Treat enumeration as device exposure only, not proof of acceleration or correctness.

## Repositories and pinned sources

- User project: https://github.com/alan102168/Driver-experimental-
- Branch: `rtx3050-dev`
- Implementation baseline before the handoff-only metadata commits: `3c86299017fbcb4aa8da167c58989b1bb0b787d4`
- Architecture plan: `docs/REBUILD-ARCHITECTURE-PLAN-2026-12.md`
- Deep source audit: `docs/DEEP-SOURCE-AUDIT-2026-12.md`
- Audited source/provenance manifest: `docs/SOURCE-PROVENANCE-MANIFEST-2026-12.md`
- Upstream: https://github.com/nullmoth/nvidia-macos-driver
- Pinned upstream NullMoth 3.3: `8e5351e1367fa00663312415f3a371cf7aebfa05`

The user project does not contain the full upstream driver source. CI checks out the pinned upstream repository, applies guarded changes and builds/tests selected components. The experimental repository now contains an isolated C backend-contract prototype under `core/`; it is not integrated into the production Metal plugin.

## Verified project work already committed

1. Added a modular rebuild architecture plan with staged milestones and language decisions.
2. Added a deep source audit of the pinned NullMoth 3.3 architecture, code boundaries, file sizes, call paths, license/provenance concerns and GA107 validation limits.
3. Added `core/include/nvmtl_backend.h`: experimental C ABI v1 with opaque device, queue, buffer, image and submission handles; versioned descriptors; status codes; and a backend operation table.
4. Added `core/tests/test_backend_contract.c`: deterministic fake backend tests for ABI validation, capabilities fixture, buffer/image creation and destruction, queue submission, completion and error reporting.
5. Added `core/README.md` to state clearly that this is a contract prototype, not a real GPU backend.
6. Updated the Ubuntu portable CI job to compile/run the new contract test with strict warnings.
7. Local test results after adding image resources: GCC and Clang strict builds passed; AddressSanitizer and UndefinedBehaviorSanitizer runs passed. Each printed `backend contract: PASS`.
8. GitHub Actions run #60 on the latest handoff baseline: portable-tests passed, including the new contract test. At the last inspection, macOS component-build and macOS host-test jobs were still queued. Do not report the entire workflow as passed until verified.

## Deep source findings

Pinned upstream file sizes and SHA values are recorded in `docs/DEEP-SOURCE-AUDIT-2026-12.md`. Main findings:
- `plugin/nvmtl_vk.c` is a very large Vulkan/NVK backend translation unit (~820 KB).
- `plugin/NVMTLObjects.m` (~643 KB), `NVMTLDevice.m` (~228 KB) and `NVMTLLibraryLoad.m` (~233 KB) hold tightly coupled Metal object/resource, device and translation/cache logic.
- `NVMTLEventSync.m` owns queue reservations, submission lifecycle, completion and IOSurface/WindowServer ordering.
- `NVMTLObjects.h` embeds concrete backend structures such as `nvk_buffer` and `nvk_image` directly in Metal objects; this is a key extraction hazard.
- `NVMTLDevice.m` creates Metal command queues through `nvmtl_vk_init` and `nvmtl_vk_queue_create`; resource allocation also enters the backend here.
- `NVMTLEventSync.m` begins backend submissions and retires in-flight work only after completion.
- `NVMTLLibraryLoad.m` owns the AIR-to-SPIR-V integration, cache and pretranslation path.
- Translator is Rust edition 2021, minimum Rust 1.87, with a substantial test/fixture suite and an owned SPIR-V pipeline. Preserve it initially; do not rewrite it for language preference.
- Translator fork note says LGPL-3.0-or-later and does not record its exact originating upstream commit. Resolve provenance.
- Main plugin source declares PolyForm Noncommercial 1.0.0. Maintain per-component license records and do not assume commercial redistribution rights.
- Upstream's README says Turing+ is intended but most testing is on RTX 5060. RTX 3050 GA107 is not thereby physically validated.

## Current backend contract status

The new ABI is intentionally not wired into the plugin yet. It is a seam for a future compatibility adapter:
- opaque handles keep Objective-C/Vulkan structs out of the new boundary;
- explicit status values avoid silently converting unsupported operations to success;
- submit payload is consumed before return; GPU completion is a separate operation;
- the fake backend is only a call/lifetime fixture and its RTX 3050 PCI ID / 6 GB values are test data, not a hardware query.

Before production integration, add asynchronous completion and destruction-order tests, then implement an NVK adapter and differential tests against the pinned upstream backend. Do not imply that the fake backend executes GPU commands.

## Architecture decisions

1. Build a narrow Metal-facing frontend progressively; preserve Apple's required Objective-C/ABI integration.
2. Introduce an opaque, versioned backend contract; use an adapter to current NVK first.
3. Keep Mesa/NVK/NAK pinned and reuse them initially.
4. Keep the Rust AIR-to-SPIR-V translator initially; instrument and test it independently.
5. Keep NVIDIA kernel modules, kexts, GSP firmware and EFI/OpenCore untouched in this phase.
6. Add image/resource and command submission extraction only after explicit ownership, lifetime, synchronization and completion contracts exist.
7. RT, Tensor/NGX/DLSS, NVENC/NVDEC and other optional features remain off/unclaimed until measured and verified on this exact GA107.

## Engineering update — 2026-12-09

The earlier CI run for commit `8e87243e95c3be1d04a1007cadcc08ebfee6c7e9`
completed successfully across all three jobs:
- portable tests, including the original backend contract fixture;
- macOS 26 x86_64 Metal plugin and Rust translator component build, package
  assembly, checksum/package validation and artifact upload;
- applicable upstream macOS host tests.

The fake backend test was then expanded in
`core/tests/test_backend_contract.c` to cover pending asynchronous submissions,
deterministic timeout, explicit completion, per-queue sequence ordering,
device-loss status, invalid-output clearing, and resource-lifetime accounting.
CI now also compiles/runs this test with AddressSanitizer and
UndefinedBehaviorSanitizer. The follow-up workflow run for commit
`5dc82e1a7b46526ff856efc1748a0c81c2a1a8eb` was queued at the time this brief
was updated; do not claim it passed until its final status is inspected.

New documentation:
- `docs/BACKEND-CONTRACT-TESTS-2026-12.md` describes the test scope and limits.
- `docs/NVK-ADAPTER-BOUNDARY-2026-12.md` maps the staged NVK extraction plan.

The source audit confirms that NVMTLBuffer, NVMTLTexture, pipeline, sampler,
acceleration-structure, command-queue and command-buffer objects embed concrete
NVK structs and expose direct field accesses. EventSubmission also owns
in-flight retirement, retained resources, split submissions, event ordering,
presentation and IOSurface/WindowServer completion. The current ABI therefore
cannot replace production submission or resource objects yet. The next safe
implementation step is a behavior-preserving NVK facade and a complete buffer
field-access inventory, not a wholesale struct replacement.

The fake scheduler was further tightened to reject out-of-order completion:
a later submission may be marked complete but cannot retire while an earlier
sequence on that queue remains pending. The test asserts this condition before
allowing the first and then second submission to complete. The ABI header now
documents output-handle clearing, parent/child destruction order, payload-copy
semantics, timeout/device-loss meanings, and the fact that v1 does not define
cross-queue synchronization or general thread safety.

A preliminary lexical scan of the pinned plugin source found especially dense
NVK coupling in `NVMTLObjects.m` (220 `_b`-field token matches, 77 `_i`,
62 `_p`, and 386 `nvmtl_vk_*` tokens). These are source-token counts, not a
manually classified call graph. The detailed table and extraction phases are in
`docs/NVK-ADAPTER-BOUNDARY-2026-12.md`.

## Next engineering work for Claude

1. Review the ABI and test carefully; identify missing lifecycle, concurrency, alignment, format, error and ABI-versioning cases.
2. Extend the fake backend with asynchronous submissions, device-loss simulation, timeout behavior and invalid/double-destroy tests.
3. Add a contract test for cross-queue ordering and explicit resource retention until submission completion.
4. Design the NVK compatibility adapter without changing behavior; map current `nvmtl_vk.h` calls to opaque handles.
5. Only then move one resource family behind the adapter, starting with buffers, then images, then submission.
6. Keep the existing translator test suite intact and add differential fixtures only for observed failures or measurable bottlenecks.
7. Add a source manifest with pinned path, blob SHA, size, license and provenance for every external component used by CI.
8. Re-run CI and clearly separate portable tests, macOS host tests, component builds and physical RTX 3050 tests.

## Required validation and safety

- No performance claims without repeatable before/after measurements on the exact RTX 3050 under the same macOS build, workload, resolution, cache state and thermal conditions.
- No inference of acceleration from Metal device visibility, PCI enumeration or successful compilation.
- No kernel, RM, kext, GSP firmware, BIOS, EFI/OpenCore, voltage, clock or power-limit changes in this phase.
- Do not overwrite or merge into `main`; preserve the working branch.
- Do not change the user's installed system or produce an installable package until physical GA107 validation and recovery procedures are established.
- Preserve all upstream licenses and notices.
- Distinguish verified facts, hypotheses and recommendations in every report.

## Latest engineering pass — ABI hardening

The fake backend tests now cover sequence-number overflow rejection and prevent
the fake scheduler from destroying pending submissions. Invalid buffer
creation and zero-length submit paths verify that output handles remain null.
Added `core/tests/test_backend_header_cpp.cpp` to check the public ABI header
from C++17 (standard-layout descriptors/ops and function-pointer declaration).
CI now builds and runs this C++ smoke test alongside strict C11 and
AddressSanitizer/UndefinedBehaviorSanitizer tests.

These remain contract tests around a fake backend; they do not represent a
working NVK adapter or hardware command execution.

## Additional correctness fix — shared-VRAM range planner

The guarded patch script now adds input validation to
`nvmtl_swc_before_submit`: invalid state/hash, zero-sized state, missing host
or output pointer, and `maxr < 1` return `-1` before touching the state or
output. This closes an edge case where the first-upload path wrote `out[0]`
even when the caller provided zero output slots. The upstream portable test
suite is extended with zero-capacity, null-output and null-host checks.


## Engineering update — typed command stream prototype

A separate additive prototype now exists in
`core/include/nvmtl_command_stream.h`. It defines a little-endian, explicitly
sized stream header and two typed records (buffer fill and buffer copy), with
strict framing, exact-length, command-count, reserved-bit, resource-ID and
64-bit range-overflow validation. The parser reads bytes explicitly rather
than casting untrusted data to potentially unaligned structs.

Tests in `core/tests/test_command_stream.c` cover valid fill/copy records,
null/short input, length/count mismatch, unknown opcodes, reserved fields,
zero resource IDs and overflow. CI compiles and runs the test under strict
C11 and ASan/UBSan.

This does NOT replace ABI v1, submit GPU commands, validate actual allocation
sizes, retain resources, synchronize queues, or implement the NVK adapter.
The accompanying `docs/TYPED-COMMAND-STREAM-PROTOTYPE-2026-12.md` records the
format and the remaining production contract. The next blocking design is
resource registration plus submission-retention/deferred-destruction semantics;
without it, mapping IDs to `nvk_buffer` and issuing fill/copy commands could
create use-after-free or out-of-bounds GPU work.
