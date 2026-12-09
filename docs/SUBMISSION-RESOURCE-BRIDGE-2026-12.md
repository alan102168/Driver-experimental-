# Submission-to-resource bridge prototype

This prototype connects two existing host-side pieces: the typed command-stream
validator and the resource-lifetime registry.

## What it does

1. Validates the complete command stream before processing it.
2. Extracts resource IDs from FILL_BUFFER and COPY_BUFFER records.
3. Checks each referenced range against the registered resource size.
4. Retains all references transactionally for the lifetime of one submission.
5. Releases those references only when the caller reports completion/failure.

Duplicate IDs are preserved as duplicate references. This matters when a copy
uses the same resource as both source and destination.

## Build on Windows

Install a C compiler such as LLVM/Clang or MinGW-w64 GCC, open PowerShell in the
repository root, then run:

```powershell
clang -std=c11 -Wall -Wextra -Werror -pedantic -I core/include -I core core/tests/test_submission_bridge.c -o submission_bridge_test.exe
.\submission_bridge_test.exe
```

With GCC, replace `clang` with `gcc`. Expected output:

```
submission bridge: PASS (decode, bounds, retain, deferred release)
```

## Scope and limits

This is a deterministic host-side prototype. It does not allocate GPU memory,
translate commands to NVK/Metal, submit to a queue, or probe the RTX 3050.
The caller must serialize access to the registry and call completion only after
the real backend has confirmed that the submission is finished. No driver,
kext, firmware, BIOS, or OpenCore installation is involved.
