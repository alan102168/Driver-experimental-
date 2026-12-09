# Source audit: pretranslation and NAK candidates for RTX 3050 (GA107)

Date: 2026-12-08
Audited upstream revision: NullMoth 3.2 commit `f9e3dd03c05ad4c8d42bf33bed1134653d3529b2`
Comparison head: NullMoth 3.3 commit `8e5351e1367fa00663312415f3a371cf7aebfa05`

## Confirmed test target

The user's installed package is 3.2 on macOS Sequoia 15.8.3. 1401 reports an NVIDIA GeForce RTX 3050 GA107-A, 6 GB, the NullMoth driver running, and an NVIDIA Metal device visible. Earlier system output identifies PCI ID 10DE:2584 and Metal 3.

This is evidence of device enumeration and Metal exposure only. No measured sustained performance or full Ampere correctness validation has been provided.

## 1. 3.2 to 3.3: shared Metal/NVK files

The following files were fetched from both exact release commits and have identical Git blob SHAs:

| File | 3.2 blob | 3.3 blob | Result |
|---|---|---|---|
| `plugin/nvmtl_pretranslate.h` | `f359c2e66211a9673349b83581f7d7b290d1bf62` | same | unchanged |
| `plugin/NVMTLLibraryLoad.m` | `8dbba01291884c69575e2ced8ea0ec7e10d40a5b` | same | unchanged |
| `nvk/speed267/README.md` | `7d88c9feaf1ce5e39a39532f4e4e76f81b4e1fa6` | same | unchanged |

Therefore, upgrading 3.2 to 3.3 does not change these specific pretranslation or documented speed267 NAK patch files. The 3.3 release has other changes, including CUDA/AI work and fixes elsewhere, but there is no demonstrated RTX 3050 Metal/NVK speed gain in the inspected changelog.

## 2. Pretranslation lifecycle: verified facts

Source: `plugin/NVMTLLibraryLoad.m`

- Lines 1288–1294 document that pretranslation is opt-in via `NVMTL_PRETRANSLATE=1`, and the Cyberpunk profile enables it. It queues plain entry-point translation; function-constant variants and functions needing linking remain on the pipeline path.
- Lines 1295–1303 define a static pool. Worker count comes from `NVMTL_PRETRANSLATE_THREADS`, defaults to 2, and is clamped to 1–4.
- Lines 1305–1327 show each worker releases the retained library/name, checks eligibility, calls the same `nvmtl_compile_library_entry` used by demand translation, and updates counters.
- Lines 1329–1343 enqueue every function name in a library. Each job retains both the library and function name before submission.
- `plugin/nvmtl_pretranslate.h` defines a FIFO linked-list queue with `head`, `tail`, and `queued`, but no queue-depth maximum or admission policy.
- The single-flight mechanism is shared by background and demand compilation. `NVMTLLibraryLoad.m` lines 1213–1266 show the demand path waits on an in-flight translation, publishes the result, writes the cache asynchronously, and retires the single-flight entry after the cache write attempt.

### Risk assessment

**Unbounded queue is confirmed; harmful impact is not yet demonstrated.** A burst of large libraries can retain many library objects and function-name objects while only 1–4 workers process them. Whether this creates a real memory or latency problem depends on app behavior, number of libraries, number of entry points, cache-hit ratio, and translation duration.

A naive hard cap is not automatically safe. Dropping jobs can leave useful shaders to compile synchronously later; blocking the library-creation caller can move background work onto a latency-sensitive thread. A correct bounded policy needs explicit drop/defer semantics, counters, and a demand-path guarantee.

### Additional edge case worth testing

In `nvmtl_pretranslate.h`, `nvmtl_pool_submit` appends the job before attempting to create a worker. If `pthread_create` fails, the function still returns success and leaves the job queued. If no worker has ever started and no later submission successfully starts one, queued work can remain unprocessed. This is a low-probability resource-exhaustion path, not evidence of a normal RTX 3050 performance bottleneck. A future reliability patch should test this with an injectable thread-creation failure rather than changing scheduling blindly.

