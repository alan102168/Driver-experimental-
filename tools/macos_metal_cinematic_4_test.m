#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach_time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static void fail(NSString *s) {
    fprintf(stderr, "FAIL CINEMATIC 4: %s\n", s.UTF8String);
    exit(1);
}
static double seconds(void) {
    static mach_timebase_info_data_t info;
    if (info.denom == 0) mach_timebase_info(&info);
    return (double)mach_absolute_time() * (double)info.numer / (double)info.denom / 1e9;
}
static void renderFrame(id<MTLDevice> gpu, id<MTLCommandQueue> queue,
                        id<MTLRenderPipelineState> pipe, id<MTLTexture> target,
                        uint32_t frame) {
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    if (!cb) fail(@"nao foi possivel criar command buffer");
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = target;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0.02, 0.03, 0.05, 1.0);
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
    if (!enc) fail(@"nao foi possivel criar render encoder");
    [enc setRenderPipelineState:pipe];
    [enc setFragmentBytes:&frame length:sizeof(frame) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    if (cb.status != MTLCommandBufferStatusCompleted)
        fail([NSString stringWithFormat:@"erro de execucao Metal: %@", cb.error]);
}
int main(void) {
    @autoreleasepool {
        id<MTLDevice> gpu = nil;
        for (id<MTLDevice> d in MTLCopyAllDevices())
            if ([d.name containsString:@"RTX 3050"]) { gpu = d; break; }
        if (!gpu) fail(@"RTX 3050 nao encontrada entre os dispositivos Metal");
        id<MTLCommandQueue> queue = [gpu newCommandQueue];
        if (!queue) fail(@"command queue indisponivel");
        printf("GPU: %s\n", gpu.name.UTF8String);

        const char *msl =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "struct VOut { float4 position [[position]]; float2 uv; };\n"
        "vertex VOut bench_vs(uint id [[vertex_id]]) {"
        "float2 p[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};"
        "VOut o;o.position=float4(p[id],0,1);o.uv=(p[id]+1.0)*0.5;return o;}\n"
        "fragment float4 bench_fs(VOut in [[stage_in]], constant uint &frame [[buffer(0)]]) {"
        "float2 uv=in.uv;float t=float(frame)*0.013;"
        "float3 c=float3(0.08,0.12,0.18);"
        "for(uint i=0;i<24;i++){float fi=float(i);"
        "float2 q=uv*2.0-1.0;"
        "q=float2(q.x*cos(t+fi*0.07)-q.y*sin(t+fi*0.07),"
        "q.x*sin(t+fi*0.07)+q.y*cos(t+fi*0.07));"
        "float d=length(q)-0.22-fi*0.006;"
        "float glow=0.012/(abs(d)+0.012);"
        "c+=float3(0.18+fi*0.006,0.35,0.62)*glow*0.035;"
        "uv+=float2(sin(q.y*5.0+t),cos(q.x*5.0-t))*0.0015;}"
        "float vignette=clamp(1.0-0.45*length(in.uv-0.5),0.3,1.0);"
        "c=1.0-exp(-c*2.0);return float4(c*vignette,1.0);}\n";

        NSError *err = nil;
        id<MTLLibrary> lib = [gpu newLibraryWithSource:[NSString stringWithUTF8String:msl]
                                               options:nil error:&err];
        if (!lib) fail([NSString stringWithFormat:@"compilacao MSL: %@", err]);
        id<MTLFunction> vs = [lib newFunctionWithName:@"bench_vs"];
        id<MTLFunction> fs = [lib newFunctionWithName:@"bench_fs"];
        if (!vs || !fs) fail(@"funcoes do shader nao encontradas");
        MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
        pd.vertexFunction = vs;
        pd.fragmentFunction = fs;
        pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> pipe = [gpu newRenderPipelineStateWithDescriptor:pd error:&err];
        if (!pipe) fail([NSString stringWithFormat:@"pipeline: %@", err]);

        const uint32_t widths[] = {640, 1280, 1920, 2560, 3840};
        const uint32_t heights[] = {360, 720, 1080, 1440, 2160};
        const uint32_t resolutionCount = 5;
        const uint32_t warmup = 10, frames = 60;
        printf("Benchmark offscreen: shader procedural + 24 iteracoes por pixel\n");
        printf("Resolucao: 360p | 720p | 1080p | 1440p (2K) | 2160p (4K)\n");
        printf("Aquecimento: %u frames | Medicao: %u frames por resolucao\n", warmup, frames);
        printf("Tempo medido inclui envio e espera da GPU; nao equivale a FPS de jogos.\n");

        for (uint32_t r = 0; r < resolutionCount; r++) {
            uint32_t w = widths[r], h = heights[r];
            MTLTextureDescriptor *td =
                [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                    width:w height:h mipmapped:NO];
            td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
            td.storageMode = MTLStorageModeShared;
            id<MTLTexture> target = [gpu newTextureWithDescriptor:td];
            if (!target) fail([NSString stringWithFormat:@"textura %ux%u indisponivel", w, h]);

            for (uint32_t i = 0; i < warmup; i++)
                renderFrame(gpu, queue, pipe, target, i);
            double samples[60], totalStart = seconds();
            for (uint32_t i = 0; i < frames; i++) {
                double start = seconds();
                renderFrame(gpu, queue, pipe, target, warmup + i);
                samples[i] = (seconds() - start) * 1000.0;
            }
            double total = seconds() - totalStart;
            double sum = 0.0, min = samples[0], max = samples[0];
            for (uint32_t i = 0; i < frames; i++) {
                sum += samples[i];
                if (samples[i] < min) min = samples[i];
                if (samples[i] > max) max = samples[i];
            }
            uint8_t pixel[4] = {0};
            [target getBytes:pixel bytesPerRow:(NSUInteger)w * 4
                  fromRegion:MTLRegionMake2D(w/2, h/2, 1, 1) mipmapLevel:0];
            if (pixel[0] == 0 && pixel[1] == 0 && pixel[2] == 0)
                fail([NSString stringWithFormat:@"saida central preta em %ux%u", w, h]);
            printf("\n%ux%u | frames: %u | media: %.3f ms/frame | FPS medio: %.2f\n",
                   w, h, frames, (sum / frames), (double)frames / total);
            printf("  menor: %.3f ms | maior: %.3f ms | tempo total: %.3f s\n",
                   min, max, total);
            printf("  pixel central RGBA: %u,%u,%u,%u\n",
                   pixel[0], pixel[1], pixel[2], pixel[3]);
        }
        printf("\nPASS CINEMATIC 4: benchmark concluido nas cinco resolucoes.\n");
        return 0;
    }
}
