# Deep source audit — modular RTX 3050 driver rebuild

Date: 2026-12-09  
Experimental branch: `rtx3050-dev`  
Experimental plan commit: `fcc67a919e5cdeb6c9cda4781cce6a02fcfa1822`  
Audited upstream: `nullmoth/nvidia-macos-driver` at `8e5351e1367fa00663312415f3a371cf7aebfa05` (NullMoth 3.3)

## Executive result

The current experimental repository is a patch-and-validation harness, not a standalone driver source tree. Its workflow checks out the exact upstream commit, applies guarded textual patches, runs portable tests and builds a release-flavor plugin plus the Rust translator. Therefore, architectural work must distinguish:
- code owned in this repository;
- code borrowed from the pinned upstream source;
- code built from other pinned upstream projects;
- kernel and firmware components that cannot be responsibly replaced or declared supported without physical validation.

The upstream design already has meaningful modular boundaries, but some very large translation units and shared mutable object layouts make a clean replacement nontrivial. The correct first engineering move is to establish contracts and tests around existing boundaries, then extract modules incrementally.

## Exact source inventory and evidence

### Main Metal/plugin units

| Path | Upstream blob SHA | Size (bytes) | Initial assessment |
|---|---|---:|---|
| `plugin/NVMTLObjects.m` | `add8fe73cec217ea87b3126af61d02e616062c28` | 643,343 | Very large Objective-C implementation; object lifetime/resource semantics are coupled here |
| `plugin/NVMTLDevice.m` | `ba1096a63a1ef7fce825e4c95e06d83778c103c1` | 228,380 | Device discovery, capabilities and allocation entry points; high-level Metal API boundary |
| `plugin/NVMTLLibraryLoad.m` | `8dbba01291884c69575e2ced8ea0ec7e10d40a5b` | 232,970 | AIR loading, translation/cache/single-flight and pipeline preparation |
| `plugin/nvmtl_vk.c` | `393654cba1a27e573132e8410d56a319025e85c2` | 819,661 | Large Vulkan/NVK dispatch and GPU resource/command backend |
| `plugin/NVMTLEventSync.m` | `dc901ecef50cd757dd1d3e0bfda97beca53745f9` | 57,059 | Command submission, completion, event and surface ordering |
| `plugin/NVMTLObjects.h` | `08256e16684ea67ffd09b9ebf4b5c8e135fe7edd` | 28,667 | Shared object declarations; directly embeds backend structures such as `nvk_buffer` and `nvk_image` |
| `plugin/nvmtl_vk.h` | `7366d13dbba2e6d8186bccb9f986a0bf3fbb24d3` | 46,969 | Broad backend contract; contains opaque handles mixed with exposed implementation structs |
| `plugin/NVMTLDevice_contract.m` | `d7f6ba75d1df11ad01d58d4eb66aa5a33f85b546` | 10,286 | Device contract implementation separated from main device file |

Blob SHAs identify the exact audited upstream contents, not the experimental branch.

### Translator

- `translator/translator/Cargo.toml` blob: `7b08374ddcec9ed623fdee6b61efbdb55cd9a231`.
- Rust edition 2021; declared minimum Rust version 1.87; stable Rust is the documented build path.
- The library exposes translation entry points and the implementation is divided into AIR parsing/lowering, native typed IR/emission, owned SPIR-V construction, passes, reflection and validation.
- `translator/translator/docs/ARCHITECTURE.md` blob: `d8de3b0e1504fc60f3fd728ebcb4e9a9fadd21e0`.
- The documented pipeline parses sanitized AIR/LLVM into typed representations, emits an owned SPIR-V module, applies passes, validates with Vulkan 1.2 rules and can choose a structurally selected alternate representation before validation. Validator text is not used as a code-generation feedback loop.
- The translator has a substantial fixture and integration-test tree. Preserve it as the first correctness oracle; do not replace the translator merely to change language or branding.
- `translator/FORK.md` says the source is derived from metal2vulkan and LGPL-3.0-or-later, and that the exact upstream starting commit is not recorded. This provenance gap must be resolved before redistributing a modified translator.

## Runtime contracts observed

### Metal -> Vulkan backend

The public declarations in `plugin/nvmtl_vk.h` expose functions such as:
- `nvmtl_vk_init`;
- `nvmtl_vk_buffer_create` / `nvmtl_vk_buffer_destroy`;
- `nvmtl_vk_image_create` and sparse image variants;
- command submission begin/finish and in-flight tracking;
- device capability and statistics queries.

These are useful seams for a future backend interface, but the header is not yet a clean stable ABI: it exposes concrete `nvk_buffer`, `nvk_image`, `nvk_cmdbuf` and related state structures. A new interface should use opaque handles, explicit ownership and versioned capability structs, while a compatibility adapter maps to current upstream structures.

