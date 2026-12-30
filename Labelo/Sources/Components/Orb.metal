#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float hash(float3 p) {
    p = fract(p * 0.3183099 + 0.1);
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

/// Smooth noise from 0 to 1.
static float noise(float3 x) {
    float3 i = floor(x), f = fract(x);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(mix(hash(i), hash(i + float3(1, 0, 0)), f.x),
                   mix(hash(i + float3(0, 1, 0)), hash(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(hash(i + float3(0, 0, 1)), hash(i + float3(1, 0, 1)), f.x),
                   mix(hash(i + float3(0, 1, 1)), hash(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

static float currents(float3 p) {
    return noise(p) * 0.7 + noise(p * 1.9 + 7.3) * 0.3;
}

/// The sphere on the Scan screen. `radius` is in points, and every other length here is in radii.
/// - phase: how far its inner currents have moved
/// - focus: 0 is a soft blur, 1 is gathered and sharp
/// - gaze: where its attention is, as a small offset
/// - ripple: where a touch landed, and how many seconds ago
[[ stitchable ]] half4 orb(float2 position, half4 current, float2 center, float radius, float phase, float focus,
                           float2 gaze, float3 ripple, half4 deep, half4 bright, half4 ember) {
    float2 p = (position - center) / radius;

    // A touch sends one ring outwards, which bends everything it passes.
    float2 fromTouch = p - ripple.xy;
    float reach = length(fromTouch);
    float age = ripple.z;
    float ring = exp(-pow((reach - age * 1.9) * 4.5, 2.0)) * exp(-age * 2.4) * step(0.0, age);
    p -= fromTouch / max(reach, 0.001) * ring * 0.09;

    float r = length(p);
    float2 direction = p / max(r, 0.001);

    // The outline is never quite round, and leans towards what it is looking at.
    float outline = noise(float3(direction * 0.8, phase * 0.5)) - 0.5;
    outline += (noise(float3(direction * 1.7 + 5.0, phase * 0.7)) - 0.5) * 0.3;
    float edge = 1.0 + outline * mix(0.13, 0.06, focus) + dot(direction, gaze) * 0.35;
    float blur = mix(0.15, 0.05, focus);
    float body = smoothstep(edge + blur, edge - blur, r);

    // Currents inside, wrapped around a ball so they seem to turn with it.
    float q = min(r / edge, 1.0);
    float3 ball = float3(p / edge - gaze * 0.9, sqrt(max(1.0 - q * q, 0.0)));
    float3 warp = float3(currents(ball * 1.1 + float3(0, 0, phase * 0.4)),
                         currents(ball * 1.1 + float3(4.7, phase * 0.35, 1.9)),
                         currents(ball * 1.1 + float3(phase * 0.3, 8.1, 2.8)));
    float flow = currents(ball * 1.15 + warp * 1.5 + float3(0, phase * 0.25, 0));
    float veins = smoothstep(0.3, 0.78, flow);
    // A soft shine up and to the side, which slides as it looks around.
    float2 shine = p / edge - float2(-0.34, -0.5) - gaze * 1.6;
    float sheen = exp(-dot(shine, shine) * 5.0);

    // The middle stays deep, because white words are on it.
    float outer = smoothstep(0.25, 1.0, q);
    float light = veins * mix(0.4, 0.95, outer) + outer * 0.3 + sheen * 0.3 * outer + ring * 0.6;
    light = 1.0 - exp(-light * 1.25);
    half3 color = mix(deep.rgb, bright.rgb, half(light));

    // Warm light from below, as in the app icon. It drifts along the edge.
    float2 below = normalize(float2(sin(phase * 0.42) * 0.65 + gaze.x * 2.0, 1.0));
    float warmth = pow(max(dot(direction, below), 0.0), 3.0);
    color = mix(color, ember.rgb, half(warmth * smoothstep(0.72, 1.08, q * (1.0 + flow * 0.12)) * 0.85) * ember.a);

    // Light it gives off, blue around it and warm underneath.
    float glow = exp(-max(r - edge, 0.0) * mix(6.0, 9.0, focus)) * 0.45;
    glow *= smoothstep(1.42, 1.1, r);
    half3 glowColor = mix(bright.rgb, ember.rgb, half(warmth * 0.8) * ember.a);

    half alpha = half(body + glow * (1.0 - body));
    half3 result = mix(glowColor, color, half(body));
    // A little grain keeps the soft edge from showing steps.
    result += half((hash(float3(position, 1.0)) - 0.5) / 128.0);
    return half4(result * alpha, alpha);
}
