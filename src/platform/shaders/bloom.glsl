// The bloom the engine draws the finished frame through, so that the game's own bright things, its
// lights, its engine glows, its flares and the sun, bleed a little light into what stands around
// them, as a camera does. The original drew none: `--original` turns it off and the frame goes
// straight to the screen instead. And the display's gamma ramp, which the brightness sets, as the
// finished frame goes to the screen.
//
// One shader for all four passes, which `frame.settings.x` picks. `make shaders` compiles the
// vertex stage, with VERTEX defined, and the fragment stage, with FRAGMENT, as it does the device's.
#version 450
#extension GL_GOOGLE_include_directive : require

#include "color.glsl"

#ifdef VERTEX

layout(location = 0) out vec2 uv;

void main() {
    // One triangle over the whole screen, from the vertex's number alone: no buffer to bind.
    vec2 corner = vec2(float((gl_VertexIndex << 1) & 2), float(gl_VertexIndex & 2));
    gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);
    // The frame's first row is its top, where the clip space's top is +1.
    uv = vec2(corner.x, 1.0 - corner.y);
}

#endif

#ifdef FRAGMENT

/// What the pass reads: the frame for the first, what the pass before left for the others.
layout(set = 2, binding = 0) uniform sampler2D source;
/// The frame itself, which only the last pass adds the bloom back onto.
layout(set = 2, binding = 1) uniform sampler2D frame_image;

layout(set = 3, binding = 0) uniform Frame {
    // x: which pass, 0 to take the bright parts, 1 to blur, 2 to add the bloom back and finish the
    // frame, 3 to put the finished frame on the screen through the gamma ramp, 4 to work out the
    // sun's light from the scene's depth, 5 to write an HDR frame into a screenshot. yz: one texel
    // of the image being read, along the axis a blur runs. w: the brightness a colour must pass to
    // bloom; in the third pass, how much of the bloom is added; in the fourth, the display's
    // brightness.
    vec4 settings;
    // x: 1 for a frame kept in floats, whose highlights, past 1 where glows are stacked, are eased
    // rather than clipped, before they bloom and as the last pass finishes the frame. y: 1 for the
    // last pass, or a screenshot's, to dither to 8 bits per channel. z: 1 where the frame's alpha
    // keeps the light that mustn't bloom. w: 1 where the bloom's alpha is the share of the frame's
    // light that the sun's pass left. The sun's pass reads these its own way (pass 4).
    vec4 finish;
    // For the sun's pass, the part of the frame the scene is drawn in: its left, top, right and
    // bottom, from 0 to 1. For the pass that finishes the frame, x is the level its highlights are
    // eased toward, encoded: 1 is white. Past white, y is how far the sun's disc reaches, in frame
    // heights, or 0 for no sun, z is the frame's width over its height, and settings.yz is the sun
    // on the frame.
    vec4 area;
} frame;

layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 result;

// The encoded light in the middle of the sun's disc, which an HDR window shows at its peak.
const float sun_light = 5.0;

// The frame's colour `c` with the light the sun's sprites lose. Their textures are cut off at white
// across the disc, where a sun is brightest in the middle. What stands past white is strengthened
// toward the disc's middle, twice there, and stays as it is from the disc's rim on and up to white,
// so the disc keeps the sprites' shape, and what stands in front of it isn't lit.
vec3 sunlit(vec3 c) {
    float away = length((uv - frame.settings.yz) * vec2(frame.area.z, 1.0)) / frame.area.y;
    float strength = 1.0 + max(1.0 - away * away, 0.0);
    return min(c, vec3(1.0)) + max(c - 1.0, vec3(0.0)) * strength;
}

