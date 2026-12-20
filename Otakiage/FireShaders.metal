#include <metal_stdlib>
using namespace metal;

// MARK: - 共有構造体（FireTypes.swift と同じレイアウト）

struct FrameUniforms {
    float4x4 viewProj;
    float4x4 invViewProj;
    float4 camPos;      // xyz
    float4 light;       // xyz: 炎の光の位置, w: 明るさ
    float4 domainMin;
    float4 domainSize;
    float4 misc;        // x: 時間, y: 露出, z: レイマーチのステップ, w: フレーム番号
    float4 viewport;    // xy: 描画サイズ, z: 投影スケール
};

constexpr sampler linearZero(filter::linear, address::clamp_to_zero, coord::normalized);
constexpr sampler linearEdge(filter::linear, address::clamp_to_edge, coord::normalized);
constexpr sampler linearRepeat(filter::linear, address::repeat, coord::normalized);
constexpr sampler nearestEdge(filter::nearest, address::clamp_to_edge, coord::normalized);
constexpr sampler mipRepeat(filter::linear, mip_filter::linear, address::repeat, coord::normalized);

// MARK: - ノイズ（起動時に一度だけ64^3のタイル可能なFBMを生成）

static inline float latticeHash(int3 c, int period) {
    c = ((c % period) + period) % period;
    uint h = uint(c.x) * 73856093u ^ uint(c.y) * 19349663u ^ uint(c.z) * 83492791u;
    h = (h ^ (h >> 13)) * 1274126177u;
    h ^= h >> 16;
    return float(h & 0xffffu) / 65535.0;
}

static inline float valueNoise(float3 p, int period) {
    int3 i = int3(floor(p));
    float3 f = fract(p);
    float3 u = f * f * (3.0 - 2.0 * f);
    float n000 = latticeHash(i + int3(0, 0, 0), period);
    float n100 = latticeHash(i + int3(1, 0, 0), period);
    float n010 = latticeHash(i + int3(0, 1, 0), period);
    float n110 = latticeHash(i + int3(1, 1, 0), period);
    float n001 = latticeHash(i + int3(0, 0, 1), period);
    float n101 = latticeHash(i + int3(1, 0, 1), period);
    float n011 = latticeHash(i + int3(0, 1, 1), period);
    float n111 = latticeHash(i + int3(1, 1, 1), period);
    return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
               mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}

kernel void generateNoise(texture3d<float, access::write> out [[texture(0)]],
                          uint3 gid [[thread_position_in_grid]]) {
    if (any(gid >= uint3(out.get_width(), out.get_height(), out.get_depth()))) return;
    float3 p = float3(gid) / float(out.get_width());
    float n = 0.0, a = 0.5, total = 0.0;
    for (int o = 0; o < 5; o++) {
        int period = 4 << o;
        n += a * valueNoise(p * float(period), period);
        total += a;
        a *= 0.5;
    }
    // 値ノイズのFBMは中央に寄るので 0..1 に広げる
    float v = saturate((n / total - 0.5) * 2.2 + 0.5);
    out.write(float4(v), gid);
}

// MARK: - 描画：炎の光

static inline float3 fireLight(float3 worldPos, float3 normal, constant FrameUniforms& u) {
    float3 L = u.light.xyz - worldPos;
    float d2 = dot(L, L);
    L *= rsqrt(d2);
    float ndl = saturate(dot(normal, L) * 0.65 + 0.35);
    float3 fireColor = float3(1.0, 0.42, 0.12);
    float3 moon = float3(0.018, 0.024, 0.045) * saturate(normal.y * 0.5 + 0.5);
    return fireColor * u.light.w * ndl / (d2 + 0.35) + moon;
}

// MARK: - 薪

struct MeshVertex {
    packed_float3 position;
    packed_float3 normal;
    packed_float2 uv;
};

struct MeshOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
};

vertex MeshOut logsVertex(const device MeshVertex* vertices [[buffer(0)]],
                          constant FrameUniforms& u [[buffer(1)]],
                          uint vid [[vertex_id]]) {
    MeshVertex v = vertices[vid];
    MeshOut out;
    out.world = float3(v.position);
    out.position = u.viewProj * float4(out.world, 1.0);
    out.normal = float3(v.normal);
    out.uv = float2(v.uv);
    return out;
}

fragment float4 logsFragment(MeshOut in [[stage_in]],
                             constant FrameUniforms& u [[buffer(0)]],
                             texture2d<float> albedo [[texture(0)]],
                             texture3d<float> noise [[texture(1)]]) {
    float3 a = albedo.sample(mipRepeat, in.uv).rgb;
    float3 N = normalize(in.normal);
    float time = u.misc.x;

    // 火に近いところは焦げて、熾火（おきび）が明滅する
    float nearFire = saturate(1.0 - length(in.world - float3(0.0, 0.05, 0.0)) / 0.95);
    float charN = noise.sample(linearRepeat, in.world * 0.9).x;
    float charred = saturate(nearFire * 1.4 - charN * 0.4);
    a = mix(a, a * 0.3, charred);

    float3 col = a * fireLight(in.world, N, u);

    float crack = noise.sample(linearRepeat, in.world * 1.6 + float3(0.0, 0.0, time * 0.01)).x;
    float pulse = noise.sample(linearRepeat, in.world * 0.5 + float3(time * 0.12, time * 0.05, 0.0)).x;
    float ember = smoothstep(0.58, 0.8, crack) * charred * (0.35 + 1.3 * pulse);
    col += float3(1.0, 0.2, 0.025) * ember * (1.2 + u.light.w * 0.35);
    return float4(col, 1.0);
}

