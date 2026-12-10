#ifndef NVMTL_METAL_COMMAND_STREAM_H
#define NVMTL_METAL_COMMAND_STREAM_H

/*
 * Minimal Objective-C++/Objective-C Metal translator for the v1 typed stream.
 * Supports only FILL_BUFFER and COPY_BUFFER. It validates all IDs/ranges
 * before commit and returns a committed command buffer; caller owns waiting
 * and resource lifetime until completion.
 *
 * This is an experimental adapter slice, not a complete graphics driver.
 */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "nvmtl_command_stream.h"

NS_ASSUME_NONNULL_BEGIN

typedef id<MTLBuffer> _Nullable (*nvmtl_metal_buffer_resolver)(
    uint64_t resource_id, void * _Nullable context);

typedef NS_ENUM(NSInteger, nvmtl_metal_stream_status) {
    NVMTL_METAL_STREAM_OK = 0,
    NVMTL_METAL_STREAM_INVALID_ARGUMENT,
    NVMTL_METAL_STREAM_BAD_STREAM,
    NVMTL_METAL_STREAM_RESOURCE_NOT_FOUND,
    NVMTL_METAL_STREAM_BAD_RANGE,
    NVMTL_METAL_STREAM_UNSUPPORTED_ALIAS,
    NVMTL_METAL_STREAM_OUT_OF_MEMORY
};

/*
 * Encodes the complete stream into one blit command buffer and commits it.
 * The resolver must return live MTLBuffers. Keep those buffers alive until
 * the returned command buffer reaches a terminal status.
 */
static inline nvmtl_metal_stream_status
nvmtl_metal_submit_command_stream(
    id<MTLCommandQueue> queue,
    const void *stream_bytes,
    size_t stream_size,
    nvmtl_metal_buffer_resolver resolver,
    void * _Nullable resolver_context,
    id<MTLCommandBuffer> _Nullable __strong * _Nullable out_command_buffer)
{
    const uint8_t *bytes = (const uint8_t *)stream_bytes;
    size_t cursor = NVMTL_CMD_STREAM_HEADER_SIZE;
    uint32_t count, i;
    id<MTLCommandBuffer> command_buffer;
    id<MTLBlitCommandEncoder> encoder;

    if (out_command_buffer) *out_command_buffer = nil;
    if (!queue || !stream_bytes || !resolver || !out_command_buffer)
        return NVMTL_METAL_STREAM_INVALID_ARGUMENT;
    if (nvmtl_cmd_stream_validate(stream_bytes, stream_size) !=
        NVMTL_CMD_STREAM_VALID)
        return NVMTL_METAL_STREAM_BAD_STREAM;

    count = nvmtl_cmd_read_u32(bytes + 12);
    command_buffer = [queue commandBuffer];
    if (!command_buffer) return NVMTL_METAL_STREAM_OUT_OF_MEMORY;
    encoder = [command_buffer blitCommandEncoder];
    if (!encoder) return NVMTL_METAL_STREAM_OUT_OF_MEMORY;

    for (i = 0; i < count; ++i) {
        uint16_t op = nvmtl_cmd_read_u16(bytes + cursor);
        id<MTLBuffer> a = nil;
        uint64_t id_a = nvmtl_cmd_read_u64(bytes + cursor + 8);
        uint64_t off_a = nvmtl_cmd_read_u64(bytes + cursor + 16);
        uint64_t amount;

        a = resolver(id_a, resolver_context);
        if (!a) {
            [encoder endEncoding];
            return NVMTL_METAL_STREAM_RESOURCE_NOT_FOUND;
        }

        if (op == NVMTL_CMD_FILL_BUFFER) {
            uint32_t value = nvmtl_cmd_read_u32(bytes + cursor + 32);
            amount = nvmtl_cmd_read_u64(bytes + cursor + 24);
            if (a.device != queue.device || (off_a & 3u) != 0 ||
                (amount & 3u) != 0 ||
                off_a > (uint64_t)NSUIntegerMax ||
                amount > (uint64_t)NSUIntegerMax ||
                off_a > (uint64_t)a.length ||
                amount > (uint64_t)a.length - off_a) {
                [encoder endEncoding];
                return NVMTL_METAL_STREAM_BAD_RANGE;
            }
            [encoder fillBuffer:a
                          range:NSMakeRange((NSUInteger)off_a,
                                            (NSUInteger)amount)
                           value:(uint8_t)(value & 0xffu)];
        } else if (op == NVMTL_CMD_COPY_BUFFER) {
            uint64_t id_b = nvmtl_cmd_read_u64(bytes + cursor + 24);
            uint64_t off_b = nvmtl_cmd_read_u64(bytes + cursor + 32);
            id<MTLBuffer> b = resolver(id_b, resolver_context);
            amount = nvmtl_cmd_read_u64(bytes + cursor + 40);
            if (!b) {
                [encoder endEncoding];
                return NVMTL_METAL_STREAM_RESOURCE_NOT_FOUND;
            }
            if (a.device != queue.device || b.device != queue.device ||
                (off_a & 3u) != 0 || (off_b & 3u) != 0 ||
                (amount & 3u) != 0 ||
                off_a > (uint64_t)NSUIntegerMax ||
                off_b > (uint64_t)NSUIntegerMax ||
                amount > (uint64_t)NSUIntegerMax ||
                off_a > (uint64_t)a.length ||
                amount > (uint64_t)a.length - off_a ||
                off_b > (uint64_t)b.length ||
                amount > (uint64_t)b.length - off_b) {
                [encoder endEncoding];
                return NVMTL_METAL_STREAM_BAD_RANGE;
            }
            if (a == b && (off_a < off_b + amount) &&
                (off_b < off_a + amount)) {
                [encoder endEncoding];
                return NVMTL_METAL_STREAM_UNSUPPORTED_ALIAS;
            }
            [encoder copyFromBuffer:a
                       sourceOffset:(NSUInteger)off_a
                           toBuffer:b
                  destinationOffset:(NSUInteger)off_b
                               size:(NSUInteger)amount];
        } else {
            [encoder endEncoding];
            return NVMTL_METAL_STREAM_BAD_STREAM;
        }
        cursor += nvmtl_cmd_read_u32(bytes + cursor + 4);
    }

    [encoder endEncoding];
    [command_buffer commit];
    *out_command_buffer = command_buffer;
    return NVMTL_METAL_STREAM_OK;
}

NS_ASSUME_NONNULL_END
#endif