void main() {
    int pass = int(frame.settings.x);
    vec2 texel = frame.settings.yz;
    if (pass == 0) {
        // Only what stands above the threshold blooms, so that an ordinary lit hull does not; and
        // where the frame's alpha keeps light that mustn't bloom (`HeldBloom` in gpu.zig), not that
        // share of the pixel's light.
        vec4 pixel = texture(source, uv);
        vec3 color = pixel.rgb;
        float light = luminance(color);
        if (frame.finish.z > 0.0 && light > 0.0) color *= clamp(1.0 - pixel.a / light, 0.0, 1.0);
        // A fireball's heart, many times past white, blooms as white does.
        if (frame.finish.x > 0.0) color = shouldered(color);
        result = vec4(max(color - vec3(frame.settings.w), vec3(0.0)), 1.0);
    } else if (pass == 1) {
        // Nine taps along one axis, weighted as a Gaussian; the two passes together blur both.
        const float weights[5] = float[](0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216);
        // The alpha is blurred with the colours: it is 1, or the light shafts' share of the sun.
        vec4 color = texture(source, uv) * weights[0];
        for (int tap = 1; tap < 5; tap++) {
            vec2 along = texel * float(tap);
            color += texture(source, uv + along) * weights[tap];
            color += texture(source, uv - along) * weights[tap];
        }
        result = color;
    } else if (pass == 2) {
        vec4 bloom = texture(source, uv);
        // Where the sun's pass ran, the bloom's alpha is the share of the frame's light it left.
        float lit = frame.finish.w > 0.0 ? bloom.a : 1.0;
        vec3 color = texture(frame_image, uv).rgb;
        bool past_white = frame.area.x > 1.0;
        if (past_white && frame.area.y > 0.0) color = sunlit(color);
        color = color * lit + bloom.rgb * frame.settings.w;
        if (frame.finish.x > 0.0) color = past_white ? highlighted(color, frame.area.x, sun_light) : shouldered(color);
        if (frame.finish.y > 0.0) color = dithered(color, ivec2(gl_FragCoord.xy), vec3(255.0));
        result = vec4(color, 1.0);
    } else if (pass == 4) {
        // The sun's light in the space between the ships, which the original draws none of.
        // `frame_image` is the scene's depth here: the square root of the near plane over the
        // distance, 0 for the sky. The pass keeps the bright parts, adds light to them, and
        // writes as the alpha the share of the frame's light that is left, which the last pass
        // dims the frame by.
        //
        // - Shafts: a pixel of the sky is shaded where something stands between it and the sun on
        //   the frame, the more the nearer that thing is, and only within the sun's glow.
        // - Glare: the bright parts near the sun, gathered along the way to it, as an eye or a
        //   lens veils what stands beside a bright light.
        // - Dust, where the scene has any: light is lost with distance, and the dust scatters
        //   the sun's toward the eye, far more looking toward the sun than away from it.
        //
        // settings.yz: the sun on the frame. settings.w: the shafts' strength. finish: the
        // frame's width over its height, the dust's thickness, nothing, and the glare's
        // strength. area: the part of the frame the scene is drawn in.
        vec3 base = texture(source, uv).rgb;
        if (uv.x < frame.area.x || uv.y < frame.area.y || uv.x > frame.area.z || uv.y > frame.area.w) {
            result = vec4(base, 1.0);
            return;
        }
        // The near plane in flight (`srapi.in_flight_near`).
        const float near_plane = 100.0;
        // How far around the sun its glow is shaded, how far a shaft reaches behind what casts
        // it, and how far around the sun the glare takes its light from, in frame heights.
        const float glow_reach = 0.6;
        const float shaft_reach = 0.4;
        const float glare_source = 0.16;
        // How far from the sun the glare reaches, and how much a step at the sun itself counts
        // beside one at the pixel.
        const float glare_reach = 0.8;
        const float glare_fade = 0.38;
        const int steps = 48;
        const int glare_steps = 16;
        vec2 sun = frame.settings.yz;
        vec2 shape = vec2(frame.finish.x, 1.0);
        float depth = texture(frame_image, uv).r;
        float away = length((uv - sun) * shape);
        // Each pixel starts a little further along, in a pattern, so that the steps don't band.
        float jitter = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        float lit = 1.0;
        vec3 added = vec3(0.0);

        if (depth <= 0.0 && frame.settings.w > 0.0 && away < glow_reach) {
            float along = min(away, shaft_reach);
            vec2 stride = away > 0.0 ? (sun - uv) / away * along / float(steps) : vec2(0.0);
            vec2 at = uv + stride * jitter;
            float shade = 0.0;
            for (int taken = 0; taken < steps; taken++) {
                float covered = texture(frame_image, at).r > 0.0 ? 1.0 : 0.0;
                float near = 1.0 - float(taken) / float(steps);
                shade = max(shade, covered * near * near);
                at += stride;
            }
            shade *= 1.0 - smoothstep(glow_reach * 0.25, glow_reach, away);
            lit -= clamp(shade * frame.settings.w, 0.0, 1.0);
        }

        if (frame.finish.w > 0.0 && away < glare_reach) {
            // Only the end of the way to the sun, within `glare_source` of it, gives any light,
            // so the steps are all taken there. A step counts the less the further along the
            // way it is, down to `glare_fade` at the sun.
            float begin = away > glare_source ? 1.0 - glare_source / away : 0.0;
            float part = (1.0 - begin) / float(glare_steps);
            vec3 glare = vec3(0.0);
            for (int taken = 0; taken < glare_steps; taken++) {
                float along = begin + (float(taken) + jitter) * part;
                vec2 at = mix(uv, sun, along);
                float from_sun = away * (1.0 - along);
                glare += texture(source, at).rgb * (1.0 - smoothstep(glare_source * 0.5, glare_source, from_sun)) * pow(glare_fade, along);
            }
            added += glare * part * frame.finish.w * (1.0 - smoothstep(0.0, glare_reach, away));
        }

        if (frame.finish.y > 0.0) {
            // The cloud is `cloud_depth` deep at most. The sky keeps its light: the stars and the
            // nebula are the game's backdrop, and the dust lies among the ships.
            const float cloud_depth = 60000.0;
            const vec3 sun_colour = vec3(1.0, 0.78, 0.5);
            float distance_ = depth > 0.0 ? near_plane / (depth * depth) : cloud_depth;
            float through = exp(-frame.finish.y * min(distance_, cloud_depth) / cloud_depth);
            // Henyey and Greenstein's phase function with g = 0.75, forward scattering, scaled so
            // that it is 1 toward the sun. The angle from the sun is taken from the frame, whose
            // height spans about 64 degrees. With the sun behind the camera the glare's strength
            // is 0, and so is what the dust scatters toward the eye, near enough.
            const float g = 0.75;
            float cosine = 1.0 / sqrt(1.0 + away * away * 1.56);
            float phase = pow((1.0 - g) * (1.0 - g) / (1.0 + g * g - 2.0 * g * cosine), 1.5);
            float ahead = frame.finish.w > 0.0 ? 1.0 : 0.0;
            added += sun_colour * phase * (1.0 - through) * ahead;
            if (depth > 0.0) lit *= through;
        }
        result = vec4(base + added, lit);
    } else if (pass == 5) {
        // A screenshot of an HDR frame, with 8 bits per channel. The highlights past white are
        // eased toward white as the last pass does for an SDR window, and dithered like it when
        // finish.y is 1.
        vec3 color = shouldered(texture(source, uv).rgb);
        if (frame.finish.y > 0.0) color = dithered(color, ivec2(gl_FragCoord.xy), vec3(255.0));
        result = vec4(color, 1.0);
    } else {
        // The gamma ramp `srd3d.dll` sets (`0x10005270`): each level at its power 1 / brightness,
        // and black for a brightness of 0.
        float brightness = frame.settings.w;
        vec3 color = texture(source, uv).rgb;
        color = brightness > 0.0 ? pow(max(color, 0.0), vec3(1.0 / brightness)) : vec3(0.0);
        // For an HDR window, finish.x says what it holds (`Output` in gpu.zig), and finish.y is
        // white: in scRGB's units for 1, extended linear sRGB, and in nits for 2, HDR10.
        int held = int(frame.finish.x);
        if (held != 0) color = decoded(color) * frame.finish.y;
        if (held == 2) color = perceptuallyQuantized(toBt2020(color));
        result = vec4(color, 1.0);
    }
}

#endif
