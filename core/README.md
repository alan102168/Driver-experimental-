# Experimental backend contract

This directory starts the isolated backend boundary described in the architecture plan and deep source audit.

## Current contents

- include/nvmtl_backend.h: C ABI v1, opaque device/queue/buffer/image/submission handles, explicit status codes, size/versioned descriptors and a backend operation table.
- tests/test_backend_contract.c: deterministic fake backend exercising interface validation, asynchronous submission, ordered completion, timeout/device-loss, sequence overflow, resource lifetime and error reporting.
- tests/test_backend_header_cpp.cpp: C++17 compatibility smoke test for the public C ABI.\n- include/nvmtl_command_stream.h: additive little-endian typed command-stream parser/validator prototype (fill/copy only).\n- tests/test_command_stream.c: strict parser tests for framing, counts, reserved bits, resource IDs and integer overflow.\n- docs/TYPED-COMMAND-STREAM-PROTOTYPE-2026-12.md: wire format and unresolved production-lifetime requirements.

## Important status

This is an experimental contract prototype, not a functioning GPU backend. It is not linked into the Metal plugin and does not submit work to NVK or the RTX 3050. The fake backend controls completion explicitly in tests and exists only to test the contract's call/lifetime shape.

No capability bit is asserted by the fake backend. The PCI ID and 6 GiB value in its fixture are test data for the target card, not a hardware probe.

## Rules before production integration

1. Preserve the opaque-handle boundary; do not leak Objective-C or Vulkan implementation structs through the ABI.
2. Document which thread owns each handle and the exact destruction order.
3. queue_submit consumes the command payload before returning; completion is separate and must only be reported by submission_wait after the backend confirms it.
4. The v1 command payload remains backend-private. The separate typed command-stream prototype is additive and parser-only; it does not change v1 or provide resource retention, synchronization, or a production adapter.
5. Add asynchronous fake-backend tests before wiring the adapter into production code.
6. Add an NVK adapter only after its behavior can be compared with the current upstream implementation using deterministic tests.
7. Never mark RT, Tensor/NGX, video, or other features available based on hardware family alone. Populate capability flags only from a tested backend query on the exact GPU.

The backend contract test is checked in CI with strict C11, ASan/UBSan and C++17 header compatibility. The command-stream validator is checked with strict C11 and ASan/UBSan. Neither test executes GPU work.\n\nBuild the host test with:

```sh
cc -std=c11 -Wall -Wextra -Werror -pedantic -I core/include core/tests/test_backend_contract.c -o /tmp/test_backend_contract
/tmp/test_backend_contract
```
