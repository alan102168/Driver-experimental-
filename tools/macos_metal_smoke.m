#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>

static BOOL run_smoke(id<MTLDevice> device)
{
    NSError *error = nil;
    const NSUInteger count = 256;
    const NSUInteger bytes = count * sizeof(uint32_t);
    uint32_t input[count];

    for (NSUInteger i = 0; i < count; ++i)
        input[i] = (uint32_t)i;

    id<MTLCommandQueue> queue = [device newCommandQueue];
    if (!queue) {
        fprintf(stderr, "FAIL %s: command queue unavailable\n",
                device.name.UTF8String);
        return NO;
    }

    id<MTLBuffer> inBuffer =
        [device newBufferWithBytes:input length:bytes
                           options:MTLResourceStorageModeShared];
    id<MTLBuffer> outBuffer =
        [device newBufferWithLength:bytes
                            options:MTLResourceStorageModeShared];
    if (!inBuffer || !outBuffer) {
        fprintf(stderr, "FAIL %s: buffer allocation failed\n",
                device.name.UTF8String);
        return NO;
    }

    NSString *source =
        @"#include <metal_stdlib>\n"
         "using namespace metal;\n"
         "kernel void nvmtl_smoke(const device uint *src [[buffer(0)]],"
         " device uint *dst [[buffer(1)]],"
         " uint gid [[thread_position_in_grid]]) {"
         " dst[gid] = src[gid] * 3u + 7u; }";

    id<MTLLibrary> library =
        [device newLibraryWithSource:source options:nil error:&error];
    if (!library) {
        fprintf(stderr, "FAIL %s: Metal shader compile: %s\n",
                device.name.UTF8String, error.localizedDescription.UTF8String);
        return NO;
    }

    id<MTLFunction> function = [library newFunctionWithName:@"nvmtl_smoke"];
    id<MTLComputePipelineState> pipeline =
        [device newComputePipelineStateWithFunction:function error:&error];
    if (!pipeline) {
        fprintf(stderr, "FAIL %s: pipeline creation: %s\n",
                device.name.UTF8String, error.localizedDescription.UTF8String);
        return NO;
    }

    id<MTLCommandBuffer> command = [queue commandBuffer];
    id<MTLComputeCommandEncoder> encoder = [command computeCommandEncoder];
    if (!command || !encoder) {
        fprintf(stderr, "FAIL %s: command encoder unavailable\n",
                device.name.UTF8String);
        return NO;
    }

    [encoder setComputePipelineState:pipeline];
    [encoder setBuffer:inBuffer offset:0 atIndex:0];
    [encoder setBuffer:outBuffer offset:0 atIndex:1];
    [encoder dispatchThreadgroups:MTLSizeMake(count / 64, 1, 1)
            threadsPerThreadgroup:MTLSizeMake(64, 1, 1)];
    [encoder endEncoding];
    [command commit];
    [command waitUntilCompleted];

    if (command.status != MTLCommandBufferStatusCompleted) {
        fprintf(stderr, "FAIL %s: command status=%lu, error=%s\n",
                device.name.UTF8String, (unsigned long)command.status,
                command.error.localizedDescription.UTF8String ?: "none");
        return NO;
    }

    const uint32_t *output = (const uint32_t *)outBuffer.contents;
    for (NSUInteger i = 0; i < count; ++i) {
        uint32_t expected = (uint32_t)i * 3u + 7u;
        if (output[i] != expected) {
            fprintf(stderr, "FAIL %s: output[%lu]=%u expected=%u\n",
                    device.name.UTF8String, (unsigned long)i,
                    output[i], expected);
            return NO;
        }
    }

    printf("PASS Metal compute: %s (%lu values verified)\n",
           device.name.UTF8String, (unsigned long)count);
    return YES;
}

int main(void)
{
    @autoreleasepool {
        NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
        if (devices.count == 0) {
            fprintf(stderr, "FAIL: macOS reports no Metal devices\n");
            return 2;
        }

        printf("Metal devices detected: %lu\n", (unsigned long)devices.count);
        BOOL allPassed = YES;
        for (id<MTLDevice> device in devices) {
            printf("Device: %s | low-power=%s | removable=%s\n",
                   device.name.UTF8String,
                   device.isLowPower ? "yes" : "no",
                   device.isRemovable ? "yes" : "no");
            if (!run_smoke(device))
                allPassed = NO;
        }
        return allPassed ? 0 : 1;
    }
}
