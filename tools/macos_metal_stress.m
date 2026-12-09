#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static uint32_t result_for(uint32_t x, uint32_t seed) {
    return (x ^ seed) * 1664525u + 1013904223u;
}

static BOOL run_test(id<MTLDevice> device, uint64_t seconds) {
    NSError *error = nil;
    id<MTLCommandQueue> queue = [device newCommandQueue];
    if (!queue) { fprintf(stderr, "FAIL: command queue indisponivel\n"); return NO; }

    NSString *src =
      @"#include <metal_stdlib>\nusing namespace metal;\n"
       "kernel void stress(const device uint *a [[buffer(0)]], device uint *b [[buffer(1)]], constant uint &s [[buffer(2)]], uint gid [[thread_position_in_grid]]) { b[gid] = (a[gid] ^ s) * 1664525u + 1013904223u; }";
    id<MTLLibrary> lib = [device newLibraryWithSource:src options:nil error:&error];
    if (!lib) { fprintf(stderr, "FAIL shader: %s\n", error.localizedDescription.UTF8String); return NO; }
    id<MTLFunction> fn = [lib newFunctionWithName:@"stress"];
    id<MTLComputePipelineState> pipe = [device newComputePipelineStateWithFunction:fn error:&error];
    if (!pipe) { fprintf(stderr, "FAIL pipeline: %s\n", error.localizedDescription.UTF8String); return NO; }

    const NSUInteger maxCount = 256u * 1024u;
    const NSUInteger bytes = maxCount * sizeof(uint32_t);
    id<MTLBuffer> inBuf = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> outBuf = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    uint32_t *host = (uint32_t *)malloc(bytes);
    if (!inBuf || !outBuf || !host) { free(host); fprintf(stderr, "FAIL alocacao de memoria\n"); return NO; }

    const NSUInteger counts[] = { 16u * 1024u, 64u * 1024u, 256u * 1024u };
    const double start = [NSDate timeIntervalSinceReferenceDate];
    double report = start;
    uint64_t iterations = 0, checked = 0;
    BOOL ok = YES;
    printf("GPU: %s | duracao: %llu segundos\n", device.name.UTF8String, (unsigned long long)seconds);
    fflush(stdout);

    while ([NSDate timeIntervalSinceReferenceDate] - start < (double)seconds) {
      @autoreleasepool {
        NSUInteger count = counts[iterations % 3u];
        uint32_t seed = (uint32_t)(iterations * 2654435761u + 0x9e3779b9u);
        for (NSUInteger i = 0; i < count; ++i) host[i] = (uint32_t)i ^ seed;
        memcpy(inBuf.contents, host, count * sizeof(uint32_t));

        id<MTLCommandBuffer> cmd = [queue commandBuffer];
        id<MTLComputeCommandEncoder> enc = cmd ? [cmd computeCommandEncoder] : nil;
        if (!cmd || !enc) { fprintf(stderr, "FAIL criando comando/encoder\n"); ok = NO; break; }
        [enc setComputePipelineState:pipe];
        [enc setBuffer:inBuf offset:0 atIndex:0];
        [enc setBuffer:outBuf offset:0 atIndex:1];
        [enc setBytes:&seed length:sizeof(seed) atIndex:2];
        [enc dispatchThreadgroups:MTLSizeMake(count / 256u, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
        [enc endEncoding];
        [cmd commit];
        [cmd waitUntilCompleted];
        if (cmd.status != MTLCommandBufferStatusCompleted) {
          fprintf(stderr, "FAIL command status=%lu error=%s\n", (unsigned long)cmd.status, cmd.error.localizedDescription.UTF8String ?: "n/a");
          ok = NO; break;
        }

        const uint32_t *out = (const uint32_t *)outBuf.contents;
        for (NSUInteger i = 0; i < count; ++i) {
          uint32_t expected = result_for(host[i], seed);
          if (out[i] != expected) {
            fprintf(stderr, "FAIL iter=%llu index=%lu got=%u expected=%u\n", (unsigned long long)iterations, (unsigned long)i, out[i], expected);
            ok = NO; break;
          }
        }
        if (!ok) break;
        ++iterations; checked += count;
        usleep(10000);
        double now = [NSDate timeIntervalSinceReferenceDate];
        if (now - report >= 30.0) {
          printf("PROGRESSO: %.0f s | envios=%llu | valores verificados=%llu\n", now - start, (unsigned long long)iterations, (unsigned long long)checked);
          fflush(stdout); report = now;
        }
      }
    }

    double elapsed = [NSDate timeIntervalSinceReferenceDate] - start;
    free(host);
    if (ok) printf("PASS: %.0f s | envios=%llu | valores verificados=%llu\n", elapsed, (unsigned long long)iterations, (unsigned long long)checked);
    return ok;
}

int main(void) {
  @autoreleasepool {
    uint64_t seconds = 10800u;
    const char *env = getenv("NVMTL_STRESS_SECONDS");
    if (env && *env) {
      char *end = NULL; unsigned long long n = strtoull(env, &end, 10);
      if (!end || *end || n < 1u || n > 86400u) {
        fprintf(stderr, "NVMTL_STRESS_SECONDS deve ser de 1 a 86400\n"); return 2;
      }
      seconds = (uint64_t)n;
    }
    const char *filterEnv = getenv("NVMTL_STRESS_DEVICE");
    NSString *filter = filterEnv && *filterEnv ? [NSString stringWithUTF8String:filterEnv] : @"RTX 3050";
    NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
    for (id<MTLDevice> d in devices) {
      if ([d.name localizedCaseInsensitiveContainsString:filter])
        return run_test(d, seconds) ? 0 : 1;
    }
    fprintf(stderr, "FAIL: GPU '%s' nao encontrada. Dispositivos Metal:\n", filter.UTF8String);
    for (id<MTLDevice> d in devices) fprintf(stderr, " - %s\n", d.name.UTF8String);
    return 2;
  }
}