### Resource/object model

`NVMTLObjects.h` embeds backend state directly inside Metal object classes:
- `NVMTLBuffer` contains `nvk_buffer`, shadow memory, heap ownership and shared working-copy state;
- `NVMTLTexture` contains `nvk_image`, IOSurface state, backing buffers, view relationships and sparse metadata;
- function objects retain SPIR-V, AIR, reflection, specialization and linked-library metadata.

This coupling is a major extraction risk. Do not move allocation or lifetime logic before documenting who owns each handle, when it becomes visible to the GPU, and which completion event permits reclamation.

### Submission/synchronization

`NVMTLEventSync.m` handles queue reservations, command-buffer submission parts, pending IOSurface writes and completion ordering. It also documents cross-process WindowServer handoff concerns. This is not a generic queue implementation that can safely be replaced with a simple worker queue: surface visibility and completion semantics are part of the macOS compositor contract.

### Translator boundary

`NVMTLLibraryLoad.m` is the Objective-C integration point for AIR loading, translation and cache behavior. The Rust crate itself can be exercised offline with fixtures, but an end-to-end correctness claim requires checking the exact AIR produced by the target macOS toolchain and then validating the emitted SPIR-V and resulting rendering on the actual GA107.

## Current experimental patch audit

`tools/apply_experimental_patches.py` currently applies guarded exact-anchor modifications to the pinned upstream checkout:
1. bounds optional pretranslation queue admission at 128 waiting jobs; saturated optional prewarm is refused rather than blocking the submitting caller;
2. changes shared-VRAM page-count and page-end arithmetic to avoid overflow and clamp out-of-range page indices;
3. adds portable regression arms for queue saturation and `SIZE_MAX` boundary arithmetic.

These are small, defensible changes. They do not constitute a new Metal frontend, a new backend, or an independent driver. Keep the patch script fail-closed: each anchor must occur exactly once, and any upstream drift must stop the build.

## Important constraints discovered

### Licensing and provenance

The main plugin sources identify themselves as `PolyForm-Noncommercial-1.0.0`; the translator fork identifies LGPL-3.0-or-later. This project must not assume that all upstream code is permissively reusable or commercially redistributable. Maintain per-component license/provenance records, preserve notices, and do not combine components under incompatible assumptions. Confirm the exact license terms before redistribution.

### Platform and hardware evidence

The upstream README says Turing and newer are intended, but notes that most testing is on RTX 5060. That is not equivalent to validation of ASUS RTX 3050 6 GB / GA107 / PCI ID `10DE:2584`. The current project CI runs host/portable tests and a macOS-host component build; neither exercises this physical card. No hardware performance or complete Metal correctness result can be inferred from a successful build.

The project developer host is Windows 11. The intended first physical validation target remains Sequoia 15.8.3, with Tahoe 26 deferred. Do not conflate development host with target OS, and do not change EFI/OpenCore or install kernel components as part of this source audit.

### Kernel / firmware boundary

The upstream stack depends on NVIDIA open GPU kernel modules ported to XNU, display/accelerator kexts and GSP firmware. Those components sit below the user-space Metal/Vulkan contract. Replacing them is a separate high-risk engineering effort requiring hardware recovery and physical validation. The first rebuild should not alter them.

## Architecture decisions from this audit

1. **Own a narrow Metal-facing frontend progressively.** Keep Apple ABI and Objective-C interoperability at the outer boundary. Extract device/queue/resource behavior only behind testable contracts.
2. **Create an opaque backend ABI.** Use opaque device, queue, buffer, image and submission handles; explicit retain/release; explicit sync tokens; typed result/error codes; versioned capability queries. Implement an adapter to the current NVK plugin backend first.
3. **Keep translator stable initially.** Treat AIR->SPIR-V as a separately tested compiler service. First improve instrumentation, reproducibility, cache accounting and differential validation; only fork/replace a pass after a failing fixture or measurable bottleneck identifies it.
4. **Keep Mesa/NVK/NAK and kernel/firmware pinned.** The initial goal is to improve Metal integration and GA107-specific correctness, not reimplement a mature Vulkan stack or NVIDIA kernel interface.
5. **Separate feature capability from theoretical hardware support.** RT, Tensor/NGX, video encode/decode and advanced Metal features remain unavailable until queried, executed and validated on this exact GA107 card.

## Proposed first extraction: backend contract adapter

Create a small internal C interface, versioned and independent of Objective-C classes. Initial operations:
- create/destroy backend device;
- query immutable capabilities;
- create/destroy buffer and image;
- begin/submit/complete command batch;
- wait/signal sync token;
- map/unmap or stage host-visible memory;
- query device-loss reason and structured diagnostics.

The adapter must preserve current upstream semantics. It must not invent asynchronous completion or imply GPU work has completed before the backend reports completion. Host tests should use a deterministic fake backend; integration tests should exercise the NVK adapter.

