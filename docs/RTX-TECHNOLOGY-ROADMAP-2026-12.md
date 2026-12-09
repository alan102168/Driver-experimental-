# RTX 3050 feature acceleration roadmap

Date: 2026-12-09  
Target: GeForce RTX 3050 6 GB, GA107, PCI ID 10DE:2584 (Ampere, SM 8.6)  
Project branch: rtx3050-dev  
Upstream baseline used by CI: NullMoth 3.3, commit 8e5351e1367fa00663312415f3a371cf7aebfa05

## Executive decision

Maximize the features the physical GA107 can actually execute; do not spoof newer GPU generations or advertise unsupported features. The first high-value path is to validate the existing upstream DLSS integration on Ampere, then improve MetalFX/DLSS frame scheduling, shader compilation, memory transfers, presentation, and video acceleration.

The experimental repository does not currently implement a full graphics driver. Its CI applies two guarded changes to a pinned NullMoth source checkout, rebuilds the Metal plugin and Rust translator, and assembles those components into the upstream v3.3 package. The Vulkan/NVK stack and most other package components are carried unchanged from the upstream release. Therefore, any new DLSS or RT work must be checked against the exact upstream NVK library actually shipped in the artifact.

## 1. Hardware capability baseline

NVIDIA's RTX 3050 6 GB specification lists Ampere, 2nd-generation RT cores, 3rd-generation Tensor cores, DLSS, Reflex, and 6 GB GDDR6 on a 96-bit interface. Its CUDA architecture target is SM 8.6 for the 0x2584 device ID according to the upstream NullMoth architecture mapping.

The existence of a hardware block does not mean a macOS API can use it. The Metal plugin, translator, Vulkan backend, kernel driver, firmware, and feature runtime must all agree on resource formats, synchronization, memory layout, and command submission.

## 2. Feature feasibility matrix

| Feature | GA107 hardware capability | macOS / NullMoth feasibility | Project decision |
|---|---|---|---|
| DLSS Super Resolution | Supported on RTX 20/30/40/50 | Upstream 3.3 contains an experimental NGX/MetalFX bridge and NVK cubin path; Ampere runtime mapping is not physically validated | Highest priority: audit and test on SM 86 |
| New DLSS Transformer SR model | NVIDIA states latest SR model presets are available across RTX generations | Depends on the matching NGX runtime, model, and correct device initialization | Validate only through official NGX capability responses |
| DLAA | Supported by RTX DLSS technology | Same integration path as DLSS SR, with native-resolution input | Validate after SR |
| DLSS Ray Reconstruction | NVIDIA lists RTX 20 and newer support | Upstream plugin has a denoised-scaler/RR path; device capability is queried from NGX | Validate only if NGX reports available on GA107 |
| DLSS Frame Generation | Official GeForce feature support starts at RTX 40 | Upstream plugin has a MetalFX frame-interpolator bridge, but that does not override NVIDIA's hardware-generation requirement | Do not advertise or force on RTX 3050 |
| DLSS Multi Frame Generation / Dynamic MFG | RTX 50 feature | Not available on GA107 | Out of scope |
| DLSS 3D-Guided Neural Rendering / DLSS 5 | RTX 50 feature | Not available on GA107 | Out of scope |
| Hardware ray tracing | GA107 has 2nd-generation RT cores | NVK/translator path is experimental; upstream docs contain conflicting status notes and explicitly describe unmeasured hardware-layout assumptions | Keep disabled until exact source and physical validation are reconciled |
| NVIDIA Reflex | RTX 3050 is listed as supported | Reflex is an application/game integration, not a generic switch in the driver; the official stack is not the NullMoth macOS stack | Investigate low-latency Metal scheduling separately; do not label it Reflex |
| NVIDIA Image Scaling (NIS) | Runs as a compute-shader image scaling/sharpening algorithm | NVIDIA's open SDK includes DX11/DX12/Vulkan compute paths; a Vulkan/MetalFX integration may be feasible without NGX, subject to licensing and image pipeline access | Best fallback/upscaling research candidate if DLSS is unavailable |
| NVENC / NVDEC | RTX 3050 includes NVIDIA video engines | NullMoth has video codec work, but Ampere-specific paths need physical tests | Validate decode and encode separately |
| General CUDA | CUDA-capable silicon | NVK's cubin import path is not a complete CUDA runtime or a drop-in CUDA driver | Do not claim general CUDA support |
| RTX Video Super Resolution / HDR, Broadcast, ShadowPlay | Feature suite tied to NVIDIA's supported apps and drivers | No equivalent general macOS/NullMoth integration established | Not a driver-level target for this project |

## 3. Existing DLSS implementation found in upstream 3.3

This is more advanced than a simple environment-variable toggle.

### 3.1 Installer and runtime

