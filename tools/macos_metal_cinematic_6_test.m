#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <mach/mach_time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void fail(NSString *s) {
    fprintf(stderr, "FAIL CINEMATIC 6: %s\n", s.UTF8String);
    exit(1);
}
static double clockSeconds(void) {
    static mach_timebase_info_data_t info;
    if (!info.denom) mach_timebase_info(&info);
    return (double)mach_absolute_time() * (double)info.numer / (double)info.denom / 1e9;
}
static id<MTLTexture> makeTexture(id<MTLDevice> gpu, MTLPixelFormat format,
                                  NSUInteger w, NSUInteger h, MTLTextureUsage usage,
                                  MTLStorageMode storage) {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                                  width:w height:h mipmapped:NO];
    d.usage = usage;
    d.storageMode = storage;
    id<MTLTexture> t = [gpu newTextureWithDescriptor:d];
    if (!t) fail([NSString stringWithFormat:@"falha ao alocar textura %lux%lu", (unsigned long)w, (unsigned long)h]);
    return t;
}
static void fullscreen(id<MTLRenderCommandEncoder> e, id<MTLRenderPipelineState> p,
                       id<MTLTexture> input0, id<MTLTexture> input1,
                       id<MTLSamplerState> sampler, uint32_t frame) {
    [e setRenderPipelineState:p];
    if (input0) [e setFragmentTexture:input0 atIndex:0];
    if (input1) [e setFragmentTexture:input1 atIndex:1];
    if (sampler) [e setFragmentSamplerState:sampler atIndex:0];
    [e setFragmentBytes:&frame length:sizeof(frame) atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
}
static void pass(id<MTLRenderCommandEncoder> e, id<MTLRenderPipelineState> p,
                 id<MTLTexture> a, id<MTLTexture> b, id<MTLSamplerState> s, uint32_t frame) {
    fullscreen(e,p,a,b,s,frame);
    [e endEncoding];
}
int main(void) {
 @autoreleasepool {
    id<MTLDevice> gpu=nil;
    for(id<MTLDevice> d in MTLCopyAllDevices()) if([d.name containsString:@"RTX 3050"]){gpu=d;break;}
    if(!gpu) fail(@"RTX 3050 nao encontrada");
    id<MTLCommandQueue> queue=[gpu newCommandQueue];
    if(!queue) fail(@"command queue indisponivel");
    printf("GPU: %s\n",gpu.name.UTF8String);

    const char *msl =
    "#include <metal_stdlib>\nusing namespace metal;\n"
    "struct O{float4 pos [[position]];float2 uv;};\n"
    "vertex O fs_vs(uint id [[vertex_id]]){float2 p[3]={float2(-1,-1),float2(3,-1),float2(-1,3)};O o;o.pos=float4(p[id],0,1);o.uv=(p[id]+1.0)*0.5;return o;}\n"
    "float sceneSDF(float3 p){float sphere=length(p-float3(0.0,0.0,2.4))-0.82;float3 q=abs(p-float3(0.85,-0.15,3.1))-float3(0.48);float box=length(max(q,0.0))+min(max(q.x,max(q.y,q.z)),0.0);float floorD=p.y+0.88;return min(min(sphere,box),floorD);}\n"
    "fragment float depth_fs(O i [[stage_in]],constant uint& frame [[buffer(0)]]){float2 uv=i.uv*2.0-1.0;float t=float(frame)*0.018;float3 ro=float3(0,0,-1.8);float3 rd=normalize(float3(uv.x*1.18,uv.y*0.78,1.35));float z=0.0;float hit=0.0;for(uint k=0;k<40;k++){float3 p=ro+rd*z;p.x+=sin(t)*0.08;float d=sceneSDF(p);if(d<0.003){hit=1.0;break;}z+=clamp(d*0.72,0.012,0.22);if(z>8.0)break;}return hit>0.5?clamp(z/8.0,0.0,1.0):1.0;}\n"
    "fragment float4 scene_fs(O i [[stage_in]],texture2d<float> depth [[texture(0)]],texture2d<float> albedo [[texture(1)]],texture2d<float> normalMap [[texture(2)]],sampler smp [[sampler(0)]],constant uint& frame [[buffer(0)]]){float d=depth.sample(smp,i.uv).r;float2 texUV=i.uv*7.0+float2(float(frame)*0.002,0);float3 base=albedo.sample(smp,texUV).rgb;float3 n=normalize(normalMap.sample(smp,texUV).xyz*2.0-1.0);float2 px=1.0/float2(depth.get_width(),depth.get_height());float edge=abs(depth.sample(smp,i.uv+float2(px.x,0)).r-d)+abs(depth.sample(smp,i.uv+float2(0,px.y)).r-d);float shadow=1.0-smoothstep(0.004,0.055,edge)*0.42;float3 L=normalize(float3(-0.45,0.72,-0.5));float diff=max(dot(n,L),0.0);float spec=pow(max(dot(reflect(-L,n),float3(0,0,-1)),0.0),32.0);float fog=smoothstep(0.2,1.0,d);float3 c=base*(0.16+1.35*diff)*shadow+float3(1.0,0.58,0.28)*spec*0.75;c=mix(c,float3(0.09,0.14,0.22),fog*0.65);if(d>=0.999)c=float3(0.025,0.045,0.075);return float4(c,1);}\n"
    "fragment float4 ao_fs(O i [[stage_in]],texture2d<float> depth [[texture(0)]],sampler smp [[sampler(0)]]){float2 px=1.0/float2(depth.get_width(),depth.get_height());float center=depth.sample(smp,i.uv).r;float occ=0.0;for(uint k=0;k<16;k++){float a=6.2831853*(float(k)/16.0);float radius=(k<8?2.0:5.0);float2 off=float2(cos(a),sin(a))*px*radius;float sampleD=depth.sample(smp,i.uv+off).r;occ+=((center<0.999&&sampleD+0.002<center)?1.0:0.0)*(1.0-float(k%8)*0.055);}float ao=clamp(1.0-occ*0.047,0.48,1.0);return float4(ao,ao,ao,1);}\n"
    "fragment float4 bloom_fs(O i [[stage_in]],texture2d<float> src [[texture(0)]],sampler smp [[sampler(0)]]){float2 px=1.0/float2(src.get_width(),src.get_height());float3 sum=0;float weight=0;for(int y=-3;y<=3;y++)for(int x=-3;x<=3;x++){float3 c=src.sample(smp,i.uv+float2(x,y)*px*1.4).rgb;float lum=max(max(c.r,c.g),c.b);float w=max(lum-0.62,0.0)/(1.0+0.12*float(x*x+y*y));sum+=c*w;weight+=w;}return float4(sum/max(weight,0.0001),1);}\n"
    "fragment float4 final_fs(O i [[stage_in]],texture2d<float> scene [[texture(0)]],texture2d<float> bloom [[texture(1)]],texture2d<float> ao [[texture(2)]],sampler smp [[sampler(0)]]){float3 c=scene.sample(smp,i.uv).rgb+bloom.sample(smp,i.uv).rgb*0.72;c*=ao.sample(smp,i.uv).r;c=1.0-exp(-c*1.35);c=pow(max(c,0.0),float3(1.0/2.2));float2 q=i.uv-0.5;float v=clamp(1.0-dot(q,q)*0.75,0.35,1.0);return float4(c*v,1);}\n";

    NSError *err=nil;
    id<MTLLibrary> lib=[gpu newLibraryWithSource:[NSString stringWithUTF8String:msl] options:nil error:&err];
    if(!lib) fail([NSString stringWithFormat:@"compilacao MSL: %@",err]);
    id<MTLFunction> vs=[lib newFunctionWithName:@"fs_vs"];
    id<MTLFunction> df=[lib newFunctionWithName:@"depth_fs"];
    id<MTLFunction> sf=[lib newFunctionWithName:@"scene_fs"];
    id<MTLFunction> af=[lib newFunctionWithName:@"ao_fs"];
    id<MTLFunction> bf=[lib newFunctionWithName:@"bloom_fs"];
    id<MTLFunction> ff=[lib newFunctionWithName:@"final_fs"];
    if(!vs||!df||!sf||!af||!bf||!ff) fail(@"funcao MSL ausente");

    MTLRenderPipelineDescriptor *pd=[MTLRenderPipelineDescriptor new];
    pd.vertexFunction=vs; pd.colorAttachments[0].pixelFormat=MTLPixelFormatR32Float;
    id<MTLRenderPipelineState> depthPipe=[gpu newRenderPipelineStateWithDescriptor:pd error:&err];
    if(!depthPipe) fail([NSString stringWithFormat:@"depth pipeline: %@",err]);
    pd=[MTLRenderPipelineDescriptor new];pd.vertexFunction=vs;pd.fragmentFunction=sf;pd.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA16Float;
    id<MTLRenderPipelineState> scenePipe=[gpu newRenderPipelineStateWithDescriptor:pd error:&err];
    if(!scenePipe) fail([NSString stringWithFormat:@"scene pipeline: %@",err]);
    pd=[MTLRenderPipelineDescriptor new];pd.vertexFunction=vs;pd.fragmentFunction=af;pd.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> aoPipe=[gpu newRenderPipelineStateWithDescriptor:pd error:&err];
    if(!aoPipe) fail([NSString stringWithFormat:@"SSAO pipeline: %@",err]);
    pd=[MTLRenderPipelineDescriptor new];pd.vertexFunction=vs;pd.fragmentFunction=bf;pd.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA16Float;
    id<MTLRenderPipelineState> bloomPipe=[gpu newRenderPipelineStateWithDescriptor:pd error:&err];
    if(!bloomPipe) fail([NSString stringWithFormat:@"bloom pipeline: %@",err]);
    pd=[MTLRenderPipelineDescriptor new];pd.vertexFunction=vs;pd.fragmentFunction=ff;pd.colorAttachments[0].pixelFormat=MTLPixelFormatRGBA8Unorm;
    id<MTLRenderPipelineState> finalPipe=[gpu newRenderPipelineStateWithDescriptor:pd error:&err];
    if(!finalPipe) fail([NSString stringWithFormat:@"final pipeline: %@",err]);

    const NSUInteger TW=1024,TH=1024;
    id<MTLTexture> albedo=makeTexture(gpu,MTLPixelFormatRGBA8Unorm,TW,TH,MTLTextureUsageShaderRead,MTLStorageModeShared);
    id<MTLTexture> normal=makeTexture(gpu,MTLPixelFormatRGBA8Unorm,TW,TH,MTLTextureUsageShaderRead,MTLStorageModeShared);
    NSMutableData *aData=[NSMutableData dataWithLength:TW*TH*4];
    NSMutableData *nData=[NSMutableData dataWithLength:TW*TH*4];
    uint8_t *ap=aData.mutableBytes,*np=nData.mutableBytes;
    for(NSUInteger y=0;y<TH;y++)for(NSUInteger x=0;x<TW;x++){
      NSUInteger k=(y*TW+x)*4;uint8_t checker=((x/32+y/32)&1)?1:0;
      ap[k]=checker?170:75;ap[k+1]=checker?112:68;ap[k+2]=checker?62:115;ap[k+3]=255;
      np[k]=128+(int)(18*sin((double)x*0.035));np[k+1]=128+(int)(18*cos((double)y*0.031));np[k+2]=250;np[k+3]=255;
    }
    [albedo replaceRegion:MTLRegionMake2D(0,0,TW,TH) mipmapLevel:0 withBytes:ap bytesPerRow:TW*4];
    [normal replaceRegion:MTLRegionMake2D(0,0,TW,TH) mipmapLevel:0 withBytes:np bytesPerRow:TW*4];
    MTLSamplerDescriptor *sd=[MTLSamplerDescriptor new];sd.minFilter=MTLSamplerMinMagFilterLinear;sd.magFilter=MTLSamplerMinMagFilterLinear;sd.sAddressMode=MTLSamplerAddressModeRepeat;sd.tAddressMode=MTLSamplerAddressModeRepeat;
    id<MTLSamplerState> sampler=[gpu newSamplerStateWithDescriptor:sd];if(!sampler)fail(@"sampler");

    const uint32_t widths[]={640,1280,1920,2560,3840},heights[]={360,720,1080,1440,2160};
    const uint32_t warmup=1,frames=3;
    printf("CINEMATIC 6: cena procedural 3D + mapas 1024x1024 + 5 passes\n");
    printf("Passes: depth/ray scene -> iluminacao/texturas -> SSAO 16 amostras -> bloom 7x7 -> tone mapping\n");
    printf("Medicao inclui envio e espera da GPU; nao representa FPS de jogos.\n");

    for(uint32_t r=0;r<5;r++){
      NSUInteger w=widths[r],h=heights[r];
      id<MTLTexture> depth=makeTexture(gpu,MTLPixelFormatR32Float,w,h,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead,MTLStorageModePrivate);
      id<MTLTexture> scene=makeTexture(gpu,MTLPixelFormatRGBA16Float,w,h,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead,MTLStorageModePrivate);
      id<MTLTexture> ao=makeTexture(gpu,MTLPixelFormatRGBA8Unorm,w,h,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead,MTLStorageModePrivate);
      id<MTLTexture> bloom=makeTexture(gpu,MTLPixelFormatRGBA16Float,w,h,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead,MTLStorageModePrivate);
      id<MTLTexture> output=makeTexture(gpu,MTLPixelFormatRGBA8Unorm,w,h,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead,MTLStorageModeShared);

      double times[3],totalStart=clockSeconds();
      for(uint32_t f=0;f<warmup+frames;f++){
        id<MTLCommandBuffer> cb=[queue commandBuffer];if(!cb)fail(@"command buffer");
        double start=clockSeconds();
        MTLRenderPassDescriptor *rp=[MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture=depth;rp.colorAttachments[0].loadAction=MTLLoadActionClear;rp.colorAttachments[0].storeAction=MTLStoreActionStore;rp.colorAttachments[0].clearColor=MTLClearColorMake(1,1,1,1);
        id<MTLRenderCommandEncoder> e=[cb renderCommandEncoderWithDescriptor:rp];if(!e)fail(@"depth encoder");
        pass(e,depthPipe,nil,nil,nil,f);
        rp=[MTLRenderPassDescriptor renderPassDescriptor];rp.colorAttachments[0].texture=scene;rp.colorAttachments[0].loadAction=MTLLoadActionClear;rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        e=[cb renderCommandEncoderWithDescriptor:rp];if(!e)fail(@"scene encoder");
        [e setRenderPipelineState:scenePipe];[e setFragmentTexture:depth atIndex:0];[e setFragmentTexture:albedo atIndex:1];[e setFragmentTexture:normal atIndex:2];[e setFragmentSamplerState:sampler atIndex:0];[e setFragmentBytes:&f length:sizeof(f) atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
        rp=[MTLRenderPassDescriptor renderPassDescriptor];rp.colorAttachments[0].texture=ao;rp.colorAttachments[0].loadAction=MTLLoadActionClear;rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        e=[cb renderCommandEncoderWithDescriptor:rp];if(!e)fail(@"SSAO encoder");pass(e,aoPipe,depth,nil,sampler,f);
        rp=[MTLRenderPassDescriptor renderPassDescriptor];rp.colorAttachments[0].texture=bloom;rp.colorAttachments[0].loadAction=MTLLoadActionClear;rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        e=[cb renderCommandEncoderWithDescriptor:rp];if(!e)fail(@"bloom encoder");pass(e,bloomPipe,scene,nil,sampler,f);
        rp=[MTLRenderPassDescriptor renderPassDescriptor];rp.colorAttachments[0].texture=output;rp.colorAttachments[0].loadAction=MTLLoadActionClear;rp.colorAttachments[0].storeAction=MTLStoreActionStore;
        e=[cb renderCommandEncoderWithDescriptor:rp];if(!e)fail(@"composite encoder");
        [e setRenderPipelineState:finalPipe];[e setFragmentTexture:scene atIndex:0];[e setFragmentTexture:bloom atIndex:1];[e setFragmentTexture:ao atIndex:2];[e setFragmentSamplerState:sampler atIndex:0];[e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];[e endEncoding];
        [cb commit];[cb waitUntilCompleted];if(cb.status!=MTLCommandBufferStatusCompleted)fail([NSString stringWithFormat:@"GPU command: %@",cb.error]);
        if(f>=warmup)times[f-warmup]=(clockSeconds()-start)*1000.0;
      }
      double total=clockSeconds()-totalStart,sum=0,min=times[0],max=times[0];
      for(int i=0;i<3;i++){sum+=times[i];if(times[i]<min)min=times[i];if(times[i]>max)max=times[i];}
      printf("\n%lux%lu | media %.3f ms/frame | FPS equivalente %.2f | min %.3f | max %.3f | total %.3f s\n",
        (unsigned long)w,(unsigned long)h,sum/3,1000.0/(sum/3),min,max,total);
      if(w==3840){
        size_t bytes=(size_t)w*h*4;NSMutableData *raw=[NSMutableData dataWithLength:bytes];
        [output getBytes:raw.mutableBytes bytesPerRow:w*4 fromRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0];
        NSString *path=[[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"cinematic6_4k.ppm"];
        FILE *file=fopen(path.fileSystemRepresentation,"wb");if(!file)fail(@"nao foi possivel salvar imagem 4K");
        fprintf(file,"P6\n%lu %lu\n255\n",(unsigned long)w,(unsigned long)h);
        uint8_t *px=raw.mutableBytes;NSMutableData *rgb=[NSMutableData dataWithLength:(size_t)w*h*3];uint8_t *dst=rgb.mutableBytes;for(size_t i=0;i<(size_t)w*h;i++){dst[i*3]=px[i*4];dst[i*3+1]=px[i*4+1];dst[i*3+2]=px[i*4+2];}fwrite(dst,1,rgb.length,file);
        fclose(file);
        printf("Imagem 4K salva: %s\n",path.UTF8String);
      }
    }
    printf("\nPASS CINEMATIC 6: pipeline multipass concluido nas cinco resolucoes.\n");
    return 0;
 }
}
