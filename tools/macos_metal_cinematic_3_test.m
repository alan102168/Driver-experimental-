#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

typedef struct { float p[3], n[3], uv[2]; } Vtx;
static void fail(NSString *s){ fprintf(stderr,"FAIL CINEMATIC 3: %s\n",s.UTF8String); exit(1); }
static void put(Vtx *v,float x,float y,float z,float nx,float ny,float nz,float u,float vv){
 v->p[0]=x;v->p[1]=y;v->p[2]=z;v->n[0]=nx;v->n[1]=ny;v->n[2]=nz;v->uv[0]=u;v->uv[1]=vv;
}
static void face(Vtx *v,int *n,const float p[4][3],float nx,float ny,float nz){
 const int ix[6]={0,1,2,0,2,3}; const float uv[4][2]={{0,0},{1,0},{1,1},{0,1}};
 for(int i=0;i<6;i++){int k=ix[i];put(&v[(*n)++],p[k][0],p[k][1],p[k][2],nx,ny,nz,uv[k][0],uv[k][1]);}
}
int main(void){ @autoreleasepool {
 id<MTLDevice> gpu=nil; for(id<MTLDevice> d in MTLCopyAllDevices()) if([d.name containsString:@"RTX 3050"]){gpu=d;break;}
 if(!gpu)fail(@"RTX 3050 nao encontrada"); printf("GPU: %s\n",gpu.name.UTF8String);
 id<MTLCommandQueue> q=[gpu newCommandQueue]; if(!q)fail(@"command queue");

 const char *msl=
 "#include <metal_stdlib>\nusing namespace metal;\n"
 "struct V { packed_float3 p; packed_float3 n; float2 uv; };\n"
 "struct O { float4 pos [[position]]; float3 n; float2 uv; float3 sh; };\n"
 "float3 worldPos(V a){float c=cos(0.48),s=sin(0.48);float3 p=float3(a.p.x*c-a.p.z*s,a.p.y,a.p.x*s+a.p.z*c);p.z-=3.8;return p;}\n"
 "float3 lightPos(float3 p){return float3(p.x+p.z*0.35,p.y-p.z*0.2,p.z);}\n"
 "vertex O scene_vs(uint id [[vertex_id]],device const V* v [[buffer(0)]]){V a=v[id];float3 p=worldPos(a);float z=max(0.2,-p.z);O o;o.pos=float4(p.x/z,p.y/z,0.2+0.8/z,1);o.n=normalize(a.n);o.uv=a.uv;float3 l=lightPos(p);o.sh=float3(l.x/8.0+0.5,0.5-l.y/8.0,clamp((l.z+7.0)/12.0,0.0,1.0));return o;}\n"
 "struct D {float4 pos [[position]];};\n"
 "vertex D shadow_vs(uint id [[vertex_id]],device const V* v [[buffer(0)]]){float3 l=lightPos(worldPos(v[id]));D o;o.pos=float4(l.x/4.0,l.y/4.0,clamp((l.z+7.0)/12.0,0.0,1.0),1);return o;}\n"
 "fragment float4 scene_fs(O i [[stage_in]],texture2d<float> albedo [[texture(0)]],depth2d<float> shadowMap [[texture(1)]],sampler smp [[sampler(0)]]){float3 base=albedo.sample(smp,i.uv*4).rgb;float3 L=normalize(float3(-0.45,0.8,0.35));float diff=max(dot(normalize(i.n),L),0.0);float sd=shadowMap.sample(smp,i.sh.xy);float shadow=(sd+0.006<i.sh.z)?0.42:1.0;float spec=pow(max(dot(reflect(-L,normalize(i.n)),float3(0,0,1)),0.0),24.0);return float4(base*(0.28+1.2*diff)*shadow+float3(1.4,0.72,0.32)*spec,1);}\n"
 "struct F {float4 pos [[position]];float2 uv;};\n"
 "vertex F full_vs(uint id [[vertex_id]]){float2 p[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};F o;o.pos=float4(p[id],0,1);o.uv=(p[id]+1)*0.5;return o;}\n"
 "fragment float4 ao_fs(F i [[stage_in]],depth2d<float> depth [[texture(0)]],sampler smp [[sampler(0)]]){float d=depth.sample(smp,i.uv);float2 t=1.0/float2(depth.get_width(),depth.get_height());float occ=0.0;float2 dirs[8]={float2(1,0),float2(-1,0),float2(0,1),float2(0,-1),float2(1,1),float2(-1,1),float2(1,-1),float2(-1,-1)};for(uint k=0;k<8;k++){float n=depth.sample(smp,i.uv+dirs[k]*t*2.0);if(n<0.999&&n>d+0.003)occ+=1.0;}float a=clamp(1.0-occ*0.075,0.38,1.0);return float4(a,a,a,1);}\n"
 "fragment float4 bloom_fs(F i [[stage_in]],texture2d<float> src [[texture(0)]],sampler smp [[sampler(0)]]){float2 t=1.0/float2(src.get_width(),src.get_height());float3 c=0;float w=0;for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){float3 s=src.sample(smp,i.uv+float2(x,y)*t).rgb;float lum=max(max(s.r,s.g),s.b);float k=max(lum-0.9,0.0);float a=(x==0&&y==0)?1.0:0.45;c+=s*k*a;w+=a;}return float4(c/max(w,0.001),1);}\n"
 "fragment float4 final_fs(F i [[stage_in]],texture2d<float> scene [[texture(0)]],texture2d<float> bloom [[texture(1)]],texture2d<float> ao [[texture(2)]],sampler smp [[sampler(0)]]){float3 c=scene.sample(smp,i.uv).rgb+bloom.sample(smp,i.uv).rgb*1.0;float a=ao.sample(smp,i.uv).r;c*=a;c=1.0-exp(-c*1.25);c=pow(max(c,0.0),float3(1.0/2.2));float2 d=i.uv-0.5;float v=clamp(1.0-0.5*dot(d,d),0.55,1.0);return float4(c*v,1);}\n";
 NSError *err=nil;id<MTLLibrary> lib=[gpu newLibraryWithSource:[NSString stringWithUTF8String:msl] options:nil error:&err];if(!lib)fail([NSString stringWithFormat:@"MSL: %@",err]);
 id<MTLFunction> sv=[lib newFunctionWithName:@"scene_vs"],sf=[lib newFunctionWithName:@"scene_fs"],dv=[lib newFunctionWithName:@"shadow_vs"],fv=[lib newFunctionWithName:@"full_vs"],af=[lib newFunctionWithName:@"ao_fs"],bf=[lib newFunctionWithName:@"bloom_fs"],ff=[lib newFunctionWithName:@"final_fs"];
 if(!sv||!sf||!dv||!fv||!af||!bf||!ff)fail(@"funcao MSL ausente");

 const float front[4][3]={{-0.7,-0.65,0.7},{0.7,-0.65,0.7},{0.7,0.65,0.7},{-0.7,0.65,0.7}};
 const float back[4][3]={{0.7,-0.65,-0.7},{-0.7,-0.65,-0.7},{-0.7,0.65,-0.7},{0.7,0.65,-0.7}};
 const float left[4][3]={{-0.7,-0.65,-0.7},{-0.7,-0.65,0.7},{-0.7,0.65,0.7},{-0.7,0.65,-0.7}};
 const float right[4][3]={{0.7,-0.65,0.7},{0.7,-0.65,-0.7},{0.7,0.65,-0.7},{0.7,0.65,0.7}};
 const float top[4][3]={{-0.7,0.65,0.7},{0.7,0.65,0.7},{0.7,0.65,-0.7},{-0.7,0.65,-0.7}};
 const float floorP[4][3]={{-3,-0.68,3},{3,-0.68,3},{3,-0.68,-3},{-3,-0.68,-3}};
 Vtx verts[36];int n=0;face(verts,&n,front,0,0,1);face(verts,&n,back,0,0,-1);face(verts,&n,left,-1,0,0);face(verts,&n,right,1,0,0);face(verts,&n,top,0,1,0);face(verts,&n,floorP,0,1,0);
 id<MTLBuffer> vb=[gpu newBufferWithBytes:verts length:sizeof(verts) options:MTLResourceStorageModeShared];if(!vb)fail(@"vertex buffer");
 uint8_t pixels[64*64*4];for(int y=0;y<64;y++)for(int x=0;x<64;x++){int k=(y*64+x)*4;int c=((x/8)^(y/8))&1;pixels[k]=c?95:45;pixels[k+1]=c?126:78;pixels[k+2]=c?58:35;pixels[k+3]=255;}
 MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:64 height:64 mipmapped:NO];td.usage=MTLTextureUsageShaderRead;td.storageMode=MTLStorageModeShared;id<MTLTexture> tex=[gpu newTextureWithDescriptor:td];if(!tex)fail(@"albedo");[tex replaceRegion:MTLRegionMake2D(0,0,64,64) mipmapLevel:0 withBytes:pixels bytesPerRow:256];
 MTLSamplerDescriptor *sd=[MTLSamplerDescriptor new];sd.minFilter=MTLSamplerMinMagFilterLinear;sd.magFilter=MTLSamplerMinMagFilterLinear;sd.sAddressMode=MTLSamplerAddressModeClampToEdge;sd.tAddressMode=MTLSamplerAddressModeClampToEdge;id<MTLSamplerState> samp=[gpu newSamplerStateWithDescriptor:sd];if(!samp)fail(@"sampler");
 const NSUInteger W=256,H=256,SW=256,SH=256;
 MTLTextureDescriptor *colorD=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:W height:H mipmapped:NO];colorD.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;colorD.storageMode=MTLStorageModeShared;
 MTLTextureDescriptor *ldrD=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:W height:H mipmapped:NO];ldrD.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;ldrD.storageMode=MTLStorageModeShared;
 MTLTextureDescriptor *depD=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:W height:H mipmapped:NO];depD.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;depD.storageMode=MTLStorageModePrivate;
 MTLTextureDescriptor *shD=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float width:SW height:SH mipmapped:NO];shD.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;shD.storageMode=MTLStorageModePrivate;
 id<MTLTexture> color=[gpu newTextureWithDescriptor:colorD],*dummy=nil; (void)dummy;
 id<MTLTexture> depth=[gpu newTextureWithDescriptor:depD],shadow=[gpu newTextureWithDescriptor:shD],bloom=[gpu newTextureWithDescriptor:ldrD],ao=[gpu newTextureWithDescriptor:ldrD],out=[gpu newTextureWithDescriptor:ldrD];
 if(!color||!depth||!shadow||!bloom||!ao||!out)fail(@"render/depth targets indisponiveis");
 MTLRenderPipelineDescriptor *sp=[MTLRenderPipelineDescriptor new];sp.vertexFunction=dv;sp.depthAttachmentPixelFormat=MTLPixelFormatDepth32Float;
 id<MTLRenderPipelineState> shadowPipe=[gpu newRenderPipelineStateWithDescriptor:sp error:&err];if(!shadowPipe)fail([NSString stringWithFormat:@"shadow pipeline: %@",err]);
 MTLRenderPipelineDescriptor *cp=[MTLRenderPipelineDescriptor new];cp.vertexFunction=sv;cp.fragmentFunction=sf;cp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA16Float;cp.depthAttachmentPixelFormat=MTLPixelFormatDepth32Float;
 id<MTLRenderPipelineState> scenePipe=[gpu newRenderPipelineStateWithDescriptor:cp error:&err];if(!scenePipe)fail([NSString stringWithFormat:@"scene pipeline: %@",err]);
 MTLRenderPipelineDescriptor *ap=[MTLRenderPipelineDescriptor new];ap.vertexFunction=fv;ap.fragmentFunction=af;ap.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
 id<MTLRenderPipelineState> aoPipe=[gpu newRenderPipelineStateWithDescriptor:ap error:&err];if(!aoPipe)fail([NSString stringWithFormat:@"SSAO pipeline: %@",err]);
 MTLRenderPipelineDescriptor *bp=[MTLRenderPipelineDescriptor new];bp.vertexFunction=fv;bp.fragmentFunction=bf;bp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
 id<MTLRenderPipelineState> bloomPipe=[gpu newRenderPipelineStateWithDescriptor:bp error:&err];if(!bloomPipe)fail([NSString stringWithFormat:@"bloom pipeline: %@",err]);
 MTLRenderPipelineDescriptor *fp=[MTLRenderPipelineDescriptor new];fp.vertexFunction=fv;fp.fragmentFunction=ff;fp.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
 id<MTLRenderPipelineState> finalPipe=[gpu newRenderPipelineStateWithDescriptor:fp error:&err];if(!finalPipe)fail([NSString stringWithFormat:@"final pipeline: %@",err]);
 MTLDepthStencilDescriptor *dd=[MTLDepthStencilDescriptor new];dd.depthCompareFunction=MTLCompareFunctionLessEqual;dd.depthWriteEnabled=YES;id<MTLDepthStencilState> ds=[gpu newDepthStencilStateWithDescriptor:dd];if(!ds)fail(@"depth state");
 id<MTLCommandBuffer> cb=[q commandBuffer];if(!cb)fail(@"command buffer");
 MTLRenderPassDescriptor *sr=[MTLRenderPassDescriptor renderPassDescriptor];sr.depthAttachment.texture=shadow;sr.depthAttachment.loadAction=MTLLoadActionClear;sr.depthAttachment.storeAction=MTLStoreActionStore;sr.depthAttachment.clearDepth=1.0;
 id<MTLRenderCommandEncoder> e=[cb renderCommandEncoderWithDescriptor:sr];if(!e)fail(@"shadow encoder");[e setRenderPipelineState:shadowPipe];[e setDepthStencilState:ds];[e setVertexBuffer:vb offset:0 atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:n];[e endEncoding];
 MTLRenderPassDescriptor *cr=[MTLRenderPassDescriptor renderPassDescriptor];cr.colorAttachments[0].texture=color;cr.colorAttachments[0].loadAction=MTLLoadActionClear;cr.colorAttachments[0].storeAction=MTLStoreActionStore;cr.colorAttachments[0].clearColor=MTLClearColorMake(0.28,0.38,0.48,1);cr.depthAttachment.texture=depth;cr.depthAttachment.loadAction=MTLLoadActionClear;cr.depthAttachment.storeAction=MTLStoreActionStore;cr.depthAttachment.clearDepth=1.0;
 e=[cb renderCommandEncoderWithDescriptor:cr];if(!e)fail(@"scene encoder");[e setRenderPipelineState:scenePipe];[e setDepthStencilState:ds];[e setVertexBuffer:vb offset:0 atIndex:0];[e setFragmentTexture:tex atIndex:0];[e setFragmentTexture:shadow atIndex:1];[e setFragmentSamplerState:samp atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:n];[e endEncoding];
 MTLRenderPassDescriptor *ar=[MTLRenderPassDescriptor renderPassDescriptor];ar.colorAttachments[0].texture=ao;ar.colorAttachments[0].loadAction=MTLLoadActionClear;ar.colorAttachments[0].storeAction=MTLStoreActionStore;
 e=[cb renderCommandEncoderWithDescriptor:ar];[e setRenderPipelineState:aoPipe];[e setFragmentTexture:depth atIndex:0];[e setFragmentSamplerState:samp atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
 MTLRenderPassDescriptor *br=[MTLRenderPassDescriptor renderPassDescriptor];br.colorAttachments[0].texture=bloom;br.colorAttachments[0].loadAction=MTLLoadActionClear;br.colorAttachments[0].storeAction=MTLStoreActionStore;
 e=[cb renderCommandEncoderWithDescriptor:br];[e setRenderPipelineState:bloomPipe];[e setFragmentTexture:color atIndex:0];[e setFragmentSamplerState:samp atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
 MTLRenderPassDescriptor *fr=[MTLRenderPassDescriptor renderPassDescriptor];fr.colorAttachments[0].texture=out;fr.colorAttachments[0].loadAction=MTLLoadActionClear;fr.colorAttachments[0].storeAction=MTLStoreActionStore;
 e=[cb renderCommandEncoderWithDescriptor:fr];[e setRenderPipelineState:finalPipe];[e setFragmentTexture:color atIndex:0];[e setFragmentTexture:bloom atIndex:1];[e setFragmentTexture:ao atIndex:2];[e setFragmentSamplerState:samp atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
 [cb commit];[cb waitUntilCompleted];if(cb.status!=MTLCommandBufferStatusCompleted)fail([NSString stringWithFormat:@"GPU: %@",cb.error]);
 uint8_t *read=calloc(H,W*4);if(!read)fail(@"readback");[out getBytes:read bytesPerRow:W*4 fromRegion:MTLRegionMake2D(0,0,W,H) mipmapLevel:0];NSUInteger active=0;for(NSUInteger i=0;i<W*H;i++)if(read[i*4]>30||read[i*4+1]>30||read[i*4+2]>30)active++;free(read);
 printf("Resolucao: %lux%lu | geometria: %d vertices\n",(unsigned long)W,(unsigned long)H,n);
 printf("Passes: shadow map depth -> cena HDR/depth -> SSAO -> bloom -> composicao\n");
 printf("Efeitos: shadow mapping direcional, SSAO em tela, bloom e tone mapping\n");
 printf("Pixels ativos: %lu / %lu\n",(unsigned long)active,(unsigned long)(W*H));
 if(active<2500)fail(@"saida quase vazia");
 printf("PASS CINEMATIC 3: passes de sombra, profundidade, SSAO, bloom e composicao executados.\n");
 return 0;
}}
