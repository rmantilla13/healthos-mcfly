#include <metal_stdlib>
using namespace metal;

// The body's one shader (VERTEX and FRAGMENT in the web's src/body/scene.ts). BodyDraw in BodyRenderer.swift has the
// same layout as Draw: change both together.
struct Draw {
    float4x4 turn;
    float4 mid;      // w: half the body's size
    float4 look;     // w: how far away the eye is
    float4 light;    // w: how far the ribs are out, in metres
    float4 shade;    // w: the picture's height for its width
    float4 rim;      // w: the lens
    float4 edges;    // how much of the picture fades out at the top, bottom and sides; w: its opacity
    float4 glow[4];  // where, and how wide
    float4 glowColor[4];
};

struct Point {
    float3 at [[attribute(0)]];
    float3 facing [[attribute(1)]];
    float4 skin [[attribute(2)]];
};

struct Seen {
    float4 position [[position]];
    float3 body, world, facing;
    float2 across;
    float open;
};

vertex Seen bodyVertex(Point in [[stage_in]], constant Draw &d [[buffer(3)]]) {
    Seen out;
    float3x3 turn = float3x3(d.turn[0].xyz, d.turn[1].xyz, d.turn[2].xyz);
    out.body = in.at * d.mid.w + d.mid.xyz;
    float3 p = out.body + in.facing * in.skin.g * d.light.w;
    out.world = turn * (p - d.look.xyz);
    out.facing = turn * in.facing;
    out.open = in.skin.r;
    float away = d.look.w - out.world.z, near = max(0.1, d.look.w - 1.6), far = d.look.w + 1.6;
    // Metal's depth runs from 0 to 1.
    out.position = float4(out.world.x * d.rim.w * d.shade.w, out.world.y * d.rim.w, far * (away - near) / (far - near), away);
    out.across = float2(out.position.x, -out.position.y) / away * 0.5 + 0.5;
    return out;
}

static float lit(float3 n, float3 from) { float d = dot(n, normalize(from)) * 0.5 + 0.5; return d * d; }

fragment float4 bodyFragment(Seen in [[stage_in]], bool front [[front_facing]], constant Draw &d [[buffer(3)]]) {
    float3 n = normalize(in.facing), eye = normalize(float3(0, 0, d.look.w) - in.world);
    if (!front) n = -n;
    float edge = 1.0 - max(dot(n, eye), 0.0);
    // A big soft lamp above left, a weaker one from the right, and daylight from above, less where the body shades itself.
    float open = mix(0.28, 1.0, in.open);
    float light = open * (0.66 * lit(n, float3(-0.5, 0.62, 0.7)) + 0.2 * lit(n, float3(0.9, 0.1, 0.35)) + 0.2 * (n.y * 0.5 + 0.5));
    float sheen = pow(max(dot(n, normalize(normalize(float3(-0.5, 0.75, 0.7)) + eye)), 0.0), 22.0) * in.open;
    float3 c = mix(d.shade.xyz, d.light.xyz, smoothstep(0.06, 1.02, light));
    c = c * (1.0 - 0.1 * edge) + (d.light.xyz - c) * sheen * 0.35 + d.rim.xyz * pow(edge, 3.0) * open;
    for (int i = 0; i < 4; i++) {
        float away = distance(in.body, d.glow[i].xyz) / max(d.glow[i].w, 0.001);
        c = mix(c, d.glowColor[i].rgb, min(exp(-away * away) * d.glowColor[i].a, 0.92));
    }
    // Leaned in, the body goes on past the picture: that edge fades out rather than cutting it off.
    float shown = d.edges.w * smoothstep(0.0, max(d.edges.x, 0.0001), in.across.y) * smoothstep(0.0, max(d.edges.y, 0.0001), 1.0 - in.across.y)
        * smoothstep(0.0, d.edges.z, in.across.x) * smoothstep(0.0, d.edges.z, 1.0 - in.across.x);
    return float4(saturate(c) * shown, shown);
}