The upstream release includes:
- `plugin/nvmtl_dlss.c`: NGX/MetalFX bridge for Super Resolution, Ray Reconstruction, and Frame Generation;
- `plugin/dlss/elfhost.c` and `lnxlibc.c`: an x86-64 ELF/System-V loader and Linux ABI compatibility layer used to load NVIDIA Linux shared libraries inside the macOS process;
- `package/dlss_fetch.sh`: optional, pinned downloads of NVIDIA DLSS 310.9.16 runtimes, NGX core from NVIDIA Linux driver 620.70.06, and nvJitLink 12.9.86;
- `dlss/dlss_cache.c`: compiles selected PTX objects for the detected GPU SM with NVIDIA nvJitLink;
- `nvk/dlss/patch_dlss_cache.py`: patches NVK cubin import, cache fallback, relocations, and constant-bank handling;
- MetalFX hooks for temporal scaling, denoised scaling, and frame interpolation, including Metal 4 FX hooks where the OS exposes those APIs.

The optional installer is not run by default. Upstream `package/install.sh` only performs it when explicitly requested with `NULLMOTH_DLSS=1`; the script reports roughly 750 MB of NVIDIA files. Do not run this installation step on the user's machine until the package, architecture selection, licence terms, and GA107 validation are reviewed.

### 3.2 GA107 architecture selection

The upstream `package/dlss_fetch.sh` maps NVIDIA PCI device IDs 0x2400–0x25FF to SM 8.6. The user's 0x2584 device falls in that range. This is the expected target for the RTX 3050 family, but the actual detected display-class PCI function and resulting manifest must be checked on the machine before using any generated cache.

### 3.3 Important unvalidated Ampere assumptions

The upstream plugin's chip table comments say its NGX private chip-code slot (slot 257) was measured on an RTX 5060 only. The Ampere row uses the same chip-code constant but is explicitly marked unmeasured. The source also says the runtime's answers for Ray Reconstruction and Frame Generation are queried from NGX. Therefore:
- do not hardcode "DLSS available" for Ampere;
- do not spoof NGX architecture or capability results;
- log the detected PCI ID, selected architecture, NGX init result, SR/RR/FG capability answers, and exact runtime hashes;
- treat any failed or unknown capability query as unavailable;
- validate Super Resolution first; then Ray Reconstruction only if the runtime reports support;
- Frame Generation must remain off unless the hardware and official runtime both report support (RTX 3050 is not an officially supported FG generation).

### 3.4 NVK cubin path

The upstream NVK patch:
- reads NVIDIA fatbins and extracts PTX as a fallback when native SASS cannot be loaded;
- uses a BLAKE3 hash of the exact PTX object to find a cache entry;
- compiles the selected PTX for the target SM using NVIDIA's own nvJitLink during the optional install step;
- checks cache file ownership, permissions, size, and symlink handling before loading;
- handles cubin relocations, constant banks, and module memory placement needed by the imported kernels.

This is not a generic open-source DLSS implementation. It uses NVIDIA's own downloaded runtime/compiler components under their licences. The user must retain NVIDIA notices and licence conditions; no proprietary binary should be copied into the project repository or redistributed.

## 4. Ray tracing: keep the evidence straight

The RTX 3050 has RT cores, but there is a source-status inconsistency to resolve before touching this path:
- upstream `docs/HWRT.md` describes an optional RT-core ray-query path and says parts of the structure layout are provisional/unmeasured on a physical card;
- upstream `docs/PROVENANCE.md` describes quarantined hardware-RT work and says some RT-core files are absent from the release branch, while describing the active path as software/translator-side traversal.

The build script and exact shipped NVK binary must be checked against these documents. Until reconciled, keep hardware RT-core query paths disabled. First establish correctness with the software ray-query path, then prove the hardware structure format on a GA107 using a minimal isolated probe, with a known-good rollback path.

## 5. Low-latency and frame pacing

Do not try to imitate Reflex by changing arbitrary queue depths or forcing synchronization globally. Measure:
- CPU time spent encoding Metal commands;
- time from commit to scheduled and from scheduled to completed;
- GPU completion time and present/vblank time separately;
- number and duration of CPU/GPU waits;
- queue depth and pretranslation backlog;
- presentation-copy time, including the NVK Metal WSI host-visible copy path;
- p50, p95, and p99 frame time under identical workloads.

Potential improvements:
1. remove redundant waits only where resource hazards and completion semantics prove they are unnecessary;
2. keep shader pretranslation bounded and lower priority than on-demand work;
3. avoid recompiling pipelines when cache keys are valid;
4. tune present pacing only after correlating completion and vblank;
5. expose opt-in low-latency policy per application, never as an unsafe global default.

## 6. Upscaling fallback: NVIDIA Image Scaling

