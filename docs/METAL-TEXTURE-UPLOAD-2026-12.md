# Metal RGBA8 texture upload prototype

This experiment adds a narrow 2D texture upload path using a Metal blit encoder.
It currently accepts only single-sample `MTLPixelFormatRGBA8Unorm` 2D textures.
The source is a caller-owned `MTLBuffer`; the caller must keep it alive until
the returned command buffer completes.

The adapter validates device ownership, texture dimensions, row/image pitches,
source-buffer bounds, and the supported texture format before committing.

## Run on macOS

```bash
bash tools/run_macos_metal_texture_upload_test.sh
```

The test uploads a 4x4 RGBA8 pattern, copies the texture back to a shared buffer,
and verifies every pixel. It then runs a Metal compute shader that reads the uploaded texture and checks the returned RGBA values. A second compute kernel uses a normalized Metal sampler with nearest filtering and clamp-to-edge addressing, then verifies the sampled texels. A third kernel checks bilinear filtering at the midpoint of four texels against the expected RGBA average. Additional samples verify repeat and mirrored-repeat addressing for out-of-range normalized coordinates. The test also checks rejection of an invalid source offset, undersized and unaligned row pitches, undersized image pitch, oversized dimensions, and an unsupported BGRA8 destination format.

## Scope

This is a texture transfer primitive, not a complete texture resource manager
or graphics driver. It does not implement texture allocation policy, mipmaps,
compressed formats, mip-level selection, render pipelines, synchronization between
queues, presentation, or game compatibility. Confirm the printed Metal device
name before attributing a result to a particular GPU.
