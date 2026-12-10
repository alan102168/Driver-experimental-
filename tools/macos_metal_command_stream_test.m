#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "nvmtl_metal_command_stream.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct test_resources {
    id<MTLBuffer> a;
    id<MTLBuffer> b;
} test_resources;

static id<MTLBuffer> resolve_buffer(uint64_t id, void *context)
{
    test_resources *resources = (test_resources *)context;
    if (id == 11) return resources->a;
    if (id == 22) return resources->b;
    return nil;
}

static void put16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8);
}
static void put32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8);
    p[2] = (uint8_t)(v >> 16); p[3] = (uint8_t)(v >> 24);
}
static void put64(uint8_t *p, uint64_t v)
{
    put32(p, (uint32_t)v); put32(p + 4, (uint32_t)(v >> 32));
}

static void make_stream(uint8_t bytes[112])
{
    memset(bytes, 0, 112);
    put32(bytes, NVMTL_CMD_STREAM_MAGIC);
    put16(bytes + 4, NVMTL_CMD_STREAM_VERSION);
    put16(bytes + 6, NVMTL_CMD_STREAM_HEADER_SIZE);
    put32(bytes + 8, 112);
    put32(bytes + 12, 2);

    /* Fill A[8..24) with byte 0x5a. */
    put16(bytes + 24, NVMTL_CMD_FILL_BUFFER);
    put32(bytes + 28, NVMTL_CMD_FILL_BUFFER_SIZE);
    put64(bytes + 32, 11);
    put64(bytes + 40, 8);
    put64(bytes + 48, 16);
    put32(bytes + 56, 0x5a);

    /* Copy A[8..24) to B[16..32). */
    put16(bytes + 64, NVMTL_CMD_COPY_BUFFER);
    put32(bytes + 68, NVMTL_CMD_COPY_BUFFER_SIZE);
    put64(bytes + 72, 11);
    put64(bytes + 80, 8);
    put64(bytes + 88, 22);
    put64(bytes + 96, 16);
    put64(bytes + 104, 16);
}

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            puts("metal command stream: SKIP (no Metal device)");
            return 0;
        }
        printf("Metal device: %s\n", device.name.UTF8String);
        id<MTLCommandQueue> queue = [device newCommandQueue];
        assert(queue != nil);

        test_resources resources;
        resources.a = [device newBufferWithLength:64
                                          options:MTLResourceStorageModeShared];
        resources.b = [device newBufferWithLength:64
                                          options:MTLResourceStorageModeShared];
        assert(resources.a && resources.b);
        memset(resources.a.contents, 0, 64);
        memset(resources.b.contents, 0, 64);

        uint8_t stream[112];
        make_stream(stream);
        id<MTLCommandBuffer> command_buffer = nil;
        nvmtl_metal_stream_status status = nvmtl_metal_submit_command_stream(
            queue, stream, sizeof(stream), resolve_buffer, &resources,
            &command_buffer);
        assert(status == NVMTL_METAL_STREAM_OK);
        assert(command_buffer != nil);
        [command_buffer waitUntilCompleted];
        assert(command_buffer.status == MTLCommandBufferStatusCompleted);
        assert(command_buffer.error == nil);

        const uint8_t *a = (const uint8_t *)resources.a.contents;
        const uint8_t *b = (const uint8_t *)resources.b.contents;
        for (size_t i = 8; i < 24; ++i) {
            assert(a[i] == 0x5a);
            assert(b[i + 8] == 0x5a);
        }
        assert(b[15] == 0 && b[32] == 0);

        /* Invalid framing is rejected without returning a command buffer. */
        stream[0] ^= 0xff;
        command_buffer = nil;
        status = nvmtl_metal_submit_command_stream(
            queue, stream, sizeof(stream), resolve_buffer, &resources,
            &command_buffer);
        assert(status == NVMTL_METAL_STREAM_BAD_STREAM);
        assert(command_buffer == nil);

        /* A validly framed but unaligned Metal fill must not be committed. */
        make_stream(stream);
        put64(stream + 40, 9);
        command_buffer = nil;
        status = nvmtl_metal_submit_command_stream(
            queue, stream, sizeof(stream), resolve_buffer, &resources,
            &command_buffer);
        assert(status == NVMTL_METAL_STREAM_BAD_RANGE);
        assert(command_buffer == nil);

        puts("metal command stream: PASS (fill, copy, completion, readback, malformed and alignment rejection)");
    }
    return 0;
}
