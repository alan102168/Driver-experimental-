# RTX 3050 / Ryzen 7 5700 — test readiness audit

Date: 2026-12-09
Project branch: rtx3050-dev
Experimental project HEAD at audit start: 26382306154ea67049f780e4ae91d91dd23726f6
Pinned upstream: NullMoth NVIDIA Driver 3.3, 8e5351e1367fa00663312415f3a371cf7aebfa05

## Executive decision

Do not describe the current experimental package as a validated performance driver for the RTX 3050. It is a guarded component rebuild based on upstream 3.3, with two experimental changes (bounded pretranslation queue and shared-VRAM page-accounting fix). It does not rebuild the entire graphics stack and has not been tested on the user's physical Ryzen 7 5700 / GA107 system.

A targeted audit of upstream's own card-support records and issue tracker found a material warning: Ampere physical validation is still marked pending in the pinned 3.3 card-support document, and an open RTX 3050 report documents severe, inconsistent performance and frame skipping through driver 3.3. Therefore tomorrow's first session must be a controlled compatibility/diagnostic test, not an assumption that games will run at full speed.

## 1. Confirmed hardware context

- CPU: AMD Ryzen 7 5700, Zen 3 / Family 19h, 8 physical cores and 16 threads.
- Motherboard: ASRock A520M-HVS.
- RAM: 16 GB.
- GPU: GeForce RTX 3050 6 GB GA107, PCI ID 10DE:2584, expected SM 8.6.
- The exact RTX 3050 board vendor/subsystem ID, VBIOS, cooling, PSU, monitor path, and PCIe link state still need to be read from the user's machine.
- The current OS must be confirmed before selecting an installer or any OpenCore/macOS-specific step.

## 2. Important upstream RTX 3050 evidence

Pinned upstream docs/CARD-SUPPORT.md says Turing physical validation is Pending and Ampere physical validation is Pending. The automated physical validation described there is on RTX 5060 (Blackwell); RTX 5070/5080 are reported working. The document explicitly warns that a device ID being in the supported table does not prove a particular board works.

Upstream issue #507, [Bug] 1 FPS Performance on RTX 3050, remains open and was updated 2026-12-08:
- The reporter describes severe performance in Unigine Heaven/Valley and some Unreal Engine games.
- The report tracks driver versions through 3.3.
- On 2026-12-08 the reporter still described frame skipping and black-screen periods with driver 3.3, although some benchmark moments worked.
- The maintainer's December 3 reply asked for a game crash report from driver 3.1 to investigate a related report; the issue remained open at the time of this audit.
- This is evidence of a real compatibility/performance risk, not proof that every RTX 3050 board will fail. The reporter's board is a Yeston RTX 3050; subsystem/board differences from the user's ASUS card must be checked.

Upstream issue #372 is linked from #507 and the maintainer says it is tracked with other reports about the driver not coming up. Do not assume this is fixed merely because the GPU appears in System Information or 1401 reports the driver running.

References:
- https://github.com/nullmoth/nvidia-macos-driver/blob/8e5351e1367fa00663312415f3a371cf7aebfa05/docs/CARD-SUPPORT.md
- https://github.com/nullmoth/nvidia-macos-driver/issues/507
- https://github.com/nullmoth/nvidia-macos-driver/issues/372

## 3. AMD Ryzen 7 5700 / OpenCore research

AMD-OSX AMD_Vanilla documents support for AMD Family 17h and 19h Ryzen CPUs, including Ryzen, and says its patches are universal across those families when OpenCore's ProvideCurrentCpuInfo quirk is enabled. The user's Zen 3 Ryzen 7 5700 is in the Family 19h generation.

Important points:
- Confirm the OpenCore CPU patch set is actually for the installed macOS kernel version and that ProvideCurrentCpuInfo is enabled where required.
- The physical core count is 8; do not confuse it with 16 logical threads when checking any core-count field.
- AMD_Vanilla describes Algrey's default PAT patch as the general-compatible choice. Its alternative Shaneee PAT patch may prevent NVIDIA GPUs from booting and can cause HDMI/DisplayPort audio issues. For this NVIDIA system, do not switch to the alternative PAT patch as a speculative performance tweak.
- The NVIDIA graphics driver does not need CPU overclocking, PBO, Curve Optimizer, or voltage changes to test basic GPU bring-up.
- Keep CPU and RAM at their current known-good settings until the graphics path is stable. This separates CPU/OpenCore instability from GPU-driver faults.

Reference: https://github.com/AMD-OSX/AMD_Vanilla

## 4. What the experimental CI does and does not prove

The current workflow pins upstream NullMoth source commit 8e5351e1367fa00663312415f3a371cf7aebfa05; applies guarded experimental patches; runs portable queue, shared-VRAM, and cache-file tests; builds the x86_64 Metal plugin and Rust translator on macOS CI; assembles those two rebuilt components into the upstream 3.3 package; and carries NVK, kernel extensions, firmware and other package components from the upstream release unchanged.

It does not run on a physical RTX 3050 or Ryzen 7 5700; validate real Metal acceleration or frame pacing on GA107; prove DLSS, ray tracing, NVENC/NVDEC, sleep/wake, or game compatibility; or validate a custom EFI or the user's specific motherboard firmware.

Latest observed CI run at audit time:
- Run #44, commit 26382306154ea67049f780e4ae91d91dd23726f6.
- Portable-tests job passed.
- Component-build-smoke had built the Metal plugin successfully and was still building the Rust translator.
- macos-host-tests was still running.
- Do not report the full workflow as passed until all jobs finish successfully.

