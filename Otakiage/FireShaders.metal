#include <metal_stdlib>
using namespace metal;
struct FireUniforms { float time; float intensity; float aspect; float padding; };
struct FireVertex { float4 position [[position]]; float2 uv; };
vertex FireVertex fireVertex(uint id [[vertex_id]]) {
    const float2 p[] = {float2(-1,-1), float2(3,-1), float2(-1,3)};
    FireVertex v;
    v.position = float4(p[id],0,1);
    v.uv = float2(p[id].x * .5 + .5, .5 - p[id].y * .5);
    return v;
}
float4 fireFrame(texture2d<float> atlas, float2 uv, float frame) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    uint index = min(uint(frame), 47u);
    float2 pixel = float2(index % 8, index / 8) * float2(320,384);
    float2 at = (pixel + .5 + clamp(uv,0.0,1.0) * float2(319,383)) / float2(2560,2304);
    float4 color = atlas.sample(s, at);
    // MTKTextureLoader supplies straight alpha; premultiply before interpolation/blending.
    color.rgb *= color.a;
    return color;
}
fragment float4 fireFragment(FireVertex v [[stage_in]], texture2d<float> atlas [[texture(0)]],
                            constant FireUniforms &u [[buffer(0)]]) {
    float2 uv = v.uv;
    float imageAspect = 320.0 / 384.0;
    float scale = mix(.88, 1.0, u.intensity);
    if (u.aspect > imageAspect) uv.x = (uv.x-.5) * u.aspect/imageAspect+.5;
    else uv.y = (uv.y-.88) * imageAspect/u.aspect+.88;
    uv = float2((uv.x-.5)/scale+.5, (uv.y-.88)/scale+.88);
    if (any(uv < 0.0) || any(uv > 1.0)) return float4(0);
    // Overlap the first eight frames with the ending for a seamless loop.
    float frame = 8.0 + fmod(u.time * 24.0, 40.0);
    float4 color = mix(fireFrame(atlas,uv,floor(frame)),
                       fireFrame(atlas,uv,min(floor(frame)+1.0,47.0)), fract(frame));
    if (frame >= 40.0) {
        float start = frame-40.0;
        float4 beginning = mix(fireFrame(atlas,uv,floor(start)),
                               fireFrame(atlas,uv,floor(start)+1.0), fract(start));
        color = mix(color, beginning, smoothstep(0.0,8.0,start));
    }
    color.rgb *= mix(.85,1.12,u.intensity);
    return color;
}
