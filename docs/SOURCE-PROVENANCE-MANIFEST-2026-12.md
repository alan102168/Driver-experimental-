# Source and provenance manifest — initial audit

Date: 2026-12-09  
Upstream repository: https://github.com/nullmoth/nvidia-macos-driver  
Pinned upstream revision: `8e5351e1367fa00663312415f3a371cf7aebfa05`  
Mesa base declared by upstream: `90a959eb` (from `nvk/MESA_BASE`)

This is an initial manifest for the files inspected during the architecture audit. Blob SHAs are Git object IDs returned by GitHub for the exact pinned revision. They are not substitutes for a full recursive lockfile.

## Audited source files

| Component | Path | Blob SHA | Size (bytes) | Declared license / provenance |
|---|---|---|---:|---|
| Metal device frontend | `plugin/NVMTLDevice.m` | `ba1096a63a1ef7fce825e4c95e06d83778c103c1` | 228,358 | PolyForm Noncommercial 1.0.0 |
| Metal object/resource model | `plugin/NVMTLObjects.m` | `add8fe73cec217ea87b3126af61d02e616062c28` | 643,187 | PolyForm Noncommercial 1.0.0 |
| AIR loading / cache / translation integration | `plugin/NVMTLLibraryLoad.m` | `8dbba01291884c69575e2ced8ea0ec7e10d40a5b` | 232,938 | PolyForm Noncommercial 1.0.0 |
| Queue / event / submission synchronization | `plugin/NVMTLEventSync.m` | `dc901ecef50cd757dd1d3e0bfda97beca53745f9` | 57,059 | PolyForm Noncommercial 1.0.0 |
| Vulkan/NVK backend implementation | `plugin/nvmtl_vk.c` | `393654cba1a27e573132e8410d56a319025e85c2` | 819,464 | PolyForm Noncommercial 1.0.0 |
| Vulkan/NVK backend declarations | `plugin/nvmtl_vk.h` | `7366d13dbba2e6d8186bccb9f986a0bf3fbb24d3` | 46,969 | PolyForm Noncommercial 1.0.0 |
| Metal resource object declarations | `plugin/NVMTLObjects.h` | `08256e16684ea67ffd09b9ebf4b5c8e135fe7edd` | 28,667 | PolyForm Noncommercial 1.0.0 |
| Device contract implementation | `plugin/NVMTLDevice_contract.m` | `d7f6ba75d1df11ad01d58d4eb66aa5a33f85b546` | 10,286 | PolyForm Noncommercial 1.0.0 |
| Rust translator package manifest | `translator/translator/Cargo.toml` | `7b08374ddcec9ed623fdee6b61efbdb55cd9a231` | 1,408 | LGPL-3.0-or-later fork metadata |
| Rust translator architecture | `translator/translator/docs/ARCHITECTURE.md` | `d8de3b0e1504fc60f3fd728ebcb4e9a9fadd21e0` | 12,256 | Documentation in translator tree |
| Upstream license | `LICENSE` | `f2575a258c9daa933e5c290754c31a85560df91a` | 4,647 | PolyForm Noncommercial 1.0.0 |
| Third-party notices | `NOTICE` | `21b45a80a451b38539dab6e34fa93baae4d0a397` | 10,048 | Component attribution and license notes |
| Translator LGPL license | `translator/LICENSE` | `491226c85a9daa933e5c290754c31a85560df91a` | 7,638 | GNU LGPL v3 |
| Translator GPL text | `translator/COPYING` | `ccbbaf61b794c7aaea10dffb486095fdc8f3a44a` | 35,069 | GNU GPL v3 text included in translator subtree |

## External component pins recorded by upstream

- Mesa base: `90a959eb`, from `nvk/MESA_BASE`.
- NVIDIA open GPU kernel modules: upstream developing documentation names tag `620.70.06`.
- GSP firmware: fetched by the upstream package process from NVIDIA's driver package; do not vendor or alter it as part of this user-space phase.
- Translator origin: `translator/FORK.md` identifies metal2vulkan by Anees Iqbal and LGPL-3.0-or-later, but explicitly says the exact starting commit is not recorded. This remains a provenance gap.

## Interpretation

- Do not treat the repository's top-level license as automatically governing every third-party subtree.
- Preserve `LICENSE`, `NOTICE`, `translator/LICENSE`, `translator/COPYING` and all relevant upstream notices.
- Before redistribution, review the exact license obligations for every included component and patch.
- This manifest covers selected audited files only. CI should later generate a complete recursive manifest from the exact checkout, including all source inputs, patches, submodules, build tools and downloaded artifacts.
