#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct {
    float position[3];
    float normal[3];
    float uv[2];
} Vertex;

typedef struct {
    float angle;
    float aspect;
    float time;
    float fogDensity;
} Uniforms;

static void fail(NSString *message) {
    fprintf(stderr, "FAIL RDR2-style 3D: %s\n", message.UTF8String);
    exit(1);
}

static void addVertex(Vertex *v, float x, float y, float z,
                      float nx, float ny, float nz, float u, float vv) {
    v->position[0]=x; v->position[1]=y; v->position[2]=z;
    v->normal[0]=nx; v->normal[1]=ny; v->normal[2]=nz;
    v->uv[0]=u; v->uv[1]=vv;
}

static void addFace(Vertex *v, int *n, const float p[4][3], float nx, float ny, float nz) {
    const int idx[6] = {0,1,2,0,2,3};
    const float uv[4][2] = {{0,0},{1,0},{1,1},{0,1}};
    for (int i=0;i<6;i++) {
        int k=idx[i];
        addVertex(&v[(*n)++],p[k][0],p[k][1],p[k][2],nx,ny,nz,uv[k][0],uv[k][1]);
    }
}

int main(void) {
    @autoreleasepool {
        NSArray<id<MTLDevice>> *devices = MTLCopyAllDevices();
        id<MTLDevice> device = nil;
        for (id<MTLDevice> d in devices) if ([d.name containsString:@"RTX 3050"]) { device=d; break; }
        if (!device) fail(@"RTX 3050 nao encontrada entre os dispositivos Metal");
        printf("GPU: %s\n", device.name.UTF8String);

        id<MTLCommandQueue> queue = [device newCommandQueue];
        if (!queue) fail(@"command queue indisponivel");

        const char *msl =
        "#include <metal_stdlib>\n"
        "using namespace metal;\n"
        "struct VertexIn { packed_float3 position; packed_float3 normal; float2 uv; };\n"
        "struct U { float angle; float aspect; float time; float fogDensity; };\n"
        "struct VOut { float4 position [[position]]; float3 world; float3 normal; float2 uv; float depth; };\n"
        "vertex VOut vs_main(uint id [[vertex_id]], device const VertexIn* v [[buffer(0)]], constant U& u [[buffer(1)]]) {\n"
        " VertexIn a=v[id]; float c=cos(u.angle), s=sin(u.angle);\n"
        " float3 p=float3(a.position.x*c-a.position.z*s,a.position.y,a.position.x*s+a.position.z*c);\n"
        " p.y-=0.12; p.z-=3.6; float z=max(0.1,-p.z);\n"
        " VOut o; o.position=float4(p.x/(z*u.aspect),p.y/z,0.15+0.85*(1.0/z),1.0);\n"
        " o.world=p; o.normal=normalize(float3(a.normal.x*c-a.normal.z*s,a.normal.y,a.normal.x*s+a.normal.z*c));\n"
        " o.uv=a.uv; o.depth=z; return o;\n"
        "}\n"
        "fragment float4 fs_main(VOut in [[stage_in]], texture2d<float> albedo [[texture(0)]], sampler smp [[sampler(0)]], constant U& u [[buffer(0)]]) {\n"
        " float3 base=albedo.sample(smp,in.uv*3.0).rgb;\n"
        " float3 L=normalize(float3(-0.45,0.82,0.35)); float diff=max(dot(normalize(in.normal),L),0.0);\n"
        " float3 color=base*(0.22+0.95*diff);\n"
        " float sun=pow(max(dot(normalize(in.normal),normalize(float3(-0.3,0.8,0.2))),0.0),18.0);\n"
        " color+=float3(1.0,0.62,0.28)*sun*0.55;\n"
        " float fog=1.0-exp(-u.fogDensity*in.depth*in.depth);\n"
        " color=mix(color,float3(0.58,0.66,0.70),clamp(fog,0.0,0.82));\n"
        " color=color/(color+float3(0.75)); color=pow(max(color,0.0),float3(1.0/2.2));\n"
        " float2 q=in.position.xy; float vignette=1.0-0.22*dot(q/float2(256.0,256.0),q/float2(256.0,256.0));\n"
        " return float4(color*clamp(vignette,0.65,1.0),1.0);\n"
        "}\n";

        NSError *error=nil;
        NSString *source=[NSString stringWithUTF8String:msl];
        id<MTLLibrary> lib=[device newLibraryWithSource:source options:nil error:&error];
        if (!lib) fail([NSString stringWithFormat:@"shader MSL: %@",error]);
        id<MTLFunction> vs=[lib newFunctionWithName:@"vs_main"];
        id<MTLFunction> fs=[lib newFunctionWithName:@"fs_main"];
        if (!vs || !fs) fail(@"funcoes MSL ausentes");

        const NSUInteger W=256,H=256;
        Vertex verts[42]; int n=0;
        const float f0[4][3]={{-0.7f,-0.7f,0.7f},{0.7f,-0.7f,0.7f},{0.7f,0.7f,0.7f},{-0.7f,0.7f,0.7f}};
        const float f1[4][3]={{0.7f,-0.7f,-0.7f},{-0.7f,-0.7f,-0.7f},{-0.7f,0.7f,-0.7f},{0.7f,0.7f,-0.7f}};
        const float f2[4][3]={{-0.7f,-0.7f,-0.7f},{-0.7f,-0.7f,0.7f},{-0.7f,0.7f,0.7f},{-0.7f,0.7f,-0.7f}};
        const float f3[4][3]={{0.7f,-0.7f,0.7f},{0.7f,-0.7f,-0.7f},{0.7f,0.7f,-0.7f},{0.7f,0.7f,0.7f}};
        const float f4[4][3]={{-0.7f,0.7f,0.7f},{0.7f,0.7f,0.7f},{0.7f,0.7f,-0.7f},{-0.7f,0.7f,-0.7f}};
        const float f5[4][3]={{-0.7f,-0.7f,-0.7f},{0.7f,-0.7f,-0.7f},{0.7f,-0.7f,0.7f},{-0.7f,-0.7f,0.7f}};
        addFace(verts,&n,f0,0,0,1); addFace(verts,&n,f1,0,0,-1);
        addFace(verts,&n,f2,-1,0,0); addFace(verts,&n,f3,1,0,0);
        addFace(verts,&n,f4,0,1,0); addFace(verts,&n,f5,0,-1,0);
        const float ground[4][3]={{-4,-0.72f,4},{4,-0.72f,4},{4,-0.72f,-4},{-4,-0.72f,-4}};
        addFace(verts,&n,ground,0,1,0);
        id<MTLBuffer> vb=[device newBufferWithBytes:verts length:sizeof(verts) options:MTLResourceStorageModeShared];
        if (!vb) fail(@"vertex buffer");

        uint8_t texels[64*64*4];
        for (int y=0;y<64;y++) for (int x=0;x<64;x++) {
            int k=(y*64+x)*4; int checker=((x/8)^(y/8))&1;
            texels[k+0]=checker?76:42; texels[k+1]=checker?112:78; texels[k+2]=checker?48:36; texels[k+3]=255;
        }
        MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:64 height:64 mipmapped:NO];
        td.usage=MTLTextureUsageShaderRead; td.storageMode=MTLStorageModeShared;
        id<MTLTexture> tex=[device newTextureWithDescriptor:td];
        [tex replaceRegion:MTLRegionMake2D(0,0,64,64) mipmapLevel:0 withBytes:texels bytesPerRow:64*4];
        MTLSamplerDescriptor *sd=[MTLSamplerDescriptor new]; sd.minFilter=MTLSamplerMinMagFilterLinear; sd.magFilter=MTLSamplerMinMagFilterLinear; sd.sAddressMode=MTLSamplerAddressModeRepeat; sd.tAddressMode=MTLSamplerAddressModeRepeat;
        id<MTLSamplerState> sampler=[device newSamplerStateWithDescriptor:sd];

        MTLTextureDescriptor *colorDesc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:W height:H mipmapped:NO];
        colorDesc.usage=MTLTextureUsageRenderTarget; colorDesc.storageMode=MTLStorageModeShared;
        id<MTLTexture> color=[device newTextureWithDescriptor:colorDesc];
        MTLTextureDescriptor *depthDesc=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:W height:H mipmapped:NO];
        depthDesc.usage=MTLTextureUsageRenderTarget; depthDesc.storageMode=MTLStorageModePrivate;
        id<MTLTexture> depth=[device newTextureWithDescriptor:depthDesc];
        if (!color || !depth || !tex || !sampler) fail(@"textura, depth buffer ou sampler indisponivel");

        MTLRenderPipelineDescriptor *pd=[MTLRenderPipelineDescriptor new];
        pd.vertexFunction=vs; pd.fragmentFunction=fs;
        pd.colorAttachments[0].pixelFormat=MTLPixelFormatBGRA8Unorm;
        pd.depthAttachmentPixelFormat=MTLPixelFormatDepth32Float;
        id<MTLRenderPipelineState> pipe=[device newRenderPipelineStateWithDescriptor:pd error:&error];
        if (!pipe) fail([NSString stringWithFormat:@"pipeline: %@",error]);
        MTLDepthStencilDescriptor *dd=[MTLDepthStencilDescriptor new]; dd.depthCompareFunction=MTLCompareFunctionLessEqual; dd.depthWriteEnabled=YES;
        id<MTLDepthStencilState> ds=[device newDepthStencilStateWithDescriptor:dd];
        Uniforms u={0.48f,(float)W/(float)H,1.0f,0.045f};
        id<MTLBuffer> ub=[device newBufferWithBytes:&u length:sizeof(u) options:MTLResourceStorageModeShared];

        MTLRenderPassDescriptor *rp=[MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture=color; rp.colorAttachments[0].loadAction=MTLLoadActionClear; rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        rp.colorAttachments[0].clearColor=MTLClearColorMake(0.22,0.31,0.40,1);
        rp.depthAttachment.texture=depth; rp.depthAttachment.loadAction=MTLLoadActionClear; rp.depthAttachment.storeAction=MTLStoreActionDontCare; rp.depthAttachment.clearDepth=1.0;
        id<MTLCommandBuffer> cb=[queue commandBuffer];
        id<MTLRenderCommandEncoder> enc=[cb renderCommandEncoderWithDescriptor:rp];
        if (!enc) fail(@"render encoder");
        [enc setRenderPipelineState:pipe]; [enc setDepthStencilState:ds];
        [enc setVertexBuffer:vb offset:0 atIndex:0]; [enc setVertexBuffer:ub offset:0 atIndex:1];
        [enc setFragmentTexture:tex atIndex:0]; [enc setFragmentSamplerState:sampler atIndex:0]; [enc setFragmentBuffer:ub offset:0 atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:(NSUInteger)n];
        [enc endEncoding]; [cb commit]; [cb waitUntilCompleted];
        if (cb.status!=MTLCommandBufferStatusCompleted) fail([NSString stringWithFormat:@"GPU command: %@",cb.error]);

        uint8_t *pixels=calloc(H,W*4); if (!pixels) fail(@"readback allocation");
        [color getBytes:pixels bytesPerRow:W*4 fromRegion:MTLRegionMake2D(0,0,W,H) mipmapLevel:0];
        NSUInteger changed=0;
        for (NSUInteger i=0;i<W*H;i++) {
            uint8_t *p=pixels+i*4;
            if (abs((int)p[0]-102)>18 || abs((int)p[1]-79)>18 || abs((int)p[2]-56)>18) changed++;
        }
        free(pixels);
        printf("Geometria: %d vertices | textura 64x64 | depth buffer 32-bit\n",n);
        printf("Pixels diferentes do ceu: %lu / %lu\n",(unsigned long)changed,(unsigned long)(W*H));
        printf("Efeitos no shader: iluminacao direcional, brilho especular estilizado, neblina, tone mapping e vignette.\n");
        if (changed<1200) fail(@"a cena nao produziu pixels suficientes; verificar render target/depth");
        printf("PASS RDR2-style 3D: geometria, textura, depth e efeitos renderizados e lidos de volta.\n");
        return 0;
    }
}