## 5. DLSS and ray tracing decision

The pinned 3.3 source contains an optional NGX/MetalFX bridge and an optional DLSS installer. It downloads approximately 750 MB of NVIDIA files only when explicitly opted in, checks pinned SHA-256 values, and compiles kernels for the detected SM.

For the user's 10DE:2584, the expected architecture mapping is SM 8.6. This mapping is a software selection rule, not proof that the private NGX chip-code mapping is correct for the physical GA107. In plugin/nvmtl_dlss.c, the private chip-code value is explicitly measured on RTX 5060 only; the Ampere row is unmeasured.

Decision:
- Do not download/install optional DLSS assets during the first boot/graphics smoke test.
- First record PCI display-class ID, plugin/NVK versions, driver startup logs, and actual capability-query results.
- Only test DLSS SR after normal rendering is stable and NGX initialization/capability queries succeed.
- Never force DLSS RR or FG based on a guessed capability. RTX 3050 is not an official DLSS Frame Generation generation.
- Hardware RT query path remains off by default. Upstream docs/HWRT.md says software traversal remains the active fallback and the on-card structure encoder layout is not fully measured. Do not enable NVK_HWRT_QUERY=1 for the first test.

## 6. First-session test ladder

### Gate 0 — before touching the installed system
- Confirm exact macOS version/build and current NullMoth/1401 versions.
- Confirm which OpenCore EFI actually boots the system.
- Make a verified backup of that EFI and retain the original USB boot path.
- Confirm Windows still boots from the boot picker.
- Verify the experimental package SHA-256 and its SHA256SUMS.
- Do not proceed if the backup or rollback boot path is missing.

### Gate 1 — driver installation / boot only
- Use the supported installer/1401 workflow; do not manually mix package versions.
- Do not inject the installed NullMoth kexts a second time from EFI/OC/Kexts.
- Keep CPU, GPU, RAM, BIOS and firmware settings unchanged.
- First boot: allow the documented GPU bring-up delay; do not force-restart during it.
- If the desktop fails, use the documented one-time driver-off/removal recovery route rather than editing multiple boot arguments at once.

### Gate 2 — verify the stack before benchmarking
Capture macOS version/build; loaded NullMoth kexts; System Information display report; exact PCI vendor/device/subsystem IDs for the NVIDIA display-class function (not HDMI audio function); NullMoth/1401 report ID and startup logs; NVK device creation result, renderer/device name, and Metal device/capability report; CPU model/core count, RAM and GPU telemetry available on this OS.

A Metal: supported label or loaded kext list is only a bring-up signal, not proof of correct 3D acceleration.

### Gate 3 — controlled rendering
- Start with a small known Metal sample or a simple 3D workload.
- Then test a repeatable benchmark at conservative resolution/settings.
- Capture average FPS and frame-time distribution, not just the maximum FPS.
- Repeat cold and warm cache.
- Check for black frames, skipped/reversed frames, corruption, GPU faults, WindowServer restarts, and unusual CPU saturation.
- If rendering is broken or extremely slow, stop and gather logs; do not add DLSS, HWRT, or overclock variables.

### Gate 4 — optional feature tests
Only after Gates 0–3 pass: video decode and encode independently; DLSS SR only after successful NGX initialization and a controlled MetalFX test; RR only if reported supported and the input data path is correct; hardware RT only after a separate physical probe validates the structure format; sleep/wake and repeated app launch/exit tests.

## 7. Ryzen and system stability policy

During the initial graphics validation: CPU stock settings; no PBO/Curve Optimizer change; GPU stock settings; no voltage, clock, or power-limit changes; RAM stock known-good profile; no timing/frequency change. Do not change PAT patch, Above 4G, CSM, ReBAR, or BAR settings as random performance tweaks. Capture CPU and GPU temperatures/clocks/power read-only if the OS exposes them. Stop on kernel panic, GPU fault/reset, WHEA/MCE, visual corruption, repeated WindowServer crash, freeze, reboot, or abnormal thermal behavior.

After stable graphics validation, host tuning can be considered separately, one subsystem and one variable at a time, with a baseline and rollback. The driver itself must never silently apply voltage, clocks, PBO, Curve Optimizer, memory timings, or firmware changes.

## 8. Current readiness classification

| Area | Current evidence | Status |
|---|---|---|
| Source patch correctness | Portable CI job passed | Partial |
| Metal plugin build | Completed successfully in CI run #44 | Partial |
| Rust translator build | In progress at audit time | Pending |
| Package assembly / checksum | Pending | Pending |
| Physical RTX 3050 boot | No local test | Unknown |
| RTX 3050 3D performance | Upstream issue #507 reports serious problems through 3.3 | Risk / unvalidated |
| Ryzen 7 5700 OpenCore support | AMD_Vanilla documents Family 19h support | Requires EFI verification |
| DLSS on GA107 | SM86 mapping exists; NGX private chip mapping unmeasured | Experimental / not validated |
| Hardware RT | On-card structure layout partly unmeasured | Keep off |
| Video engines | Not physically validated on this machine | Unknown |

## Final recommendation

Tomorrow's first goal is to establish a clean, recoverable baseline and verify that the RTX 3050 actually accelerates a simple 3D workload. Do not begin with DLSS, hardware RT, or overclocking. If the basic renderer is unstable or very slow, capture diagnostics and stop. The most useful result from the first session may be a precise failure report rather than a benchmark score.

A successful CI run is necessary for package confidence, but only the user's physical GA107 and Ryzen 7 5700 can establish actual compatibility.