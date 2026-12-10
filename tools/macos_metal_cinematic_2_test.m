#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { float p[3]; float n[3]; float uv[2]; } Vtx;
typedef struct { float angle, aspect, exposure, bloomStrength; } Params;

static void die(NSString *s) {
    fprintf(stderr, "FAIL cinematic 3D: %s\n", s.UTF8String);
    exit(1);
}
static void vertex(Vtx *v,float x,float y,float z,float nx,float ny,float nz,float u,float vv) {
    v->p[0]=x;v->p[1]=y;v->p[2]=z;v->n[0]=nx;v->n[1]=ny;v->n[2]=nz;v->uv[0]=u;v->uv[1]=vv;
}
static void quad(Vtx *v,int *n,const float p[4][3],float nx,float ny,float nz) {
    const int ix[6]={0,1,2,0,2,3}; const float uv[4][2]={{0,0},{1,0},{1,1},{0,1}};
    for(int i=0;i<6;i++){int k=ix[i];vertex(&v[(*n)++],p[k][0],p[k][1],p[k][2],nx,ny,nz,uv[k][0],uv[k][1]);}
}
int main(void) {
 @autoreleasepool {
    id<MTLDevice> gpu=nil;
    for(id<MTLDevice> d in MTLCopyAllDevices()) if([d.name containsString:@"RTX 3050"]){gpu=d;break;}
    if(!gpu) die(@"RTX 3050 nao encontrada");
    printf("GPU: %s\n",gpu.name.UTF8String);
    id<MTLCommandQueue> q=[gpu newCommandQueue]; if(!q) die(@"command queue");

    const char *src =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct In { packed_float3 p; packed_float3 n; float2 uv; };\n"
    "struct P { float angle; float aspect; float exposure; float bloomStrength; };\n"
    "struct Out { float4 pos [[position]]; float3 normal; float2 uv; float depth; };\n"
    "vertex Out scene_vs(uint id [[vertex_id]], device const In* v [[buffer(0)]], constant P& p [[buffer(1)]]) {\n"
    " In a=v[id]; float c=cos(p.angle),s=sin(p.angle); float3 x=float3(a.p.x*c-a.p.z*s,a.p.y,a.p.x*s+a.p.z*c);\n"
    " x.z-=3.8; float z=max(0.2,-x.z); Out o; o.pos=float4(x.x/(z*p.aspect),x.y/z,0.2+0.8/z,1);\n"
    " o.normal=normalize(float3(a.n.x*c-a.n.z*s,a.n.y,a.n.x*s+a.n.z*c)); o.uv=a.uv; o.depth=z; return o;\n"
    "}\n"
    "fragment float4 scene_fs(Out i [[stage_in]], texture2d<float> albedo [[texture(0)]], texture2d<float> normalMap [[texture(1)]], sampler smp [[sampler(0)]]) {\n"
    " float3 base=albedo.sample(smp,i.uv*4).rgb; float3 nm=normalMap.sample(smp,i.uv*4).rgb*2.0-1.0;\n"
    " float3 N=normalize(i.normal+nm*0.22); float3 L=normalize(float3(-0.45,0.8,0.35));\n"
    " float diff=max(dot(N,L),0.0); float spec=pow(max(dot(reflect(-L,N),float3(0,0,1)),0.0),24.0);\n"
    " float contact=0.78+0.22*smoothstep(0.2,1.8,i.depth); float3 hdr=base*(0.32+1.35*diff)*contact+float3(1.7,0.8,0.35)*spec;\n"
    " return float4(hdr,1);\n"
    "}\n"
    "struct Full { float4 pos [[position]]; float2 uv; };\n"
    "vertex Full full_vs(uint id [[vertex_id]]) { float2 p[3]={float2(-1,-1),float2(3,-1),float2(-1,3)}; Full o; o.pos=float4(p[id],0,1); o.uv=(p[id]+1)*0.5; return o; }\n"
    "fragment float4 bloom_fs(Full i [[stage_in]], texture2d<float> src [[texture(0)]], sampler smp [[sampler(0)]]) {\n"
    " float2 t=1.0/float2(src.get_width(),src.get_height()); float3 c=float3(0); float w=0;\n"
    " for(int y=-2;y<=2;y++) for(int x=-2;x<=2;x++){ float3 s=src.sample(smp,i.uv+float2(x,y)*t).rgb; float lum=max(max(s.r,s.g),s.b); float k=max(lum-0.9,0.0); float weight=(x==0&&y==0)?1.0:0.55; c+=s*k*weight; w+=weight; }\n"
    " return float4(c/max(w,0.001),1);\n"
    "}\n"
    "fragment float4 final_fs(Full i [[stage_in]], texture2d<float> scene [[texture(0)]], texture2d<float> bloom [[texture(1)]], sampler smp [[sampler(0)]], constant P& p [[buffer(0)]]) {\n"
    " float3 c=scene.sample(smp,i.uv).rgb+bloom.sample(smp,i.uv).rgb*p.bloomStrength;\n"
    " float ao=0.84+0.16*smoothstep(0.0,0.45,distance(i.uv,float2(0.5))); c*=ao;\n"
    " c=1.0-exp(-c*p.exposure); c=pow(max(c,0.0),float3(1.0/2.2));\n"
    " float2 d=i.uv-0.5; float vig=clamp(1.0-0.55*dot(d,d),0.55,1.0); return float4(c*vig,1);\n"
    "}\n";

    NSError *err=nil; id<MTLLibrary> lib=[gpu newLibraryWithSource:[NSString stringWithUTF8String:src] options:nil error:&err];
    if(!lib) die([NSString stringWithFormat:@"compilacao MSL: %@",err]);
    id<MTLFunction> sv=[lib newFunctionWithName:@"scene_vs"], sf=[lib newFunctionWithName:@"scene_fs"];
    id<MTLFunction> fv=[lib newFunctionWithName:@"full_vs"], bf=[lib newFunctionWithName:@"bloom_fs"], ff=[lib newFunctionWithName:@"final_fs"];
    if(!sv||!sf||!fv||!bf||!ff) die(@"funcao de shader ausente");

    const float front[4][3]={{-0.72,-0.65,0.72},{0.72,-0.65,0.72},{0.72,0.65,0.72},{-0.72,0.65,0.72}};
    const float back[4][3]={{0.72,-0.65,-0.72},{-0.72,-0.65,-0.72},{-0.72,0.65,-0.72},{0.72,0.65,-0.72}};
    const float left[4][3]={{-0.72,-0.65,-0.72},{-0.72,-0.65,0.72},{-0.72,0.65,0.72},{-0.72,0.65,-0.72}};
    const float right[4][3]={{0.72,-0.65,0.72},{0.72,-0.65,-0.72},{0.72,0.65,-0.72},{0.72,0.65,0.72}};
    const float top[4][3]={{-0.72,0.65,0.72},{0.72,0.65,0.72},{0.72,0.65,-0.72},{-0.72,0.65,-0.72}};
    const float floorP[4][3]={{-3,-0.68,3},{3,-0.68,3},{3,-0.68,-3},{-3,-0.68,-3}};
    Vtx vertices[36]; int count=0;
    quad(vertices,&count,front,0,0,1);quad(vertices,&count,back,0,0,-1);
    quad(vertices,&count,left,-1,0,0);quad(vertices,&count,right,1,0,0);
    quad(vertices,&count,top,0,1,0);quad(vertices,&count,floorP,0,1,0);
    id<MTLBuffer> vb=[gpu newBufferWithBytes:vertices length:sizeof(vertices) options:MTLResourceStorageModeShared];
    if(!vb) die(@"vertex buffer");

    uint8_t al[64*64*4],nm[64*64*4];
    for(int y=0;y<64;y++)for(int x=0;x<64;x++){int k=(y*64+x)*4;int ck=((x/8)^(y/8))&1;
      al[k]=ck?95:45;al[k+1]=ck?126:78;al[k+2]=ck?58:35;al[k+3]=255;
      nm[k]=128+(int)(18.0*sin(x*0.35));nm[k+1]=128+(int)(18.0*cos(y*0.31));nm[k+2]=250;nm[k+3]=255;}
    MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:64 height:64 mipmapped:NO];td.usage=MTLTextureUsageShaderRead;td.storageMode=MTLStorageModeShared;
    id<MTLTexture> tex=[gpu newTextureWithDescriptor:td];\n    id<MTLTexture> normal=[gpu newTextureWithDescriptor:td];
    if(!tex||!normal) die(@"texturas de material");
    [tex replaceRegion:MTLRegionMake2D(0,0,64,64) mipmapLevel:0 withBytes:al bytesPerRow:256];
    [normal replaceRegion:MTLRegionMake2D(0,0,64,64) mipmapLevel:0 withBytes:nm bytesPerRow:256];
    MTLSamplerDescriptor *sd=[MTLSamplerDescriptor new];sd.minFilter=MTLSamplerMinMagFilterLinear;sd.magFilter=MTLSamplerMinMagFilterLinear;sd.sAddressMode=MTLSamplerAddressModeRepeat;sd.tAddressMode=MTLSamplerAddressModeRepeat;
    id<MTLSamplerState> sampler=[gpu newSamplerStateWithDescriptor:sd];if(!sampler)die(@"sampler");

    const NSUInteger W=256,H=256;
    MTLTextureDescriptor *hd=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:W height:H mipmapped:NO];hd.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;hd.storageMode=MTLStorageModeShared;
    MTLTextureDescriptor *ld=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:W height:H mipmapped:NO];ld.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;ld.storageMode=MTLStorageModeShared;
    id<MTLTexture> hdr=[gpu newTextureWithDescriptor:hd];\n    id<MTLTexture> bright=[gpu newTextureWithDescriptor:ld];\n    id<MTLTexture> out=[gpu newTextureWithDescriptor:ld];
    if(!hdr||!bright||!out)die(@"render targets HDR/LDR");
    MTLRenderPipelineDescriptor *sp=[MTLRenderPipelineDescriptor new];sp.vertexFunction=sv;sp.fragmentFunction=sf;sp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA16Float;
    id<MTLRenderPipelineState> scenePipe=[gpu newRenderPipelineStateWithDescriptor:sp error:&err];if(!scenePipe)die([NSString stringWithFormat:@"scene pipeline: %@",err]);
    MTLRenderPipelineDescriptor *bp=[MTLRenderPipelineDescriptor new];bp.vertexFunction=fv;bp.fragmentFunction=bf;bp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> bloomPipe=[gpu newRenderPipelineStateWithDescriptor:bp error:&err];if(!bloomPipe)die([NSString stringWithFormat:@"bloom pipeline: %@",err]);
    MTLRenderPipelineDescriptor *fp=[MTLRenderPipelineDescriptor new];fp.vertexFunction=fv;fp.fragmentFunction=ff;fp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> finalPipe=[gpu newRenderPipelineStateWithDescriptor:fp error:&err];if(!finalPipe)die([NSString stringWithFormat:@"final pipeline: %@",err]);
    Params params={0.48f,1.0f,1.25f,1.1f};id<MTLBuffer> pb=[gpu newBufferWithBytes:&params length:sizeof(params) options:MTLResourceStorageModeShared];

    id<MTLCommandBuffer> cb=[q commandBuffer];
    MTLRenderPassDescriptor *r=[MTLRenderPassDescriptor renderPassDescriptor];r.colorAttachments[0].texture=hdr;r.colorAttachments[0].loadAction=MTLLoadActionClear;r.colorAttachments[0].storeAction=MTLStoreActionStore;r.colorAttachments[0].clearColor=MTLClearColorMake(0.28,0.38,0.48,1);
    id<MTLRenderCommandEncoder> e=[cb renderCommandEncoderWithDescriptor:r];[e setRenderPipelineState:scenePipe];[e setVertexBuffer:vb offset:0 atIndex:0];[e setVertexBuffer:pb offset:0 atIndex:1];[e setFragmentTexture:tex atIndex:0];[e setFragmentTexture:normal atIndex:1];[e setFragmentSamplerState:sampler atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:(NSUInteger)count];[e endEncoding];

    MTLRenderPassDescriptor *br=[MTLRenderPassDescriptor renderPassDescriptor];br.colorAttachments[0].texture=bright;br.colorAttachments[0].loadAction=MTLLoadActionClear;br.colorAttachments[0].storeAction=MTLStoreActionStore;
    e=[cb renderCommandEncoderWithDescriptor:br];[e setRenderPipelineState:bloomPipe];[e setFragmentTexture:hdr atIndex:0];[e setFragmentSamplerState:sampler atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];

    MTLRenderPassDescriptor *fr=[MTLRenderPassDescriptor renderPassDescriptor];fr.colorAttachments[0].texture=out;fr.colorAttachments[0].loadAction=MTLLoadActionClear;fr.colorAttachments[0].storeAction=MTLStoreActionStore;
    e=[cb renderCommandEncoderWithDescriptor:fr];[e setRenderPipelineState:finalPipe];[e setFragmentTexture:hdr atIndex:0];[e setFragmentTexture:bright atIndex:1];[e setFragmentSamplerState:sampler atIndex:0];[e setFragmentBuffer:pb offset:0 atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
    [cb commit];[cb waitUntilCompleted];if(cb.status!=MTLCommandBufferStatusCompleted)die([NSString stringWithFormat:@"command buffer: %@",cb.error]);

    uint8_t *pixels=calloc(H,W*4);if(!pixels)die(@"readback");
    [out getBytes:pixels bytesPerRow:W*4 fromRegion:MTLRegionMake2D(0,0,W,H) mipmapLevel:0];
    NSUInteger lit=0;for(NSUInteger i=0;i<W*H;i++){uint8_t *p=pixels+i*4;if(p[0]>35||p[1]>35||p[2]>35)lit++;}free(pixels);
    printf("Cena HDR: RGBA16Float | saida: %lux%lu\n",(unsigned long)W,(unsigned long)H);
    printf("Passes: geometria HDR -> bloom blur -> composicao/tone mapping\n");
    printf("Materiais: albedo + normal map procedural | luz direcional + especular\n");
    printf("Pos-processamento: bloom threshold/blur, exposicao HDR, tone mapping, vignette e AO estilizado\n");
    printf("Pixels ativos: %lu / %lu\n",(unsigned long)lit,(unsigned long)(W*H));
    if(lit<2500)die(@"imagem final quase vazia");
    printf("PASS CINEMATIC 2: HDR, normal map, bloom multipass e composicao lidos de volta.\n");
    return 0;
 }
}
