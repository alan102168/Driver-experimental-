# Metal command-stream adapter slice

This experiment translates the v1 typed command stream into one Metal blit
command buffer. It currently supports only:

- `FILL_BUFFER`: Metal's byte-fill operation; the low 8 bits of the stream's
  32-bit fill value are repeated across the target range.
- `COPY_BUFFER`: a Metal buffer-to-buffer copy.

Before commit, the adapter validates stream framing, resolves every referenced
buffer, and checks each range against the actual `MTLBuffer.length`. Overlapping
copies within the same Metal buffer are rejected. A successful call commits
one command buffer; the caller must keep referenced buffers alive until that
command buffer completes.

## Run on macOS

From the repository root:

```bash
bash tools/run_macos_metal_command_stream_test.sh
```

The test creates two shared Metal buffers, submits fill + copy, waits for GPU
completion, and checks the resulting bytes on the CPU. It also checks malformed
stream rejection.

## Scope

This is the first real Metal translation slice, not a complete backend or
NVIDIA driver. It does not implement render/compute pipelines, resource
allocation policy, synchronization across queues, presentation, or recovery.
The default Metal device may not be the RTX 3050; confirm the device name in
the test environment before attributing results to GA107. No game compatibility
or general Metal feature support is implied.
