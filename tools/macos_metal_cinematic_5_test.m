#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach_time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { uint32_t frame; uint32_t layer; } Params;

static void fail(NSString *s) {
    fprintf(stderr, "FAIL CINEMATIC 5: %s\n", s.UTF8String);
    exit(1);
}
static double nowSeconds(void) {
    static mach_timebase_info_data_t info;
    if (!info.denom) mach_timebase_info(&info);
    return (double)mach_absolute_time() * (double)info.numer / (double)info.denom / 1e9;
}
static void renderFrame(id<MTLCommandQueue> queue, id<MTLRenderPipelineState> pipe,
                        id<MTLTexture> target, uint32_t frame) {
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    if (!cb) fail(@"nao foi possivel criar command buffer");
    MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
    rp.colorAttachments[0].texture = target;
    rp.colorAttachments[0].loadAction = MTLLoadActionClear;
    rp.colorAttachments[0].storeAction = MTLStoreActionStore;
    rp.colorAttachments[0].clearColor = MTLClearColorMake(0.01, 0.015, 0.025, 1.0);
    id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
    if (!enc) fail(@"nao foi possivel criar render encoder");
    [enc setRenderPipelineState:pipe];
    for (uint32_t layer = 0; layer < 2; layer++) {
        Params p = { frame, layer };
        [enc setFragmentBytes:&p length:sizeof(p) atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    }
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    if (cb.status != MTLCommandBufferStatusCompleted)
        fail([NSString stringWithFormat:@"erro Metal: %@", cb.error]);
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
        "struct O{float4 pos [[position]];float2 uv;};\n"
        "struct P{uint frame;uint layer;};\n"
        "vertex O heavy_vs(uint id [[vertex_id]]){float2 p[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};O o;o.pos=float4(p[id],0,1);o.uv=(p[id]+1.0)*0.5;return o;}\n"
        "fragment float4 heavy_fs(O in [[stage_in]],constant P& p [[buffer(0)]]){"
        "float2 uv=in.uv*2.0-1.0;float t=float(p.frame)*0.017+float(p.layer)*0.31;"
        "float2 c=uv*float2(1.55,1.15)+float2(-0.21,0.13)+float2(sin(t),cos(t))*0.025;"
        "float2 z=uv*0.72;float acc=0.0;float glow=0.0;"
        "for(uint i=0;i<64;i++){"
        "float x=z.x*z.x-z.y*z.y+c.x;float y=2.0*z.x*z.y+c.y;z=float2(x,y);"
        "float r=max(dot(z,z),0.00001);float inv=rsqrt(r);"
        "acc+=sin(r*1.7+float(i)*0.11)*cos((z.x-z.y)*2.3)*inv;"
        "glow+=exp(-abs(r-0.72)*3.5)/(1.0+float(i)*0.035);"
        "z=float2(z.x*cos(0.035)-z.y*sin(0.035),z.x*sin(0.035)+z.y*cos(0.035));"
        "z=clamp(z,float2(-3.0),float2(3.0));}"
        "float v=abs(acc)*0.0035+glow*0.018;"
        "float3 col=float3(0.12+v*0.7,0.18+v*0.9,0.28+v*1.4);"
        "float vign=clamp(1.0-length(uv)*0.32,0.25,1.0);"
        "col=1.0-exp(-col*(1.4+float(p.layer)*0.35));"
        "return float4(col*vign,1.0);}\n";

        NSError *err = nil;
        id<MTLLibrary> lib = [gpu newLibraryWithSource:[NSString stringWithUTF8String:msl] options:nil error:&err];
        if (!lib) fail([NSString stringWithFormat:@"compilacao MSL: %@", err]);
        id<MTLFunction> vs = [lib newFunctionWithName:@"heavy_vs"];
        id<MTLFunction> fs = [lib newFunctionWithName:@"heavy_fs"];
        if (!vs || !fs) fail(@"funcoes do shader nao encontradas");
        MTLRenderPipelineDescriptor *pd = [MTLRenderPipelineDescriptor new];
        pd.vertexFunction = vs;
        pd.fragmentFunction = fs;
        pd.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA8Unorm;
        id<MTLRenderPipelineState> pipe = [gpu newRenderPipelineStateWithDescriptor:pd error:&err];
        if (!pipe) fail([NSString stringWithFormat:@"pipeline: %@", err]);

        const uint32_t widths[] = {640,1280,1920,2560,3840};
        const uint32_t heights[] = {360,720,1080,1440,2160};
        const uint32_t warmup = 2, frames = 8, count = 5;
        printf("CARGA EXTREMA CONTROLADA: shader fractal 64 iteracoes x 2 camadas por frame\n");
        printf("Resolucao: 360p | 720p | 1080p | 2K | 4K\n");
        printf("Aquecimento: %u frames | Medicao: %u frames por resolucao\n", warmup, frames);
        printf("O teste espera cada frame da GPU; nao e FPS de jogo. Pare se houver calor ou instabilidade anormal.\n");

        for (uint32_t r = 0; r < count; r++) {
            uint32_t w = widths[r], h = heights[r];
            MTLTextureDescriptor *td =
                [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                    width:w height:h mipmapped:NO];
            td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
            td.storageMode = MTLStorageModeShared;
            id<MTLTexture> target = [gpu newTextureWithDescriptor:td];
            if (!target) fail([NSString stringWithFormat:@"textura %ux%u indisponivel", w, h]);
            for (uint32_t i = 0; i < warmup; i++) renderFrame(queue, pipe, target, i);
            double samples[8], totalStart = nowSeconds();
            for (uint32_t i = 0; i < frames; i++) {
                double start = nowSeconds();
                renderFrame(queue, pipe, target, warmup + i);
                samples[i] = (nowSeconds() - start) * 1000.0;
            }
            double total = nowSeconds() - totalStart;
            double sum = 0.0, min = samples[0], max = samples[0];
            for (uint32_t i = 0; i < frames; i++) {
                sum += samples[i];
                if (samples[i] < min) min = samples[i];
                if (samples[i] > max) max = samples[i];
            }
            uint8_t pixel[4] = {0};
            [target getBytes:pixel bytesPerRow:(NSUInteger)w*4
                  fromRegion:MTLRegionMake2D(w/2,h/2,1,1) mipmapLevel:0];
            if (pixel[3] == 0) fail([NSString stringWithFormat:@"pixel de saida invalido em %ux%u",w,h]);
            printf("\n%ux%u | %u frames | media %.3f ms/frame | FPS %.2f\n",
                   w,h,frames,sum/frames,(double)frames/total);
            printf("  minimo %.3f ms | maximo %.3f ms | total %.3f s | pixel RGBA %u,%u,%u,%u\n",
                   min,max,total,pixel[0],pixel[1],pixel[2],pixel[3]);
        }
        printf("\nPASS CINEMATIC 5: carga extrema concluida nas cinco resolucoes.\n");
        return 0;
    }
}