## Test strategy

1. **Contract unit tests:** handle lifetime, invalid handle rejection, double destroy, error propagation, synchronization ordering and device-loss propagation using a fake backend.
2. **Translator regression:** run the existing Rust unit/integration fixtures unchanged; add differential tests only for identified GA107-related cases.
3. **Resource tests:** bounds, alignment, overflow, aliasing, heap placement, sparse mapping refusal and coherency.
4. **Command tests:** record -> submit -> scheduled -> completed ordering; cancellation/abandonment; cross-queue and cross-process IOSurface visibility.
5. **Physical acceptance:** enumerate exact PCI identity; render known deterministic patterns; verify readback; exercise compute and render separately; capture GPU/CPU timings and frame pacing; run repeated stress and sleep/wake only after basic stability.
6. **Performance acceptance:** compare same workload, resolution, shader, cache state and OS build; report median and p95/p99, not only peak FPS.

## Immediate implementation order

- A. Freeze this upstream SHA and record hashes for all inputs used by CI.
- B. Build a generated source manifest with path, SHA, size, license and component owner.
- C. Define the opaque backend ABI and a fake backend with host tests; do not wire it into the production Metal plugin yet.
- D. Implement the NVK compatibility adapter without changing behavior.
- E. Move one resource family at a time behind the interface, starting with buffers, then images, then command submission.
- F. Only after differential tests pass, consider replacing the internals of a module.

## Non-goals for this phase

- No complete rewrite of NVK/NAK or NVIDIA kernel modules.
- No claiming native Apple/NVIDIA driver support.
- No claim that all RTX features are active.
- No firmware, BIOS, EFI, voltage, clock or power-limit changes.
- No installable package until exact GA107 hardware validation and recovery procedure are documented.


## Addendum — first isolated contract prototype (2026-12-09)

The first extraction seam has now been added under `core/`:
- `core/include/nvmtl_backend.h`: versioned C ABI v1 with opaque device, queue, buffer, image and submission handles, status codes, size/versioned descriptors and an operation table.
- `core/tests/test_backend_contract.c`: fake backend that exercises interface validation, capability fixture, buffer lifetime, queue submission/completion and error reporting.
- `core/README.md`: documents scope and non-production status.

The test was compiled locally with GCC and Clang using `-std=c11 -Wall -Wextra -Werror -pedantic`, then rerun with AddressSanitizer and UndefinedBehaviorSanitizer; all four runs printed `backend contract: PASS`. The strict GCC compile/run is now part of the Ubuntu portable-tests CI job; run #54's portable-tests job passed, including this new step.

This is deliberately only a contract/fake-backend prototype. It is not linked into the Metal plugin, does not call NVK, and does not demonstrate physical GPU acceleration. The fake backend's RTX 3050 PCI identity and 6 GiB value are fixture data only. Before production use, add asynchronous completion/lifetime tests, a real NVK adapter, and differential tests against the pinned upstream implementation.


## Focused call-flow trace

The source-level call path was traced at the pinned upstream SHA:

- `NVMTLDevice.m` line 1077 implements `newCommandQueue`; `newCommandQueueWithMaxCommandBufferCount:` calls `nvmtl_vk_init`, allocates an `NVMTLCommandQueue`, and calls `nvmtl_vk_queue_create` (lines 1078–1084).
- `NVMTLDevice.m` line 1116 begins `newBufferWithLength:options:`; it decides storage mode and whether to use a host-visible or shared-VRAM working-copy path before backend allocation.
- `NVMTLObjects.h` embeds concrete Vulkan/NVK buffer and image state in the Metal resource objects. `NVMTLObjects.m` contains the `NVMTLBuffer` and `NVMTLTexture` implementations (lines 1054 and 1484).
- `NVMTLEventSync.m` line 679 calls `nvmtl_vk_submit_begin` for a submission part and later uses `nvmtl_vk_submit_finish` from its completion helper (line 35). It also owns pending IOSurface write tracking and WindowServer completion behavior.
- `NVMTLLibraryLoad.m` line 1203 is the `nvmtl_compile_library_entry` entry point. It validates input/readiness, checks for already-emitted SPIR-V, and uses a cache before invoking the translator. The same file declares dynamically loaded translator entry points and includes the pretranslation pool header.
- `NVMTLDevice.m` line 2823 answers Metal ray-tracing capability queries from `nvmtl_vk_rt_available()`. This query path alone does not establish physical RT correctness or GA107 support; hardware validation remains mandatory.

This confirms the first extraction points: device/queue and resource creation in the Metal frontend; a C backend seam in `nvmtl_vk.h`; submission ownership in EventSync; and a translator service boundary in LibraryLoad. The new `core/` ABI is intentionally not yet connected to any of these paths.