// MARK: - 全画面

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

static inline float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float3 rayDir(float2 uv, constant FrameUniforms& u) {
    float2 ndc = float2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
    float4 farH = u.invViewProj * float4(ndc, 1.0, 1.0);
    return normalize(farH.xyz / farH.w - u.camPos.xyz);
}

// Blenderの「煙ドメインマテリアル」の色ランプを元にした炎の色
// レイマーチングで炎の体積を描く（半解像度）
fragment float4 volumeFragment(FSOut in [[stage_in]],
                               constant FrameUniforms& u [[buffer(0)]],
                               texture3d<float> scal [[texture(0)]],
                               texture3d<float> noise [[texture(1)]],
                               depth2d<float> depth [[texture(2)]]) {
    float3 ro = u.camPos.xyz;
    float3 rd = rayDir(in.uv, u);

    float d = depth.sample(nearestEdge, in.uv);
    float tScene = 1e9;
    if (d < 1.0) {
        float2 ndc = float2(in.uv.x * 2.0 - 1.0, 1.0 - in.uv.y * 2.0);
        float4 sH = u.invViewProj * float4(ndc, d, 1.0);
        tScene = length(sH.xyz / sH.w - ro);
    }

    float3 bmin = u.domainMin.xyz;
    float3 bmax = bmin + u.domainSize.xyz;
    float3 inv = 1.0 / rd;
    float3 t0 = (bmin - ro) * inv, t1 = (bmax - ro) * inv;
    float3 tn = min(t0, t1), tf = max(t0, t1);
    float tmin = max(max(max(tn.x, tn.y), tn.z), 0.0);
    float tmax = min(min(min(tf.x, tf.y), tf.z), tScene);
    if (tmax <= tmin) return float4(0.0, 0.0, 0.0, 1.0);

    float stepLen = u.misc.z;
    float time = u.misc.x;
    float t = tmin + hash12(in.position.xy + fract(u.misc.w * 0.618) * 97.0) * stepLen;
    float T = 1.0;
    float3 L = float3(0.0);


    for (int i = 0; i < 180 && t < tmax; i++, t += stepLen) {
        float3 p = ro + rd * t;
        float4 s = scal.sample(linearZero, (p - bmin) / u.domainSize.xyz);
        float flame = s.r, smoke = s.g, heat = s.b * 2.0;
        if (heat < .77954 && flame + smoke < .003) continue;
        float3 generated = (p-bmin)/u.domainSize.xyz;
        float n = noise.sample(linearRepeat, generated*2.0 + float3(0,time/4.0,0)).x;
        float strength = saturate((heat-.77954)/(1.0-.77954)) * saturate((n-.375)/.625) * 50.0;
        float3 tint = mix(float3(.55846,.46787,.00292),float3(.53828,.12109,.00294),
                          saturate((heat-.09091)/(.52273-.09091)));
        float3 emission = tint * strength;
        float sigma = smoke * 1.6 + flame * .6;
        float trans = exp(-sigma * stepLen);
        // 区間内で吸収と発光を積分
        float3 contrib = sigma > 1e-4 ? emission * (1.0 - trans) / sigma : emission * stepLen;
        L += T * contrib;
        T *= trans;
        if (T < 0.01) break;
    }
    return float4(L, T);
}

static inline float3 acesFilm(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

fragment float4 compositeFragment(FSOut in [[stage_in]],
                                  constant FrameUniforms& u [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> vol [[texture(1)]],
                                  depth2d<float> depth [[texture(2)]]) {
    float d = depth.sample(nearestEdge, in.uv);
    float3 c = scene.sample(nearestEdge, in.uv).rgb;
    float4 v = vol.sample(linearEdge, in.uv);
    c = c * v.a + v.rgb;

    // 炎のまわりのにじみ（簡易ブルーム）
    float aspect = u.viewport.x / u.viewport.y;
    float3 glow = float3(0.0);
    for (int i = 0; i < 12; i++) {
        float ang = float(i) * 0.5236 + 0.3;
        float2 dir = float2(cos(ang), sin(ang) * aspect);
        glow += vol.sample(linearEdge, in.uv + dir * 0.018).rgb;
        glow += vol.sample(linearEdge, in.uv + dir * 0.05).rgb * 0.6;
    }
    c += glow / 12.0 * 0.12;

    c = acesFilm(c * u.misc.y);
    float alpha = d < 1.0 ? 1.0 : max(1.0-v.a, max(c.r,max(c.g,c.b)));
    return float4(c,alpha);
}
