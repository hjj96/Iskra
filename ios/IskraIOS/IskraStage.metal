#include <metal_stdlib>
using namespace metal;

// World units, linear scene depth, display-referred palette with HDR lights.
// Keep this layout in sync with SpatialUniforms, SpatialVertex and SpatialEdge.
struct Camera {
    float4 lens;     // focus (projected), reciprocal half-span
    float4 screen;   // target size, sin / cos of the camera inclination
    float4 grid;     // line palette, close-up edge scale
    float4 levels;   // bloom gain, exposure, floor scale, transparent background
    float4 lamp;     // source xy, radius, signed power
};
struct Face { float4 point; float4 paint; };
struct Edge { float4 start; float4 finish; float4 paint; };
struct Surface {
    float4 clip [[position]];
    float4 color;
    float3 world;
    float deck [[flat]];
};
struct Quad {
    float4 clip [[position]];
    float2 uv;
};

inline float4 iskraProject(float3 p, constant Camera& camera, float lift) {
    const float s = camera.screen.z;
    const float c = camera.screen.w;
    const float2 relative = float2(p.x, p.y*s + p.z*c) - camera.lens.xy;
    // Translate depth with the focus to support expeditions far from (0,0).
    const float depth = (camera.lens.y / s - p.y)*c + p.z*s + lift;
    return float4(relative*camera.lens.zw, 0.5f-depth/16000.0f, 1);
}

vertex Surface iskraFace(uint i [[vertex_id]], const device Face* faces [[buffer(0)]],
                         constant Camera& camera [[buffer(1)]]) {
    const Face face=faces[i];
    Surface o;
    o.clip=iskraProject(face.point.xyz,camera,0);
    // The deck is the backdrop even on the first frame of a sub-floor
    // assembly. Actual marks on the floor still use physical scene depth.
    if (face.point.w>0.5f) o.clip.z=0.999f;
    o.color=face.paint;
    o.world=face.point.xyz;
    o.deck=face.point.w;
    return o;
}

vertex Surface iskraRim(uint corner [[vertex_id]], uint i [[instance_id]],
                        const device Edge* edges [[buffer(0)]],constant Camera& camera [[buffer(1)]]) {
    const Edge e=edges[i];
    const bool end=corner==1 || corner==2 || corner==4;
    const float side=corner==2 || corner==4 || corner==5 ? 1.0f : -1.0f;
    const float bias=e.finish.w * camera.grid.w;
    const float4 a=iskraProject(e.start.xyz,camera,bias);
    const float4 b=iskraProject(e.finish.xyz,camera,bias);
    const float2 delta=(b.xy-a.xy)*camera.screen.xy;
    const float2 direction=delta * rsqrt(max(dot(delta,delta),0.00001f));
    const float2 stretch=direction*(end ? 0.55f:-0.55f)+float2(-direction.y,direction.x)*side;
    const float units=camera.screen.x*camera.lens.z*0.5f;
    const float width=clamp(e.start.w*units*camera.grid.w, 1.05f, max(3.0f,units*2.35f));
    Surface o;
    o.clip=end ? b:a;
    o.clip.xy+=stretch*width/camera.screen.xy;
    o.color=e.paint;
    o.world=end ? e.finish.xyz:e.start.xyz;
    o.deck=0;
    return o;
}

constexpr sampler smoothInk(coord::normalized, address::clamp_to_edge, filter::linear);

struct Umbra {
    float4 clip [[position]];
    float strength;
};

// Project the already posed vertices away from the very same key light
// used in the authoring rigs (-0.42, -0.55, 0.72). The highest coverage
// wins, so overlapping leg panels never darken each other more than once.
vertex Umbra iskraCaster(uint i [[vertex_id]], const device Face* faces [[buffer(0)]],
                         constant Camera& camera [[buffer(1)]]) {
    const float4 p = faces[i].point;
    const float2 footprint = p.xy + max(0.0f,p.z) * float2(0.42f,0.55f) / 0.72f;
    const float density = p.w > 0.5f ? 0.0f : clamp(1.04f - p.z*0.0074f, 0.26f, 1.0f);
    return { iskraProject(float3(footprint,0.0f),camera,0.0f), density };
}

fragment half4 iskraShadow(Umbra in [[stage_in]]) {
    return half4(half(in.strength),0.0h,0.0h,1.0h);
}

// Analytical antialiasing keeps the blueprint locked to the ground during
// camera pans and cinematic zooms. No raster tile or screen-space reticle.
inline float2 iskraGrid(float2 xy,float interval,float radius) {
    const float2 d=abs(fract(xy/interval+0.5f)-0.5f)*interval;
    const float2 footprint=max(fwidth(xy),float2(0.001f));
    return saturate((float2(radius)-d)/footprint+0.5f);
}

