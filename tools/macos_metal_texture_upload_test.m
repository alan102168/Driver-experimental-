#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include "nvmtl_metal_texture_upload.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            puts("metal texture upload: SKIP (no Metal device)");
            return 0;
        }
        printf("Metal device: %s\n", device.name.UTF8String);
        id<MTLCommandQueue> queue = [device newCommandQueue];
        assert(queue != nil);

        const NSUInteger width = 4, height = 4, row_bytes = 256;
        const NSUInteger image_bytes = row_bytes * height;
        id<MTLBuffer> source = [device newBufferWithLength:image_bytes
                                                  options:MTLResourceStorageModeShared];
        id<MTLBuffer> readback = [device newBufferWithLength:image_bytes
                                                    options:MTLResourceStorageModeShared];
        assert(source && readback);
        memset(source.contents, 0, image_bytes);
        memset(readback.contents, 0, image_bytes);

        uint8_t *pixels = (uint8_t *)source.contents;
        for (NSUInteger y = 0; y < height; ++y) {
            for (NSUInteger x = 0; x < width; ++x) {
                NSUInteger p = y * row_bytes + x * 4;
                pixels[p + 0] = (uint8_t)(x * 40 + 10);
                pixels[p + 1] = (uint8_t)(y * 50 + 20);
                pixels[p + 2] = (uint8_t)(x + y);
                pixels[p + 3] = 255;
            }
        }

        MTLTextureDescriptor *descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                               width:width
                                                              height:height
                                                           mipmapped:NO];
        descriptor.storageMode = MTLStorageModeShared;
        descriptor.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> texture = [device newTextureWithDescriptor:descriptor];
        assert(texture != nil);

        id<MTLCommandBuffer> upload = nil;
        nvmtl_metal_texture_status status = nvmtl_metal_encode_texture_upload(
            queue, source, 0, row_bytes, image_bytes, texture, width, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_OK);
        assert(upload != nil);
        [upload waitUntilCompleted];
        assert(upload.status == MTLCommandBufferStatusCompleted);
        assert(upload.error == nil);

        id<MTLCommandBuffer> download = [queue commandBuffer];
        assert(download != nil);
        id<MTLBlitCommandEncoder> blit = [download blitCommandEncoder];
        assert(blit != nil);
        [blit copyFromTexture:texture
                  sourceSlice:0
                  sourceLevel:0
                 sourceOrigin:MTLOriginMake(0, 0, 0)
                   sourceSize:MTLSizeMake(width, height, 1)
                     toBuffer:readback
            destinationOffset:0
       destinationBytesPerRow:row_bytes
     destinationBytesPerImage:image_bytes];
        [blit endEncoding];
        [download commit];
        [download waitUntilCompleted];
        assert(download.status == MTLCommandBufferStatusCompleted);
        assert(download.error == nil);

        const uint8_t *result = (const uint8_t *)readback.contents;
        for (NSUInteger y = 0; y < height; ++y) {
            for (NSUInteger x = 0; x < width; ++x) {
                NSUInteger p = y * row_bytes + x * 4;
                assert(result[p + 0] == (uint8_t)(x * 40 + 10));
                assert(result[p + 1] == (uint8_t)(y * 50 + 20));
                assert(result[p + 2] == (uint8_t)(x + y));
                assert(result[p + 3] == 255);
            }
        }

        upload = nil;
        status = nvmtl_metal_encode_texture_upload(
            queue, source, 1, row_bytes, image_bytes, texture, width, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_BAD_RANGE);
        assert(upload == nil);

        puts("metal texture upload: PASS (RGBA8 upload, blit readback, pixel verification, bad-range rejection)");
    }
    return 0;
}
