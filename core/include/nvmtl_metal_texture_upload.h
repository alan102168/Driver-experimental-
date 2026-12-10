#ifndef NVMTL_METAL_TEXTURE_UPLOAD_H
#define NVMTL_METAL_TEXTURE_UPLOAD_H

/*
 * Experimental RGBA8 2D texture upload through a Metal blit command buffer.
 * The caller owns source_buffer and must keep it alive until completion.
 */
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, nvmtl_metal_texture_status) {
    NVMTL_METAL_TEXTURE_OK = 0,
    NVMTL_METAL_TEXTURE_INVALID_ARGUMENT,
    NVMTL_METAL_TEXTURE_UNSUPPORTED_FORMAT,
    NVMTL_METAL_TEXTURE_BAD_RANGE,
    NVMTL_METAL_TEXTURE_OUT_OF_MEMORY
};

static inline nvmtl_metal_texture_status
nvmtl_metal_encode_texture_upload(
    id<MTLCommandQueue> queue,
    id<MTLBuffer> source_buffer,
    NSUInteger source_offset,
    NSUInteger source_bytes_per_row,
    NSUInteger source_bytes_per_image,
    id<MTLTexture> destination,
    NSUInteger width,
    NSUInteger height,
    id<MTLCommandBuffer> _Nullable __strong * _Nullable out_command_buffer)
{
    id<MTLCommandBuffer> command_buffer;
    id<MTLBlitCommandEncoder> encoder;
    NSUInteger row_bytes, required_bytes;

    if (out_command_buffer) *out_command_buffer = nil;
    if (!queue || !source_buffer || !destination || !out_command_buffer ||
        width == 0 || height == 0)
        return NVMTL_METAL_TEXTURE_INVALID_ARGUMENT;

    if (source_buffer.device != queue.device ||
        destination.device != queue.device)
        return NVMTL_METAL_TEXTURE_INVALID_ARGUMENT;

    if (destination.textureType != MTLTextureType2D ||
        destination.pixelFormat != MTLPixelFormatRGBA8Unorm ||
        destination.sampleCount != 1)
        return NVMTL_METAL_TEXTURE_UNSUPPORTED_FORMAT;

    if (width > destination.width || height > destination.height ||
        width > NSUIntegerMax / 4)
        return NVMTL_METAL_TEXTURE_BAD_RANGE;

    row_bytes = width * 4;
    if (source_bytes_per_row < row_bytes ||
        (source_bytes_per_row & 255u) != 0 ||
        height > NSUIntegerMax / source_bytes_per_row)
        return NVMTL_METAL_TEXTURE_BAD_RANGE;

    required_bytes = source_bytes_per_row * height;
    if (source_bytes_per_image < required_bytes ||
        source_offset > source_buffer.length ||
        required_bytes > source_buffer.length - source_offset)
        return NVMTL_METAL_TEXTURE_BAD_RANGE;

    command_buffer = [queue commandBuffer];
    if (!command_buffer) return NVMTL_METAL_TEXTURE_OUT_OF_MEMORY;
    encoder = [command_buffer blitCommandEncoder];
    if (!encoder) return NVMTL_METAL_TEXTURE_OUT_OF_MEMORY;

    [encoder copyFromBuffer:source_buffer
               sourceOffset:source_offset
          sourceBytesPerRow:source_bytes_per_row
        sourceBytesPerImage:source_bytes_per_image
                 sourceSize:MTLSizeMake(width, height, 1)
                  toTexture:destination
           destinationSlice:0
           destinationLevel:0
          destinationOrigin:MTLOriginMake(0, 0, 0)];
    [encoder endEncoding];
    [command_buffer commit];
    *out_command_buffer = command_buffer;
    return NVMTL_METAL_TEXTURE_OK;
}

NS_ASSUME_NONNULL_END
#endif