fragment half4 iskraSurface(Surface in [[stage_in]],constant Camera& camera [[buffer(1)]],
                            texture2d<half> shadow [[texture(0)]]) {
    float4 c=in.color;
    if (in.deck>0.5f) {
        const float2 xy=float2(in.world.x,in.world.y*camera.screen.z/camera.levels.z);
        const float2 uv=2.0f*in.clip.xy/camera.screen.xy-1.0f;
        const float2 minor=iskraGrid(xy,32,0.22f);
        const float2 major=iskraGrid(xy,128,0.48f);
        const float2 tick=iskraGrid(xy,128,3.8f);
        const float node=major.x*tick.y+major.y*tick.x;
        const float line=0.21f*max(minor.x,minor.y)+0.58f*max(major.x,major.y)+0.38f*node;
        const float horizon=0.95f-0.18f*uv.y;
        const float pool=1.0f-smoothstep(0.0f,1.3f,dot(uv,uv));
        const float3 blue=camera.grid.rgb;
        c.rgb=c.rgb*(0.62f+0.34f*pool)*horizon+blue*(0.055f*pool+line);
        const float2 local=(in.world.xy-camera.lamp.xy)*float2(1.0f,0.71f)/max(camera.lamp.z,1.0f);
        const float spill=saturate(1.0f-dot(local,local));
        const float3 tint=camera.lamp.w<0.0f ? float3(1.0f,0.54f,0.19f) : float3(0.18f,0.68f,1.0f);
        c.rgb+=tint*(abs(camera.lamp.w)*spill*spill);
        // Only the floor receives shadows. Danger markings, projectiles
        // and outlines retain their original contrast even under a boss.
        const float2 pos=in.clip.xy/camera.screen.xy;
        const float2 d=clamp(camera.lens.z*camera.screen.x*0.36f,0.8f,4.0f)/camera.screen.xy;
        const float2 other=float2(d.x,-d.y);
        half shade=0.36h*shadow.sample(smoothInk,pos).r;
        shade+=0.16h*(shadow.sample(smoothInk,pos+d).r+shadow.sample(smoothInk,pos-d).r+
                       shadow.sample(smoothInk,pos+other).r+shadow.sample(smoothInk,pos-other).r);
        c.rgb*=1.0f-0.77f*float(shade);
    }
    const float k=saturate(c.a);
    return half4(half3(c.rgb*k),half(k));
}

vertex Quad iskraFull(uint i [[vertex_id]]) {
    const float2 uv=float2((i<<1)&2,i&2);
    return { float4(uv*float2(2,-2)+float2(-1,1),0,1),uv };
}


inline half3 iskraBright(half3 color) {
    const half peak=max(color.r,max(color.g,color.b));
    return min(color,half3(3.8h))*smoothstep(0.75h,1.58h,peak);
}

fragment half4 iskraExtract(Quad q [[stage_in]],texture2d<half> color [[texture(0)]]) {
    const float2 step=1.0f/float2(color.get_width(),color.get_height());
    const float2 twist=float2(step.x,-step.y);
    const half3 a=iskraBright(color.sample(smoothInk,q.uv-step).rgb);
    const half3 b=iskraBright(color.sample(smoothInk,q.uv+step).rgb);
    const half3 c=iskraBright(color.sample(smoothInk,q.uv-twist).rgb);
    const half3 d=iskraBright(color.sample(smoothInk,q.uv+twist).rgb);
    return half4((a+b+c+d)*0.25h,1);
}

fragment half4 iskraSpread(Quad q [[stage_in]],texture2d<half> source [[texture(0)]],
                           constant float2& step [[buffer(0)]]) {
    half3 sum=source.sample(smoothInk,q.uv).rgb*0.227027h;
    const float2 u=step*1.384615f, v=step*3.230769f;
    sum+=(source.sample(smoothInk,q.uv-u).rgb+source.sample(smoothInk,q.uv+u).rgb)*0.316216h;
    sum+=(source.sample(smoothInk,q.uv-v).rgb+source.sample(smoothInk,q.uv+v).rgb)*0.070270h;
    return half4(sum,1);
}

fragment half4 iskraFinish(Quad q [[stage_in]],texture2d<half> color [[texture(0)]],
                           texture2d<half> bloom [[texture(1)]],constant Camera& camera [[buffer(1)]]) {
    const half4 scene=color.sample(smoothInk,q.uv);
    const half3 haze=bloom.sample(smoothInk,q.uv).rgb*half(camera.levels.x);
    const half3 lit=scene.rgb*half(camera.levels.y)+haze;
    const half peak=saturate(max(lit.r,max(lit.g,lit.b)));
    const half alpha=camera.levels.w>0.5f ? max(scene.a,peak):1.0h;
    return half4(saturate(lit),alpha);
}
