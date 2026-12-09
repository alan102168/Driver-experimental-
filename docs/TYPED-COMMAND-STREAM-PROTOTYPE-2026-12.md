# Typed command-stream prototype — ABI evolution note

## Decision

Keep `nvmtl_backend.h` ABI v1 stable. Do not reinterpret its opaque `queue_submit`
payload as a portable command list. Add a separate, versioned wire-format
prototype in `nvmtl_command_stream.h` and validate it before any backend
translation. This is an additive experiment, not an ABI v2 release.

## Wire format v1

All integers are little-endian. The stream header is exactly 24 bytes:

| Offset | Width | Meaning |
|---:|---:|---|
| 0 | 4 | magic `NMTL` |
| 4 | 2 | stream version, currently 1 |
| 6 | 2 | header size, exactly 24 |
| 8 | 4 | total byte length, exact match required |
| 12 | 4 | command count |
| 16 | 4 | flags, must be zero |
| 20 | 4 | reserved, must be zero |

Each record starts with an 8-byte header: opcode (u16), flags (u16, zero),
record size including the record header (u32). Current records:

- `FILL_BUFFER` (opcode 1, exactly 40 bytes): resource ID, byte offset,
  byte count, fill value (u32), reserved (u32 zero).
- `COPY_BUFFER` (opcode 2, exactly 48 bytes): source resource ID,
  source offset, destination resource ID, destination offset, byte count.

Resource IDs and byte counts must be nonzero. Offset + byte count is checked
for 64-bit overflow. Record lengths, command count, exact stream length,
flags, reserved fields and unknown opcodes are checked. The parser uses byte
loads rather than casting untrusted input to aligned C structs.

## Deliberately not solved yet

The stream validator cannot establish that a resource ID exists, that a range
fits the actual allocation, or that a resource remains alive through GPU
completion. Those checks belong to the backend's resource registry and
submission lifetime model. Before a production adapter, the next contract
must specify:

1. How frontend resource handles are registered and translated to backend IDs.
2. How a submission retains every referenced buffer until confirmed completion.
3. How destroy requests are deferred while a submission references a resource.
4. Queue ordering, cross-queue dependencies, events, split command buffers,
   presentation and IOSurface completion.
5. How malformed or unsupported commands fail without partial GPU side effects.

Do not implement a production NVK adapter by merely feeding this stream to
`nvmtl_vk_cmd_*` calls. First add resource-retention and transaction semantics,
then differential tests against the existing direct NVK path.

## Validation

`core/tests/test_command_stream.c` covers valid fill/copy framing, null and
short inputs, exact-length mismatch, count mismatch, unknown opcodes, reserved
bits, zero resource IDs and integer overflow. CI compiles it with strict C11
warnings and AddressSanitizer/UndefinedBehaviorSanitizer.

No GPU command is executed by these tests. They establish parser correctness
only; they do not establish RTX 3050 compatibility, Metal acceleration or
performance.
