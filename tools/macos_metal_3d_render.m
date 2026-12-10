#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void fail(NSString *message) {
    fprintf(stderr, "FAIL 3D render: %s\n", message.UTF8String);
    exit(1);
}

int main(void) {
    @autoreleasepool {
        NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
        id<MTLDevice> device = nil;
        for (id<MTLDevice> candidate in devices) {
            if ([candidate.name containsString:@"RTX 3050"]) {
                device = candidate;
                break;
            }
        }
        if (!device) {
            fprintf(stderr, "FAIL 3D render: RTX 3050 nao encontrada entre os dispositivos Metal.\n");
            for (id<MTLDevice> candidate in devices)
                fprintf(stderr, "  Detectada: %s\n", candidate.name.UTF8String);
            return 2;
        }

        printf("Dispositivo Metal selecionado: %s\n", device.name.UTF8String);
        id<MTLCommandQueue> queue = [device newCommandQueue];
        if (!queue) fail(@"nao foi possivel criar command queue");

        const char *shaderSource =
            "#include <metal_stdlib>\\n"
            "using namespace metal;\\n"
            "struct VOut { float4 position [[position]]; };\\n"
            "vertex VOut vertex_main(uint vid [[vertex_id]]) {\\n"
            "  constexpr float2 p[3] = { float2(-0.8,-0.8), float2(0.8,-0.8), float2(0.0,0.8) };\\n"
            "  VOut o; o.position = float4(p[vid],0.0,1.0); return o;\\n"
            "}\\n"
            "fragment float4 fragment_main() { return float4(0.1,0.8,0.25,1.0); }\\n";
        NSString *shader = [NSString stringWithUTF8String:shaderSource];

        NSError *error = nil;
        id<MTLLibrary> library = [device newLibraryWithSource:shader options:nil error:&error];
        if (!library) fail([NSString stringWithFormat:@"compilacao MSL falhou: %@", error]);

        id<MTLFunction> vertex = [library newFunctionWithName:@"vertex_main"];
        id<MTLFunction> fragment = [library newFunctionWithName:@"fragment_main"];
        if (!vertex || !fragment) fail(@"funcoes de shader ausentes");

        MTLRenderPipelineDescriptor *pipelineDesc = [MTLRenderPipelineDescriptor new];
        pipelineDesc.vertexFunction = vertex;
        pipelineDesc.fragmentFunction = fragment;
        pipelineDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        id<MTLRenderPipelineState> pipeline =
            [device newRenderPipelineStateWithDescriptor:pipelineDesc error:&error];
        if (!pipeline) fail([NSString stringWithFormat:@"criacao do pipeline falhou: %@", error]);

        const NSUInteger width = 128, height = 128;
        MTLTextureDescriptor *textureDesc =
            [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                width:width height:height mipmapped:NO];
        textureDesc.usage = MTLTextureUsageRenderTarget;
        textureDesc.storageMode = MTLStorageModeShared;
        id<MTLTexture> target = [device newTextureWithDescriptor:textureDesc];
        if (!target) fail(@"nao foi possivel alocar textura de renderizacao");

        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = target;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0.02, 0.02, 0.02, 1.0);

        id<MTLCommandBuffer> command = [queue commandBuffer];
        if (!command) fail(@"nao foi possivel criar command buffer");
        id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:pass];
        if (!encoder) fail(@"nao foi possivel criar render encoder");
        [encoder setRenderPipelineState:pipeline];
        [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [encoder endEncoding];
        [command commit];
        [command waitUntilCompleted];
        if (command.status != MTLCommandBufferStatusCompleted)
            fail([NSString stringWithFormat:@"command buffer terminou com status %lu: %@",
                  (unsigned long)command.status, command.error]);

        NSUInteger bytesPerRow = width * 4;
        uint8_t *pixels = calloc(height, bytesPerRow);
        if (!pixels) fail(@"sem memoria para ler a textura");
        [target getBytes:pixels bytesPerRow:bytesPerRow
                  fromRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0];

        NSUInteger colored = 0;
        for (NSUInteger y = 0; y < height; ++y) {
            for (NSUInteger x = 0; x < width; ++x) {
                uint8_t *px = pixels + y * bytesPerRow + x * 4;
                /* BGRA: detecta pixels verdes do triangulo, ignorando o fundo escuro. */
                if (px[1] > 100 && px[1] > px[0] * 2 && px[1] > px[2] * 2)
                    ++colored;
            }
        }
        free(pixels);

        printf("Pixels do triangulo detectados: %lu / %lu\n",
               (unsigned long)colored, (unsigned long)(width * height));
        if (colored < 1000)
            fail(@"triangulo nao apareceu suficientemente na textura de destino");

        printf("PASS 3D render: triangulo renderizado e lido de volta pela RTX 3050.\n");
        return 0;
    }
}
