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

        status = nvmtl_metal_encode_texture_upload(
            queue, source, 0, 16, image_bytes, texture, width, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_BAD_RANGE);
        assert(upload == nil);

        status = nvmtl_metal_encode_texture_upload(
            queue, source, 0, row_bytes, image_bytes - 1, texture, width, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_BAD_RANGE);
        assert(upload == nil);

        status = nvmtl_metal_encode_texture_upload(
            queue, source, 0, row_bytes, image_bytes, texture, width + 1, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_BAD_RANGE);
        assert(upload == nil);

        MTLTextureDescriptor *unsupported_descriptor =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                               width:width
                                                              height:height
                                                           mipmapped:NO];
        unsupported_descriptor.storageMode = MTLStorageModeShared;
        unsupported_descriptor.usage = MTLTextureUsageShaderRead;
        id<MTLTexture> unsupported_texture =
            [device newTextureWithDescriptor:unsupported_descriptor];
        assert(unsupported_texture != nil);
        status = nvmtl_metal_encode_texture_upload(
            queue, source, 0, row_bytes, image_bytes, unsupported_texture,
            width, height, &upload);
        assert(status == NVMTL_METAL_TEXTURE_UNSUPPORTED_FORMAT);
        assert(upload == nil);

        const char *msl =
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void sample_texture(texture2d<float, access::read> tex [[texture(0)]], device float4 *out [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
            " if (gid.x < tex.get_width() && gid.y < tex.get_height()) out[gid.y * tex.get_width() + gid.x] = tex.read(gid);\n"
            "}\n";
        NSError *shader_error = nil;
        id<MTLLibrary> library = [device newLibraryWithSource:[NSString stringWithUTF8String:msl] options:nil error:&shader_error];
        assert(library != nil);
        id<MTLFunction> sample_fn = [library newFunctionWithName:@"sample_texture"];
        assert(sample_fn != nil);
        id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:sample_fn error:&shader_error];
        assert(pipeline != nil);
        id<MTLBuffer> shader_output = [device newBufferWithLength:width * height * sizeof(float) * 4 options:MTLResourceStorageModeShared];
        assert(shader_output != nil);
        id<MTLCommandBuffer> compute = [queue commandBuffer];
        assert(compute != nil);
        id<MTLComputeCommandEncoder> compute_encoder = [compute computeCommandEncoder];
        assert(compute_encoder != nil);
        [compute_encoder setComputePipelineState:pipeline];
        [compute_encoder setTexture:texture atIndex:0];
        [compute_encoder setBuffer:shader_output offset:0 atIndex:0];
        [compute_encoder dispatchThreads:MTLSizeMake(width, height, 1) threadsPerThreadgroup:MTLSizeMake(4, 4, 1)];
        [compute_encoder endEncoding];
        [compute commit];
        [compute waitUntilCompleted];
        assert(compute.status == MTLCommandBufferStatusCompleted);
        assert(compute.error == nil);
        const float *shader_pixels = (const float *)shader_output.contents;
        for (NSUInteger y = 0; y < height; ++y) {
            for (NSUInteger x = 0; x < width; ++x) {
                NSUInteger p = (y * width + x) * 4;
                assert(shader_pixels[p + 0] > ((float)(x * 40 + 10) / 255.0f) - 0.005f);
                assert(shader_pixels[p + 0] < ((float)(x * 40 + 10) / 255.0f) + 0.005f);
                assert(shader_pixels[p + 1] > ((float)(y * 50 + 20) / 255.0f) - 0.005f);
                assert(shader_pixels[p + 1] < ((float)(y * 50 + 20) / 255.0f) + 0.005f);
                assert(shader_pixels[p + 2] > ((float)(x + y) / 255.0f) - 0.005f);
                assert(shader_pixels[p + 2] < ((float)(x + y) / 255.0f) + 0.005f);
                assert(shader_pixels[p + 3] > 0.995f);
            }
        }
        const char *sampler_msl =
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void sample_texture_with_sampler(texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]], device float4 *out [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
            " if (gid.x < tex.get_width() && gid.y < tex.get_height()) {\n"
            "  float2 uv = (float2(gid) + 0.5f) / float2(tex.get_width(), tex.get_height());\n"
            "  out[gid.y * tex.get_width() + gid.x] = tex.sample(smp, uv);\n"
            " }\n"
            "}\n";
        NSError *sampler_error = nil;
        id<MTLLibrary> sampler_library =
            [device newLibraryWithSource:[NSString stringWithUTF8String:sampler_msl]
                                 options:nil
                                   error:&sampler_error];
        assert(sampler_library != nil);
        id<MTLFunction> sampler_fn =
            [sampler_library newFunctionWithName:@"sample_texture_with_sampler"];
        assert(sampler_fn != nil);
        id<MTLComputePipelineState> sampler_pipeline =
            [device newComputePipelineStateWithFunction:sampler_fn error:&sampler_error];
        assert(sampler_pipeline != nil);
        MTLSamplerDescriptor *sampler_descriptor = [[MTLSamplerDescriptor alloc] init];
        sampler_descriptor.minFilter = MTLSamplerMinMagFilterNearest;
        sampler_descriptor.magFilter = MTLSamplerMinMagFilterNearest;
        sampler_descriptor.mipFilter = MTLSamplerMipFilterNotMipmapped;
        sampler_descriptor.sAddressMode = MTLSamplerAddressModeClampToEdge;
        sampler_descriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
        id<MTLSamplerState> sampler = [device newSamplerStateWithDescriptor:sampler_descriptor];
        assert(sampler != nil);
        id<MTLBuffer> sampler_output =
            [device newBufferWithLength:width * height * sizeof(float) * 4
                                options:MTLResourceStorageModeShared];
        assert(sampler_output != nil);
        id<MTLCommandBuffer> sampler_command = [queue commandBuffer];
        assert(sampler_command != nil);
        id<MTLComputeCommandEncoder> sampler_encoder = [sampler_command computeCommandEncoder];
        assert(sampler_encoder != nil);
        [sampler_encoder setComputePipelineState:sampler_pipeline];
        [sampler_encoder setTexture:texture atIndex:0];
        [sampler_encoder setSamplerState:sampler atIndex:0];
        [sampler_encoder setBuffer:sampler_output offset:0 atIndex:0];
        [sampler_encoder dispatchThreads:MTLSizeMake(width, height, 1)
                   threadsPerThreadgroup:MTLSizeMake(4, 4, 1)];
        [sampler_encoder endEncoding];
        [sampler_command commit];
        [sampler_command waitUntilCompleted];
        assert(sampler_command.status == MTLCommandBufferStatusCompleted);
        assert(sampler_command.error == nil);
        const float *sampled_pixels = (const float *)sampler_output.contents;
        for (NSUInteger y = 0; y < height; ++y) {
            for (NSUInteger x = 0; x < width; ++x) {
                NSUInteger p = (y * width + x) * 4;
                assert(sampled_pixels[p + 0] > ((float)(x * 40 + 10) / 255.0f) - 0.005f);
                assert(sampled_pixels[p + 0] < ((float)(x * 40 + 10) / 255.0f) + 0.005f);
                assert(sampled_pixels[p + 1] > ((float)(y * 50 + 20) / 255.0f) - 0.005f);
                assert(sampled_pixels[p + 1] < ((float)(y * 50 + 20) / 255.0f) + 0.005f);
                assert(sampled_pixels[p + 2] > ((float)(x + y) / 255.0f) - 0.005f);
                assert(sampled_pixels[p + 2] < ((float)(x + y) / 255.0f) + 0.005f);
                assert(sampled_pixels[p + 3] > 0.995f);
            }
        }
        const char *linear_msl =
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void sample_texture_linear(texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]], device float4 *out [[buffer(0)]], uint gid [[thread_position_in_grid]]) {\n"
            " if (gid == 0) out[0] = tex.sample(smp, float2(1.0f / float(tex.get_width()), 1.0f / float(tex.get_height())));\n"
            "}\n";
        NSError *linear_error = nil;
        id<MTLLibrary> linear_library =
            [device newLibraryWithSource:[NSString stringWithUTF8String:linear_msl]
                                 options:nil
                                   error:&linear_error];
        assert(linear_library != nil);
        id<MTLFunction> linear_fn = [linear_library newFunctionWithName:@"sample_texture_linear"];
        assert(linear_fn != nil);
        id<MTLComputePipelineState> linear_pipeline =
            [device newComputePipelineStateWithFunction:linear_fn error:&linear_error];
        assert(linear_pipeline != nil);
        MTLSamplerDescriptor *linear_descriptor = [[MTLSamplerDescriptor alloc] init];
        linear_descriptor.minFilter = MTLSamplerMinMagFilterLinear;
        linear_descriptor.magFilter = MTLSamplerMinMagFilterLinear;
        linear_descriptor.mipFilter = MTLSamplerMipFilterNotMipmapped;
        linear_descriptor.sAddressMode = MTLSamplerAddressModeClampToEdge;
        linear_descriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
        id<MTLSamplerState> linear_sampler = [device newSamplerStateWithDescriptor:linear_descriptor];
        assert(linear_sampler != nil);
        id<MTLBuffer> linear_output =
            [device newBufferWithLength:sizeof(float) * 4 options:MTLResourceStorageModeShared];
        assert(linear_output != nil);
        id<MTLCommandBuffer> linear_command = [queue commandBuffer];
        assert(linear_command != nil);
        id<MTLComputeCommandEncoder> linear_encoder = [linear_command computeCommandEncoder];
        assert(linear_encoder != nil);
        [linear_encoder setComputePipelineState:linear_pipeline];
        [linear_encoder setTexture:texture atIndex:0];
        [linear_encoder setSamplerState:linear_sampler atIndex:0];
        [linear_encoder setBuffer:linear_output offset:0 atIndex:0];
        [linear_encoder dispatchThreads:MTLSizeMake(1, 1, 1)
                   threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
        [linear_encoder endEncoding];
        [linear_command commit];
        [linear_command waitUntilCompleted];
        assert(linear_command.status == MTLCommandBufferStatusCompleted);
        assert(linear_command.error == nil);
        const float *linear_pixel = (const float *)linear_output.contents;
        const float expected_linear[4] = {30.0f / 255.0f, 45.0f / 255.0f, 1.0f / 255.0f, 1.0f};
        for (NSUInteger channel = 0; channel < 4; ++channel) {
            assert(linear_pixel[channel] > expected_linear[channel] - 0.005f);
            assert(linear_pixel[channel] < expected_linear[channel] + 0.005f);
        }
        const char *address_msl =
            "#include <metal_stdlib>\n"
            "using namespace metal;\n"
            "kernel void sample_address_mode(texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]], device float4 *out [[buffer(0)]], uint gid [[thread_position_in_grid]]) {\n"
            " if (gid == 0) out[0] = tex.sample(smp, float2(-0.125f, 0.125f));\n"
            "}\n";
        NSError *address_error = nil;
        id<MTLLibrary> address_library =
            [device newLibraryWithSource:[NSString stringWithUTF8String:address_msl]
                                 options:nil
                                   error:&address_error];
        assert(address_library != nil);
        id<MTLFunction> address_fn = [address_library newFunctionWithName:@"sample_address_mode"];
        assert(address_fn != nil);
        id<MTLComputePipelineState> address_pipeline =
            [device newComputePipelineStateWithFunction:address_fn error:&address_error];
        assert(address_pipeline != nil);
        id<MTLBuffer> address_output =
            [device newBufferWithLength:sizeof(float) * 4 options:MTLResourceStorageModeShared];
        assert(address_output != nil);
        MTLSamplerDescriptor *repeat_descriptor = [[MTLSamplerDescriptor alloc] init];
        repeat_descriptor.minFilter = MTLSamplerMinMagFilterNearest;
        repeat_descriptor.magFilter = MTLSamplerMinMagFilterNearest;
        repeat_descriptor.mipFilter = MTLSamplerMipFilterNotMipmapped;
        repeat_descriptor.sAddressMode = MTLSamplerAddressModeRepeat;
        repeat_descriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
        id<MTLSamplerState> repeat_sampler = [device newSamplerStateWithDescriptor:repeat_descriptor];
        assert(repeat_sampler != nil);
        id<MTLCommandBuffer> repeat_command = [queue commandBuffer];
        assert(repeat_command != nil);
        id<MTLComputeCommandEncoder> repeat_encoder = [repeat_command computeCommandEncoder];
        assert(repeat_encoder != nil);
        [repeat_encoder setComputePipelineState:address_pipeline];
        [repeat_encoder setTexture:texture atIndex:0];
        [repeat_encoder setSamplerState:repeat_sampler atIndex:0];
        [repeat_encoder setBuffer:address_output offset:0 atIndex:0];
        [repeat_encoder dispatchThreads:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
        [repeat_encoder endEncoding];
        [repeat_command commit];
        [repeat_command waitUntilCompleted];
        assert(repeat_command.status == MTLCommandBufferStatusCompleted);
        assert(repeat_command.error == nil);
        const float *repeat_pixel = (const float *)address_output.contents;
        assert(repeat_pixel[0] > (130.0f / 255.0f) - 0.005f);
        assert(repeat_pixel[0] < (130.0f / 255.0f) + 0.005f);
        assert(repeat_pixel[1] > (20.0f / 255.0f) - 0.005f);
        assert(repeat_pixel[1] < (20.0f / 255.0f) + 0.005f);
        assert(repeat_pixel[3] > 0.995f);

        MTLSamplerDescriptor *mirror_descriptor = [[MTLSamplerDescriptor alloc] init];
        mirror_descriptor.minFilter = MTLSamplerMinMagFilterNearest;
        mirror_descriptor.magFilter = MTLSamplerMinMagFilterNearest;
        mirror_descriptor.mipFilter = MTLSamplerMipFilterNotMipmapped;
        mirror_descriptor.sAddressMode = MTLSamplerAddressModeMirrorRepeat;
        mirror_descriptor.tAddressMode = MTLSamplerAddressModeClampToEdge;
        id<MTLSamplerState> mirror_sampler = [device newSamplerStateWithDescriptor:mirror_descriptor];
        assert(mirror_sampler != nil);
        id<MTLCommandBuffer> mirror_command = [queue commandBuffer];
        assert(mirror_command != nil);
        id<MTLComputeCommandEncoder> mirror_encoder = [mirror_command computeCommandEncoder];
        assert(mirror_encoder != nil);
        [mirror_encoder setComputePipelineState:address_pipeline];
        [mirror_encoder setTexture:texture atIndex:0];
        [mirror_encoder setSamplerState:mirror_sampler atIndex:0];
        [mirror_encoder setBuffer:address_output offset:0 atIndex:0];
        [mirror_encoder dispatchThreads:MTLSizeMake(1, 1, 1) threadsPerThreadgroup:MTLSizeMake(1, 1, 1)];
        [mirror_encoder endEncoding];
        [mirror_command commit];
        [mirror_command waitUntilCompleted];
        assert(mirror_command.status == MTLCommandBufferStatusCompleted);
        assert(mirror_command.error == nil);
        const float *mirror_pixel = (const float *)address_output.contents;
        assert(mirror_pixel[0] > (10.0f / 255.0f) - 0.005f);
        assert(mirror_pixel[0] < (10.0f / 255.0f) + 0.005f);
        assert(mirror_pixel[1] > (20.0f / 255.0f) - 0.005f);
        assert(mirror_pixel[1] < (20.0f / 255.0f) + 0.005f);
        assert(mirror_pixel[3] > 0.995f);
        puts("metal texture upload: PASS (RGBA8 upload, blit readback, compute read, nearest and bilinear sampling, repeat and mirror addressing, pixel verification, invalid pitch/dimension/format rejection)");
    }
    return 0;
}
