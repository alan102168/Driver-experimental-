# NVK adapter extraction boundary — December 2026

## Scope

This document defines the first safe integration boundary for the experimental
backend ABI. It is an extraction plan, not an implemented adapter. The pinned
source is NullMoth 3.3 commit
`8e5351e1367fa00663312415f3a371cf7aebfa05`.

## Source facts that constrain the design

- `NVMTLDevice.m` initializes the Vulkan/NVK path through the process-level
  `nvmtl_vk_init()`. Command-queue creation then calls
  `nvmtl_vk_queue_create(&q->_q)`.
- `NVMTLBuffer` in `NVMTLObjects.h` embeds concrete `nvk_buffer` values
  for its primary allocation, shadow allocation, and related storage. The
  implementation directly reads fields such as `_b.map`, `_b.size`, and
  `_shadow.map`; destruction uses NVK retirement functions.
- `NVMTLTexture` embeds `nvk_image`, keeps an `nvk_queue *`, and may own
  additional Vulkan/NVK image and buffer views.
- Render and compute pipeline objects embed `nvk_pipeline`; sampler state
  embeds `nvk_sampler`. Acceleration structures embed `nvk_accel`.
- `NVMTLCommandQueue` embeds `nvk_queue`; command buffers embed
  `nvk_cmdbuf`. Queue submission and completion are coordinated in
  `NVMTLEventSync.m`, including in-flight allocations, resource retention,
  callback ordering, surface writes, and WindowServer completion behavior.

These are not independent opaque pointers today. Replacing a few constructors
with an opaque handle would leave many direct field accesses and lifetime
assumptions crossing the proposed boundary.

## Recommended extraction sequence

### Phase A — preserve behavior; introduce an adapter facade

1. Keep the current NVK structures and all Metal object layouts unchanged.
2. Add an NVK adapter implementation that owns the existing calls and exposes
   narrow create/destroy/query/submit functions to new code.
3. Keep raw NVK access confined to the adapter and explicitly marked legacy
   call sites; do not pretend the first facade is a complete abstraction.
4. Add parity tests that compare return codes, allocation sizes, selected
   formats, and failure behavior against the existing direct-call path.
5. Do not change global initialization, command scheduling, or event semantics
   in the same patch as the facade.

### Phase B — buffer resource encapsulation

1. Inventory every read/write of `NVMTLBuffer._b`, `_shadow`, `_swc`,
   `_hostPtr`, and `_dirtyLo/_dirtyHi`.
2. Introduce a private resource record that contains the primary and shadow
   allocation state, host mapping, shared-VRAM staging state, and retirement
   state.
3. Migrate direct field access to typed accessors in small compileable batches.
4. Preserve managed/shared/private storage fallback, host-pointer deallocation,
   zero-fill, heap suballocation, texture-buffer aliases, and deferred retirement.
5. Only after the inventory is clean should the Metal object hold an opaque
   backend resource handle instead of concrete NVK storage.

### Phase C — image and view encapsulation

Treat texture image ownership separately from IOSurface ownership, image views,
buffer aliases, host pages, heap suballocations, and parent/view references.
Keep IOSurface seed tracking and WindowServer synchronization in the Metal
frontend/event layer; they are not generic Vulkan image operations.

### Phase D — queue, command buffer, and submission boundary

The backend submission handle must not replace the existing completion model
until it can preserve:
- command-buffer status transitions and callback order;
- retained resources and residency sets until GPU completion;
- split/partial command-buffer submission;
- event wait/signal ordering;
- in-flight memory retirement and quarantine on uncertain completion;
- presentation and IOSurface write completion;
- device-loss propagation without freeing memory still potentially in use.

The experimental ABI currently exposes a single queue submission payload. It
does not yet represent Metal command-buffer parts, event dependencies,
presentations, resource retention lists, or the existing in-flight token.
Therefore it is a testable contract prototype, not yet a drop-in replacement.

### Phase E — pipelines, samplers, and acceleration structures

Migrate pipeline, sampler, and acceleration-structure handles only after the
resource and submission lifetimes are stable. Keep shader translation as a
separate subsystem; do not rewrite the Rust translator as part of backend
extraction.

## Required acceptance gates

- No direct NVK field access remains outside the adapter for the migrated
  resource family.
- Failure paths leave output handles null and unwind partial allocations.
- Resource destruction cannot race in-flight GPU work.
- Per-queue ordering and cross-queue dependencies have explicit tests.
- Device loss quarantines uncertain in-flight resources until a safe teardown
  policy is established.
- Existing upstream host tests and macOS component build pass.
- Differential tests show no behavior regression on the original NVK adapter.
- Only physical GA107 testing can establish actual RTX 3050 behavior.

## Explicit non-goals

This work does not reverse-engineer undocumented NVIDIA firmware interfaces,
modify firmware, patch OpenCore, change BIOS settings, or claim native CUDA,
DLSS, hardware ray tracing, NVENC/NVDEC, or Metal acceleration. Those require
separate evidence and hardware validation.

## Preliminary lexical access inventory

A read-only scan of the pinned plugin sources counted direct field-token
occurrences using the patterns `->_b`/`._b`, `-> _shadow` (without the
space in the actual scan), `-> _i`, `-> _q`, and `-> _p`, plus NVK API/type
names. These are lexical counts, not a manually classified call graph; some
matches may belong to other structs. They show why a full source inventory is
required before changing layouts.

| Pinned source file | `_b` | `_shadow` | `_i` | `_q` | `_p` | `nvmtl_vk_*` tokens |
|---|---:|---:|---:|---:|---:|---:|
| `NVMTLObjects.m` | 220 | 27 | 77 | 14 | 62 | 386 |
| `NVMTLDevice.m` | 11 | 10 | 18 | 6 | 7 | 125 |
| `NVMTLDevice_contract.m` | 12 | 13 | 0 | 0 | 0 | 11 |
| `NVMTLEmbedded.m` | 5 | 0 | 8 | 0 | 0 | 17 |
| `NVMTLEventSync.m` | 0 | 1 | 0 | 1 | 0 | 23 |
| `NVMTLMetal4.m` | 3 | 0 | 0 | 0 | 0 | 1 |
| `NVMTLSassResolve.m` | 17 | 0 | 0 | 0 | 0 | 5 |

The counts were taken from source files at the pinned upstream commit. They are
not runtime measurements and do not establish how often a path executes.
Before Phase B, classify each buffer field access by ownership, mapping,
staging, aliasing, synchronization, and retirement responsibility.