NVIDIA's public Image Scaling SDK describes a spatial upscaling/sharpening algorithm with compute shader paths for DX11, DX12, and Vulkan. This is not DLSS and does not use the Tensor cores, but it is a more realistic portable fallback to investigate if the NGX/MetalFX bridge cannot run on GA107.

Before integrating it:
- verify the SDK's current licence and source revision;
- establish whether the plugin can safely access the final image before presentation;
- implement an opt-in Vulkan compute pass with correct resource transitions;
- preserve native-resolution rendering and an unmodified fallback;
- compare image quality and GPU/CPU cost against native and DLSS SR;
- do not claim it is NVIDIA DLSS.

## 7. Video acceleration

The RTX 3050's video engines are separate from shader rendering. Test them independently:
- NVDEC: H.264, HEVC, and AV1 decode support according to the exact GA107 hardware block and upstream codec implementation;
- NVENC: H.264 and HEVC encode, including throughput, quality, latency, and power;
- surface formats, plane layout, fences, and zero-copy sharing with Metal/IOSurface;
- concurrent graphics + video workloads and VRAM pressure.

Do not enable Ampere-specific experimental codec paths globally until each codec, pixel format, and resolution is validated on the physical 3050. Report whether frames remain on-GPU or are copied through system RAM.

## 8. Priority order

### P0 — Establish actual feature state
- Identify exact macOS build, NullMoth package version, NVK dylib UUID, plugin hash, and translator hash.
- Verify PCI display function 10DE:2584 and selected SM 86.
- Inspect DLSS files/manifest only if already installed; do not download or change the machine automatically.
- Capture NGX initialization and capability logs without exposing personal identifiers.

### P1 — DLSS Super Resolution
- Verify the exact upstream v3.3 NVK contains the cubin-cache patch.
- Validate the installer-generated SM 86 cache on a clean copy of the package.
- Test SR through a controlled MetalFX sample before a game.
- Compare native rendering vs DLSS quality/balanced/performance modes; measure image quality, frame time, VRAM, and stability.
- Keep the feature opt-in and preserve native scaler fallback.

### P2 — Ray Reconstruction and shader/RT correctness
- Query NGX RR capability on GA107; do not force a positive answer.
- Verify motion vectors, depth, exposure, jitter, HDR conventions, and denoiser inputs.
- Reconcile the HWRT/provenance documentation and validate the exact ray-query path.
- Keep hardware RT disabled until a minimal physical probe passes.

### P3 — Frame pacing and memory
- Add low-overhead counters for command submission/completion, copies, barriers, cache, and queue depth.
- Profile presentation-copy cost and Shared/Private memory policy.
- A/B one change at a time with automatic fallback.

### P4 — NIS and video
- Evaluate NIS as a separate opt-in compute scaler.
- Validate NVENC and NVDEC independently on GA107.
- Add no global default until the results are repeatable.

## 9. Acceptance gates

A feature is considered implemented only when all gates pass:
1. build from pinned source and dependency hashes;
2. API capability query reports support on the target device;
3. correct output on a controlled sample;
4. no GPU fault, corruption, kernel panic, or resource leak;
5. repeated physical GA107 runs with cold/warm cache;
6. sleep/wake and application exit/relaunch tests;
7. A/B data with median and p95/p99, not a single best run;
8. opt-out switch and documented rollback;
9. upstream and NVIDIA licence notices preserved.

CI success, a visible Metal device, or a successful library load is not proof that a feature runs correctly on the RTX 3050.

## 10. Primary references

- NVIDIA RTX 3050 specifications: https://www.nvidia.com/pt-br/geforce/graphics-cards/30-series/rtx-3050/
- NVIDIA DLSS feature/hardware matrix: https://www.nvidia.com/en-us/geforce/technologies/dlss/
- NVIDIA DLSS SDK releases: https://github.com/NVIDIA/DLSS/releases
- NVIDIA Image Scaling SDK: https://github.com/NVIDIA/DLSS
- Mesa NVK experimental features: https://docs.mesa3d.org/drivers/nvk.html
- NullMoth 3.3 DLSS installer: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/package/dlss_fetch.sh
- NullMoth DLSS integration: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/plugin/nvmtl_dlss.c
- NullMoth NVK DLSS cubin patch: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/nvk/dlss/patch_dlss_cache.py
- NullMoth feature provenance: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/PROVENANCE.md
- NullMoth ray tracing status: https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/HWRT.md

## Final decision

The strongest realistic result for this card is DLSS Super Resolution with the newest compatible model, potentially Ray Reconstruction if NGX reports it, correct RT/ray-query use where physically validated, efficient video engines, and lower frame-time overhead. DLSS Frame Generation, Multi Frame Generation, DLSS 5, and other RTX 40/50-only features are not targets for GA107. Prefer a stable, measurable implementation over spoofing unsupported features.
