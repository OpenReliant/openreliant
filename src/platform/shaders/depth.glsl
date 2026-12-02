// The scene's depth as it is read back (`Gpu.drawDepth` in src/platform/gpu.zig): the scene's
// solid triangles drawn again into a depth texture of one sample, which the sun's light and the
// mods' post effects read. It writes depth alone; `make shaders` compiles it as the device's
// shader is.
#version 450

#ifdef VERTEX

// A vertex as the driver hands it over (device.glsl): on the screen, pixel centres on whole
// numbers; its depth, nearer greater; and one over its distance, scaled.
layout(location = 0) in vec4 position;

layout(set = 1, binding = 0) uniform Target {
    // The frame's width and height in pixels.
    vec2 size;
} target;

void main() {
    // As device.glsl places a vertex, so that the depths match the scene's.
    float w = position.w > 0.0 ? 1.0 / position.w : 1.0;
    vec2 ndc = vec2((position.x + 0.5) / target.size.x * 2.0 - 1.0, 1.0 - (position.y + 0.5) / target.size.y * 2.0);
    gl_Position = vec4(ndc * w, position.z * w, w);
    gl_PointSize = 1.0;
}

#endif

#ifdef FRAGMENT

void main() {
}

#endif