## 3. Existing portable test coverage

Source: `tools/test_pretranslate.c`

The test uses 400 synthetic functions, two background workers, and four concurrent application threads. It checks:
- a control case without single-flight produces duplicate translations;
- single-flight ensures each synthetic function translates once;
- application requests receive the expected result or refusal;
- single-flight entries retire;
- the pool starts no more than the configured worker count.

It does **not** test:
- maximum queue depth or memory pressure;
- pthread creation failure;
- fairness/starvation under backpressure;
- actual AIR translation, Metal, Mesa NVK/NAK, or RTX 3050 performance.

Documented command:

```sh
cc -O1 -pthread -I plugin tools/test_pretranslate.c -o /tmp/test_pretranslate && /tmp/test_pretranslate
```

## 4. Existing NAK optimization candidates

Source: `nvk/speed267/README.md`. The README labels these as changes in the speed-267 Mesa build tree. Its cited performance census is GB7/Apple-M-series or native-Vulkan proxy evidence, not RTX 3050/GA107 validation.

| Candidate | Upstream evidence in README | GA107 assessment | Decision |
|---|---|---|---|
| Shared-memory target cap | Neutral in GB7; off by default | No demonstrated gain | Do not enable |
| u2f magic lowering | Neutral in GB7 | No demonstrated gain | Do not enable |
| Prepass scheduler pick | 96 GB7 kernels; 67 better, 0 worse, -8.9% static cycles | Static cycle proxy is not RTX 3050 runtime | Candidate for isolated A/B only |
| Pin whole uniform pointers | GB7 census reports improvements; some native-Vulkan proxy regressions | Potentially relevant to pointer-heavy kernels; target validation absent | High-priority candidate for controlled A/B |
| Predicated loads | GB7 census shows selected kernels improve; no failures in cited census | Divergence and memory semantics need target correctness tests | Candidate only after validation harness |
| Weak stores | Shared-memory timing comparison is reported; patch timing was still pending in README | Memory-ordering/correctness-sensitive and target behavior unknown | Defer |
| Small arrays to registers | GB7 conv/path-tracing improvements reported | Occupancy/register pressure may differ on GA107 | Candidate only with occupancy/spill measurements |

No patch should be copied into the user's repository until its exact source diff, Mesa base compatibility, license notice, compile path, and rollback are established.

## 5. First engineering decision

**Do not make a performance code change yet.** There is no RTX 3050 baseline and no measured bottleneck. The safest first deliverable is a low-overhead diagnostic pass and a repeatable baseline on the installed 3.2 package.

Minimum useful measurements:

1. Cold run and warm run of the same Metal workload, with shader cache state recorded.
2. Per-library entry-point count and pretranslation queued/processed/translated/cached/skipped/refused counts.
3. Translation duration distribution (at least median and p95), not only aggregate totals.
4. Queue depth high-water mark, queue wait time, worker count, and worker-start failures.
5. Pipeline creation time separated from AIR-to-SPIR-V translation.
6. Command submission and GPU completion time separated where the existing API permits it.
7. GPU faults, plugin errors, WindowServer stability, temperature, and clock/power state during the run.

Instrumentation should be opt-in, aggregate counters/timers, and avoid per-shader synchronous disk I/O or verbose logging in hot paths.

## 6. Recommended next steps

1. Capture a reproducible 3.2 baseline on the user's Sequoia/RTX 3050 system.
2. Add only opt-in counters/timers for pretranslation queue depth and phase durations, with portable tests for queue accounting and thread-start failure.
3. If queue pressure is observed, design a bounded nonblocking admission policy that never blocks the application demand path and records deferred/dropped work.
4. Separately test NAK candidates one at a time against a known-good correctness workload and identical benchmark runs.
5. Build and install only a reversible test package; keep the known-good 3.2 installation and recovery path intact.

## 7. License and provenance

Upstream identifies the project as PolyForm Noncommercial 1.0.0 and includes NullMoth Systems copyright notices. Preserve attribution and license terms for any derived source. Do not assume commercial redistribution rights.
