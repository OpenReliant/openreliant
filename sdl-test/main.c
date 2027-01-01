// Tests what OpenReliant needs of SDL on the Switch: a window, SDL's GPU interface over nxvk, the
// game's own shaders, sound, controllers and docking. It first runs by itself and writes its
// results to log.txt beside the program, then shows the controls until + is pressed.
#define SDL_MAIN_HANDLED
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#include "shaders.h"

#ifdef __SWITCH__
#include <stdlib.h>
#include <switch.h>
#include <unistd.h>
#define FOLDER "sdmc:/switch/openreliant-sdl-test/"
#else
#define FOLDER "./"
#endif

static FILE *log_file;
static int failures;

static void say(const char *format, ...) SDL_PRINTF_VARARG_FUNC(1);
static void say(const char *format, ...)
{
    char line[1024];
    va_list arguments;
    va_start(arguments, format);
    SDL_vsnprintf(line, sizeof(line), format, arguments);
    va_end(arguments);
    if (log_file) {
        fprintf(log_file, "%s\n", line);
        fflush(log_file);
#ifdef __SWITCH__
        fsync(fileno(log_file));
#endif
    }
    printf("%s\n", line);
}

static void sdlLog(void *data, int category, SDL_LogPriority priority, const char *message)
{
    (void)data;
    say("  [sdl %d/%d] %s", category, (int)priority, message);
}

static bool check(bool ok, const char *what)
{
    if (ok) {
        say("PASS %s", what);
    } else {
        say("FAIL %s: %s", what, SDL_GetError());
        failures++;
    }
    return ok;
}

// The records the game's shaders read (src/platform/gpu.zig, gpu/shadows.zig, gpu/variants.zig).

typedef struct {
    float position[4];
    Uint8 diffuse[4]; // blue, green, red, alpha
    float uv[2];
    Sint32 layer;
    float view[3];
    float normal[3];
    Uint32 light_mask;
    Uint32 shading;
} Vertex;
SDL_COMPILE_TIME_ASSERT(vertex, sizeof(Vertex) == 64);

typedef struct {
    float color[4];
    float vector[4];
    Uint32 mask, kind, shadowed, inclusive;
} Light;

typedef struct {
    Uint32 count[4];
    Light lights[64];
} Lighting;

typedef struct {
    float settings[4];
    float reflection[4];
} Frame;

typedef struct {
    float settings[4], finish[4], area[4];
} Screen;

#define SHADOWS_SIZE (5 * 64 + 16)
#define CUSTOM_SIZE 112
#define ALL_LIGHTS_OFF 0xFFFFFFFFu

static SDL_Window *window;
static SDL_GPUDevice *gpu;
static bool spirv;
static SDL_GPUShader *device_vertex, *device_fragment, *screen_vertex, *screen_fragment;
static SDL_GPUSampler *wrap, *clamp, *compare;
static SDL_GPUTexture *checker, *blank, *shadow_maps, *no_maps, *no_reflections, *no_behind;
static SDL_GPUBuffer *vertices, *indices;
static SDL_GPUTransferBuffer *transfer;

#define MAX_QUADS 6000
#define VERTEX_BYTES (MAX_QUADS * 4 * (Uint32)sizeof(Vertex))
#define INDEX_BYTES (MAX_QUADS * 6 * 4u)
static Vertex quads[MAX_QUADS * 4];
static Uint32 quad_count;

typedef struct {
    SDL_GPUTexture *color, *resolved, *depth, *bloom[2], *composed;
    Uint32 width, height;
    SDL_GPUSampleCount samples;
} Targets;
static Targets targets;

#define SCENE_FORMAT SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT
#define FINISHED_FORMAT SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM
#define DEPTH_FORMAT SDL_GPU_TEXTUREFORMAT_D32_FLOAT

static SDL_GPUGraphicsPipeline *scene_pipelines[2]; // one sample, four samples
static SDL_GPUGraphicsPipeline *overlay_pipeline, *bloom_pipeline, *finish_pipeline, *window_pipeline;

static SDL_GPUShader *shader(SDL_GPUShaderStage stage, const unsigned char *spv, size_t spv_size, const unsigned char *msl, size_t msl_size, Uint32 samplers, Uint32 uniforms)
{
    SDL_GPUShaderCreateInfo info = { 0 };
    info.code = spirv ? spv : msl;
    info.code_size = spirv ? spv_size : msl_size;
    info.entrypoint = spirv ? "main" : "main0";
    info.format = spirv ? SDL_GPU_SHADERFORMAT_SPIRV : SDL_GPU_SHADERFORMAT_MSL;
    info.stage = stage;
    info.num_samplers = samplers;
    info.num_uniform_buffers = uniforms;
    return SDL_CreateGPUShader(gpu, &info);
}
#define SHADER(stage, name, samplers, uniforms) \
    shader(stage, name##_spv, sizeof(name##_spv), name##_msl, sizeof(name##_msl), samplers, uniforms)

static SDL_GPUGraphicsPipeline *devicePipeline(SDL_GPUTextureFormat format, SDL_GPUSampleCount samples, bool depth)
{
    const SDL_GPUVertexAttribute attributes[] = {
        { 0, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4, offsetof(Vertex, position) },
        { 1, 0, SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM, offsetof(Vertex, diffuse) },
        { 2, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, offsetof(Vertex, uv) },
        { 3, 0, SDL_GPU_VERTEXELEMENTFORMAT_INT, offsetof(Vertex, layer) },
        { 4, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, offsetof(Vertex, view) },
        { 5, 0, SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, offsetof(Vertex, normal) },
        { 6, 0, SDL_GPU_VERTEXELEMENTFORMAT_UINT, offsetof(Vertex, light_mask) },
        { 7, 0, SDL_GPU_VERTEXELEMENTFORMAT_UINT, offsetof(Vertex, shading) },
    };
    const SDL_GPUVertexBufferDescription buffer = { 0, sizeof(Vertex), SDL_GPU_VERTEXINPUTRATE_VERTEX, 0 };
    SDL_GPUColorTargetDescription color = { 0 };
    color.format = format;
    SDL_GPUGraphicsPipelineCreateInfo info = { 0 };
    info.vertex_shader = device_vertex;
    info.fragment_shader = device_fragment;
    info.vertex_input_state.vertex_buffer_descriptions = &buffer;
    info.vertex_input_state.num_vertex_buffers = 1;
    info.vertex_input_state.vertex_attributes = attributes;
    info.vertex_input_state.num_vertex_attributes = SDL_arraysize(attributes);
    info.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    info.multisample_state.sample_count = samples;
    info.depth_stencil_state.enable_depth_test = depth;
    info.depth_stencil_state.enable_depth_write = depth;
    info.depth_stencil_state.compare_op = SDL_GPU_COMPAREOP_GREATER_OR_EQUAL;
    info.target_info.color_target_descriptions = &color;
    info.target_info.num_color_targets = 1;
    info.target_info.depth_stencil_format = DEPTH_FORMAT;
    info.target_info.has_depth_stencil_target = depth;
    return SDL_CreateGPUGraphicsPipeline(gpu, &info);
}

static SDL_GPUGraphicsPipeline *screenPipeline(SDL_GPUTextureFormat format)
{
    SDL_GPUColorTargetDescription color = { 0 };
    color.format = format;
    SDL_GPUGraphicsPipelineCreateInfo info = { 0 };
    info.vertex_shader = screen_vertex;
    info.fragment_shader = screen_fragment;
    info.primitive_type = SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    info.target_info.color_target_descriptions = &color;
    info.target_info.num_color_targets = 1;
    return SDL_CreateGPUGraphicsPipeline(gpu, &info);
}

static SDL_GPUTexture *texture(SDL_GPUTextureType type, SDL_GPUTextureFormat format, SDL_GPUTextureUsageFlags usage, Uint32 width, Uint32 height, Uint32 layers, Uint32 levels, SDL_GPUSampleCount samples)
{
    SDL_GPUTextureCreateInfo info = { 0 };
    info.type = type;
    info.format = format;
    info.usage = usage;
    info.width = width;
    info.height = height;
    info.layer_count_or_depth = layers;
    info.num_levels = levels;
    info.sample_count = samples;
    return SDL_CreateGPUTexture(gpu, &info);
}

// Uploads one level of one layer and waits for nothing: SDL keeps the buffer until it is used.
static bool uploadLevel(SDL_GPUTexture *into, Uint32 level, Uint32 side, const void *pixels, Uint32 size)
{
    const SDL_GPUTransferBufferCreateInfo info = { SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, size, 0 };
    SDL_GPUTransferBuffer *buffer = SDL_CreateGPUTransferBuffer(gpu, &info);
    if (!buffer) return false;
    void *mapped = SDL_MapGPUTransferBuffer(gpu, buffer, false);
    if (!mapped) return false;
    memcpy(mapped, pixels, size);
    SDL_UnmapGPUTransferBuffer(gpu, buffer);
    SDL_GPUCommandBuffer *commands = SDL_AcquireGPUCommandBuffer(gpu);
    if (!commands) return false;
    SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(commands);
    const SDL_GPUTextureTransferInfo source = { buffer, 0, 0, 0 };
    const SDL_GPUTextureRegion region = { into, level, 0, 0, 0, 0, side, side, 1 };
    SDL_UploadToGPUTexture(copy, &source, &region, false);
    SDL_EndGPUCopyPass(copy);
    const bool sent = SDL_SubmitGPUCommandBuffer(commands);
    SDL_ReleaseGPUTransferBuffer(gpu, buffer);
    return sent;
}

static bool makeChecker(void)
{
    static Uint8 pixels[64 * 64 * 4];
    checker = texture(SDL_GPU_TEXTURETYPE_2D_ARRAY, SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB, SDL_GPU_TEXTUREUSAGE_SAMPLER, 64, 64, 4, 7, SDL_GPU_SAMPLECOUNT_1);
    if (!checker) return false;
    for (Uint32 level = 0; level < 7; level++) {
        const Uint32 side = 64u >> level;
        for (Uint32 y = 0; y < side; y++) {
            for (Uint32 x = 0; x < side; x++) {
                const bool light = side < 8 || ((x * 8 / side) + (y * 8 / side)) % 2 == 0;
                Uint8 *pixel = pixels + (y * side + x) * 4;
                pixel[0] = light ? 230 : 90;
                pixel[1] = light ? 230 : 100;
                pixel[2] = light ? 235 : 130;
                pixel[3] = 255;
            }
        }
        if (!uploadLevel(checker, level, side, pixels, side * side * 4)) return false;
    }
    return true;
}

static bool makeResources(void)
{
    const Uint8 white[4] = { 255, 255, 255, 255 };
    blank = texture(SDL_GPU_TEXTURETYPE_2D_ARRAY, SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, SDL_GPU_TEXTUREUSAGE_SAMPLER, 1, 1, 2, 1, SDL_GPU_SAMPLECOUNT_1);
    no_maps = texture(SDL_GPU_TEXTURETYPE_2D_ARRAY, SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, SDL_GPU_TEXTUREUSAGE_SAMPLER, 1, 1, 2, 1, SDL_GPU_SAMPLECOUNT_1);
    shadow_maps = texture(SDL_GPU_TEXTURETYPE_2D_ARRAY, DEPTH_FORMAT, SDL_GPU_TEXTUREUSAGE_SAMPLER | SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET, 64, 64, 5, 1, SDL_GPU_SAMPLECOUNT_1);
    no_reflections = texture(SDL_GPU_TEXTURETYPE_CUBE, SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, SDL_GPU_TEXTUREUSAGE_SAMPLER, 1, 1, 6, 1, SDL_GPU_SAMPLECOUNT_1);
    no_behind = texture(SDL_GPU_TEXTURETYPE_2D, SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, SDL_GPU_TEXTUREUSAGE_SAMPLER, 1, 1, 1, 1, SDL_GPU_SAMPLECOUNT_1);
    SDL_GPUSamplerCreateInfo sampler = { 0 };
    sampler.min_filter = sampler.mag_filter = SDL_GPU_FILTER_LINEAR;
    sampler.mipmap_mode = SDL_GPU_SAMPLERMIPMAPMODE_LINEAR;
    sampler.max_lod = 1000;
    wrap = SDL_CreateGPUSampler(gpu, &sampler);
    sampler.address_mode_u = sampler.address_mode_v = sampler.address_mode_w = SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    clamp = SDL_CreateGPUSampler(gpu, &sampler);
    sampler.enable_compare = true;
    sampler.compare_op = SDL_GPU_COMPAREOP_LESS_OR_EQUAL;
    compare = SDL_CreateGPUSampler(gpu, &sampler);

    const SDL_GPUBufferCreateInfo vertex_info = { SDL_GPU_BUFFERUSAGE_VERTEX, VERTEX_BYTES, 0 };
    const SDL_GPUBufferCreateInfo index_info = { SDL_GPU_BUFFERUSAGE_INDEX, INDEX_BYTES, 0 };
    const SDL_GPUTransferBufferCreateInfo transfer_info = { SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, VERTEX_BYTES + INDEX_BYTES, 0 };
    vertices = SDL_CreateGPUBuffer(gpu, &vertex_info);
    indices = SDL_CreateGPUBuffer(gpu, &index_info);
    transfer = SDL_CreateGPUTransferBuffer(gpu, &transfer_info);
    return blank && no_maps && shadow_maps && no_reflections && no_behind && wrap && clamp && compare &&
           vertices && indices && transfer && uploadLevel(blank, 0, 1, white, 4);
}

static void releaseTargets(void)
{
    SDL_GPUTexture *all[] = { targets.color, targets.resolved, targets.depth, targets.bloom[0], targets.bloom[1], targets.composed };
    for (size_t i = 0; i < SDL_arraysize(all); i++) {
        if (all[i]) SDL_ReleaseGPUTexture(gpu, all[i]);
    }
    SDL_zero(targets);
}

static bool makeTargets(Uint32 width, Uint32 height, SDL_GPUSampleCount samples)
{
    if (targets.composed && targets.width == width && targets.height == height && targets.samples == samples) return true;
    releaseTargets();
    const SDL_GPUTextureUsageFlags read = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
    const bool several = samples != SDL_GPU_SAMPLECOUNT_1;
    targets.width = width;
    targets.height = height;
    targets.samples = samples;
    targets.color = texture(SDL_GPU_TEXTURETYPE_2D, SCENE_FORMAT, several ? SDL_GPU_TEXTUREUSAGE_COLOR_TARGET : read, width, height, 1, 1, samples);
    if (several) targets.resolved = texture(SDL_GPU_TEXTURETYPE_2D, SCENE_FORMAT, read, width, height, 1, 1, SDL_GPU_SAMPLECOUNT_1);
    targets.depth = texture(SDL_GPU_TEXTURETYPE_2D, DEPTH_FORMAT, SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET, width, height, 1, 1, samples);
    for (int i = 0; i < 2; i++) targets.bloom[i] = texture(SDL_GPU_TEXTURETYPE_2D, SCENE_FORMAT, read, width / 2, height / 2, 1, 1, SDL_GPU_SAMPLECOUNT_1);
    targets.composed = texture(SDL_GPU_TEXTURETYPE_2D, FINISHED_FORMAT, read, width, height, 1, 1, SDL_GPU_SAMPLECOUNT_1);
    const bool made = targets.color && (!several || targets.resolved) && targets.depth && targets.bloom[0] && targets.bloom[1] && targets.composed;
    say("targets %ux%u, %d samples: %s", width, height, several ? 4 : 1, made ? "made" : SDL_GetError());
    return made;
}

static void face(const float corners[4][3], const float normal[3], float focal, const float center[2], float tint)
{
    if (quad_count >= MAX_QUADS) return;
    Vertex *out = quads + quad_count * 4;
    for (int i = 0; i < 4; i++) {
        const float z = corners[i][2];
        const Vertex made = {
            { center[0] + focal * corners[i][0] / z, center[1] + focal * corners[i][1] / z, 0.5f / z, 1 / z },
            { (Uint8)(20 * tint), (Uint8)(15 * tint), (Uint8)(15 * tint), 255 },
            { (i == 1 || i == 2) ? 1.0f : 0.0f, i >= 2 ? 1.0f : 0.0f },
            0,
            { corners[i][0], corners[i][1], z },
            { normal[0], normal[1], normal[2] },
            0,
            0,
        };
        out[i] = made;
    }
    quad_count++;
}

static void cube(const float at[3], float half, float turn, float focal, const float center[2])
{
    const float cy = SDL_cosf(turn), sy = SDL_sinf(turn), cx = SDL_cosf(turn * 0.7f), sx = SDL_sinf(turn * 0.7f);
    for (int axis = 0; axis < 3; axis++) {
        for (int side = -1; side <= 1; side += 2) {
            float points[5][3]; // the corners, then the normal
            const float around[4][2] = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } };
            for (int i = 0; i < 5; i++) {
                float p[3] = { 0, 0, 0 };
                p[axis] = (float)side;
                if (i < 4) {
                    p[(axis + 1) % 3] = around[i][0];
                    p[(axis + 2) % 3] = around[i][1];
                }
                const float x = p[0] * cy + p[2] * sy, z = p[2] * cy - p[0] * sy;
                const float y = p[1] * cx - z * sx, depth = p[1] * sx + z * cx;
                const float scale = i < 4 ? half : 1;
                points[i][0] = x * scale;
                points[i][1] = y * scale;
                points[i][2] = depth * scale;
                if (i < 4) {
                    for (int k = 0; k < 3; k++) points[i][k] += at[k];
                }
            }
            // A face turned away from the eye is left out, as the game's driver does.
            if (points[4][0] * points[0][0] + points[4][1] * points[0][1] + points[4][2] * points[0][2] >= 0) continue;
            face((const float(*)[3])points, points[4], focal, center, 1);
        }
    }
}

static void flat(float x, float y, float width, float height, Uint8 red, Uint8 green, Uint8 blue, Sint32 layer)
{
    if (quad_count >= MAX_QUADS) return;
    Vertex *out = quads + quad_count * 4;
    for (int i = 0; i < 4; i++) {
        const bool right = i == 1 || i == 2, low = i >= 2;
        const Vertex made = {
            { x + (right ? width : 0) - 0.5f, y + (low ? height : 0) - 0.5f, 0, 1 },
            { blue, green, red, 255 },
            { right ? 1.0f : 0.0f, low ? 1.0f : 0.0f },
            layer,
            { 0, 0, 1 },
            { 0, 0, 0 },
            ALL_LIGHTS_OFF,
            0,
        };
        out[i] = made;
    }
    quad_count++;
}

static bool sendGeometry(SDL_GPUCommandBuffer *commands)
{
    Uint8 *mapped = SDL_MapGPUTransferBuffer(gpu, transfer, true);
    if (!mapped) return false;
    const Uint32 vertex_bytes = quad_count * 4 * (Uint32)sizeof(Vertex);
    memcpy(mapped, quads, vertex_bytes);
    Uint32 *index = (Uint32 *)(mapped + VERTEX_BYTES);
    for (Uint32 quad = 0; quad < quad_count; quad++) {
        static const Uint32 order[6] = { 0, 1, 2, 0, 2, 3 };
        for (int i = 0; i < 6; i++) *index++ = quad * 4 + order[i];
    }
    SDL_UnmapGPUTransferBuffer(gpu, transfer);
    SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(commands);
    const SDL_GPUTransferBufferLocation vertex_from = { transfer, 0 }, index_from = { transfer, VERTEX_BYTES };
    const SDL_GPUBufferRegion vertex_to = { vertices, 0, vertex_bytes }, index_to = { indices, 0, quad_count * 6 * 4 };
    SDL_UploadToGPUBuffer(copy, &vertex_from, &vertex_to, true);
    SDL_UploadToGPUBuffer(copy, &index_from, &index_to, true);
    SDL_EndGPUCopyPass(copy);
    return true;
}

static void drawQuads(SDL_GPUCommandBuffer *commands, SDL_GPURenderPass *pass, SDL_GPUGraphicsPipeline *pipeline, SDL_GPUTexture *images, Uint32 width, Uint32 height, Uint32 first, Uint32 count, const Lighting *lighting, bool linear)
{
    const float size[4] = { (float)width, (float)height, 0, 0 };
    Frame frame = { { 0, 0, 0, linear ? 1.0f : 0.0f }, { 0, (float)height, (float)width, 0 } };
    static const Uint8 shadows[SHADOWS_SIZE], custom[CUSTOM_SIZE];
    SDL_PushGPUVertexUniformData(commands, 0, size, sizeof(size));
    SDL_PushGPUFragmentUniformData(commands, 0, &frame, sizeof(frame));
    SDL_PushGPUFragmentUniformData(commands, 1, lighting, sizeof(*lighting));
    SDL_PushGPUFragmentUniformData(commands, 2, shadows, sizeof(shadows));
    SDL_PushGPUFragmentUniformData(commands, 3, custom, sizeof(custom));
    SDL_BindGPUGraphicsPipeline(pass, pipeline);
    const SDL_GPUBufferBinding vertex_binding = { vertices, 0 }, index_binding = { indices, 0 };
    SDL_BindGPUVertexBuffers(pass, 0, &vertex_binding, 1);
    SDL_BindGPUIndexBuffer(pass, &index_binding, SDL_GPU_INDEXELEMENTSIZE_32BIT);
    const SDL_GPUTextureSamplerBinding bindings[7] = {
        { images, wrap }, { shadow_maps, compare }, { no_maps, wrap }, { no_maps, wrap },
        { no_reflections, clamp }, { no_maps, wrap }, { no_behind, clamp },
    };
    SDL_BindGPUFragmentSamplers(pass, 0, bindings, 7);
    SDL_DrawGPUIndexedPrimitives(pass, count * 6, 1, first * 6, 0, 0);
}

static void screenPass(SDL_GPUCommandBuffer *commands, SDL_GPUTexture *into, SDL_GPUGraphicsPipeline *pipeline, SDL_GPUTexture *source, SDL_GPUTexture *frame, const Screen *uniforms)
{
    SDL_GPUColorTargetInfo target = { 0 };
    target.texture = into;
    target.load_op = SDL_GPU_LOADOP_DONT_CARE;
    target.store_op = SDL_GPU_STOREOP_STORE;
    SDL_GPURenderPass *pass = SDL_BeginGPURenderPass(commands, &target, 1, NULL);
    if (!pass) return;
    SDL_BindGPUGraphicsPipeline(pass, pipeline);
    const SDL_GPUTextureSamplerBinding bindings[2] = { { source, clamp }, { frame, clamp } };
    SDL_BindGPUFragmentSamplers(pass, 0, bindings, 2);
    SDL_PushGPUFragmentUniformData(commands, 0, uniforms, sizeof(*uniforms));
    SDL_DrawGPUPrimitives(pass, 3, 1, 0, 0);
    SDL_EndGPURenderPass(pass);
}

// Reads a texture back, as the game does for a screenshot.
static bool readBack(SDL_GPUTexture *from, Uint32 width, Uint32 height, void *pixels)
{
    const Uint32 size = width * height * 4;
    const SDL_GPUTransferBufferCreateInfo info = { SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD, size, 0 };
    SDL_GPUTransferBuffer *buffer = SDL_CreateGPUTransferBuffer(gpu, &info);
    SDL_GPUCommandBuffer *commands = SDL_AcquireGPUCommandBuffer(gpu);
    if (!buffer || !commands) return false;
    SDL_GPUCopyPass *copy = SDL_BeginGPUCopyPass(commands);
    const SDL_GPUTextureRegion region = { from, 0, 0, 0, 0, 0, width, height, 1 };
    const SDL_GPUTextureTransferInfo into = { buffer, 0, width, height };
    SDL_DownloadFromGPUTexture(copy, &region, &into);
    SDL_EndGPUCopyPass(copy);
    SDL_GPUFence *fence = SDL_SubmitGPUCommandBufferAndAcquireFence(commands);
    if (!fence) return false;
    const bool waited = SDL_WaitForGPUFences(gpu, true, &fence, 1);
    SDL_ReleaseGPUFence(gpu, fence);
    const void *mapped = waited ? SDL_MapGPUTransferBuffer(gpu, buffer, false) : NULL;
    if (mapped) {
        memcpy(pixels, mapped, size);
        SDL_UnmapGPUTransferBuffer(gpu, buffer);
    }
    SDL_ReleaseGPUTransferBuffer(gpu, buffer);
    return mapped != NULL;
}

static void savePicture(const char *name)
{
    void *pixels = SDL_malloc((size_t)targets.width * targets.height * 4);
    bool saved = false;
    if (pixels && readBack(targets.composed, targets.width, targets.height, pixels)) {
        SDL_Surface *surface = SDL_CreateSurfaceFrom((int)targets.width, (int)targets.height, SDL_PIXELFORMAT_RGBA32, pixels, (int)targets.width * 4);
        char path[256];
        SDL_snprintf(path, sizeof(path), FOLDER "%s", name);
        saved = surface && SDL_SaveBMP(surface, path);
        SDL_DestroySurface(surface);
    }
    SDL_free(pixels);
    check(saved, name);
}

static void putBits(Uint8 *block, int *at, Uint32 value, int count)
{
    for (int i = 0; i < count; i++, (*at)++) {
        if (value & (1u << i)) block[*at / 8] |= (Uint8)(1u << (*at % 8));
    }
}

// Draws a block of each compressed format the game uses through the game's shader, and reads the
// colours back.
static void testCompressed(void)
{
    Uint8 bc1[8] = { 0x00, 0xF8, 0x00, 0xF8 };                                    // red
    Uint8 bc3[16] = { 255, 255, 0, 0, 0, 0, 0, 0, 0xE0, 0x07, 0xE0, 0x07 };       // green
    Uint8 bc5[16] = { 255, 255, 0, 0, 0, 0, 0, 0, 255, 255, 0, 0, 0, 0, 0, 0 };   // red and green
    Uint8 bc7[16] = { 0 };                                                        // blue, mode 6
    int at = 6;
    putBits(bc7, &at, 1, 1);
    const Uint32 ends[4] = { 0, 0, 127, 127 };
    for (int channel = 0; channel < 4; channel++) {
        putBits(bc7, &at, ends[channel], 7);
        putBits(bc7, &at, ends[channel], 7);
    }
    putBits(bc7, &at, 3, 2);
    const struct {
        const char *name;
        SDL_GPUTextureFormat format;
        const Uint8 *block;
        Uint32 size;
        Uint8 expected[3];
    } formats[] = {
        { "BC1", SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM, bc1, 8, { 255, 0, 0 } },
        { "BC3", SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM, bc3, 16, { 0, 255, 0 } },
        { "BC5", SDL_GPU_TEXTUREFORMAT_BC5_RG_UNORM, bc5, 16, { 255, 255, 0 } },
        { "BC7", SDL_GPU_TEXTUREFORMAT_BC7_RGBA_UNORM, bc7, 16, { 1, 1, 255 } },
    };
    static Lighting no_lights;
    for (size_t i = 0; i < SDL_arraysize(formats); i++) {
        char what[64];
        SDL_snprintf(what, sizeof(what), "%s texture array drawn and read back", formats[i].name);
        if (!SDL_GPUTextureSupportsFormat(gpu, formats[i].format, SDL_GPU_TEXTURETYPE_2D_ARRAY, SDL_GPU_TEXTUREUSAGE_SAMPLER)) {
            SDL_SetError("the GPU doesn't take it");
            check(false, what);
            continue;
        }
        SDL_GPUTexture *image = texture(SDL_GPU_TEXTURETYPE_2D_ARRAY, formats[i].format, SDL_GPU_TEXTUREUSAGE_SAMPLER, 4, 4, 2, 1, SDL_GPU_SAMPLECOUNT_1);
        SDL_GPUTexture *into = texture(SDL_GPU_TEXTURETYPE_2D, FINISHED_FORMAT, SDL_GPU_TEXTUREUSAGE_COLOR_TARGET, 64, 64, 1, 1, SDL_GPU_SAMPLECOUNT_1);
        bool ok = image && into && uploadLevel(image, 0, 4, formats[i].block, formats[i].size);
        SDL_GPUCommandBuffer *commands = ok ? SDL_AcquireGPUCommandBuffer(gpu) : NULL;
        if (commands) {
            quad_count = 0;
            flat(0, 0, 64, 64, 255, 255, 255, 0);
            ok = sendGeometry(commands);
            SDL_GPUColorTargetInfo target = { 0 };
            target.texture = into;
            target.load_op = SDL_GPU_LOADOP_CLEAR;
            target.store_op = SDL_GPU_STOREOP_STORE;
            SDL_GPURenderPass *pass = SDL_BeginGPURenderPass(commands, &target, 1, NULL);
            drawQuads(commands, pass, overlay_pipeline, image, 64, 64, 0, 1, &no_lights, false);
            SDL_EndGPURenderPass(pass);
            ok = SDL_SubmitGPUCommandBuffer(commands) && ok;
        }
        static Uint8 pixels[64 * 64 * 4];
        ok = ok && readBack(into, 64, 64, pixels);
        if (ok) {
            const Uint8 *middle = pixels + (32 * 64 + 32) * 4;
            for (int k = 0; k < 3; k++) ok = ok && SDL_abs((int)middle[k] - (int)formats[i].expected[k]) <= 2;
            if (!ok) SDL_SetError("read %u %u %u, expected %u %u %u", middle[0], middle[1], middle[2], formats[i].expected[0], formats[i].expected[1], formats[i].expected[2]);
        }
        check(ok, what);
        if (image) SDL_ReleaseGPUTexture(gpu, image);
        if (into) SDL_ReleaseGPUTexture(gpu, into);
    }
}

static SDL_Gamepad *pad;
static SDL_AudioStream *sound;
static bool pressed_before[SDL_GAMEPAD_BUTTON_COUNT];
static float touched[2] = { -1, -1 };

static void beep(float pitch)
{
    static float samples[48000 / 4][2];
    for (size_t i = 0; i < SDL_arraysize(samples); i++) {
        const float fade = 1 - (float)i / SDL_arraysize(samples);
        samples[i][0] = samples[i][1] = 0.2f * fade * SDL_sinf((float)i * pitch * 2 * SDL_PI_F / 48000);
    }
    if (sound && !SDL_PutAudioStreamData(sound, samples, sizeof(samples))) say("sound: %s", SDL_GetError());
}

static void openPad(SDL_JoystickID id)
{
    if (pad) return;
    pad = SDL_OpenGamepad(id);
    if (!pad) {
        say("controller %u: %s", id, SDL_GetError());
        return;
    }
    const SDL_PropertiesID properties = SDL_GetGamepadProperties(pad);
    say("controller: %s, type %s, rumble %d", SDL_GetGamepadName(pad), SDL_GetGamepadStringForType(SDL_GetGamepadType(pad)), SDL_GetBooleanProperty(properties, SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false));
    char *mapping = SDL_GetGamepadMapping(pad);
    say("  mapping: %s", mapping ? mapping : SDL_GetError());
    SDL_free(mapping);
}

// The program's events. False once it should stop.
static bool events(void)
{
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
        switch (event.type) {
        case SDL_EVENT_QUIT:
            say("event: quit");
            return false;
        case SDL_EVENT_KEY_DOWN:
            if (event.key.scancode == SDL_SCANCODE_ESCAPE) return false;
            break;
        case SDL_EVENT_WINDOW_RESIZED:
            say("event: window resized to %dx%d", event.window.data1, event.window.data2);
            break;
        case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
            say("event: window pixels %dx%d", event.window.data1, event.window.data2);
            break;
        case SDL_EVENT_DID_ENTER_BACKGROUND:
            say("event: in the background");
            break;
        case SDL_EVENT_DID_ENTER_FOREGROUND:
            say("event: in the foreground");
            break;
        case SDL_EVENT_GAMEPAD_ADDED:
            say("event: controller %u added", event.gdevice.which);
            openPad(event.gdevice.which);
            break;
        case SDL_EVENT_GAMEPAD_REMOVED:
            say("event: controller %u removed", event.gdevice.which);
            if (pad && SDL_GetGamepadID(pad) == event.gdevice.which) {
                SDL_CloseGamepad(pad);
                pad = NULL;
                int count = 0;
                SDL_JoystickID *left = SDL_GetGamepads(&count);
                if (left && count > 0) openPad(left[0]);
                SDL_free(left);
            }
            break;
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
            if (event.gbutton.button < SDL_GAMEPAD_BUTTON_COUNT && !pressed_before[event.gbutton.button]) {
                pressed_before[event.gbutton.button] = true;
                say("button: %s, labelled %d", SDL_GetGamepadStringForButton(event.gbutton.button), pad ? (int)SDL_GetGamepadButtonLabel(pad, event.gbutton.button) : 0);
            }
            if (event.gbutton.button == SDL_GAMEPAD_BUTTON_START) {
                say("+ pressed");
                return false;
            }
            if (event.gbutton.button <= SDL_GAMEPAD_BUTTON_NORTH) {
                beep(440 + 110 * (float)event.gbutton.button);
                if (pad && !SDL_RumbleGamepad(pad, 0x6000, 0x6000, 250)) say("rumble: %s", SDL_GetError());
            }
            if (event.gbutton.button == SDL_GAMEPAD_BUTTON_BACK) savePicture("picture.bmp");
            break;
        case SDL_EVENT_FINGER_DOWN:
        case SDL_EVENT_FINGER_MOTION:
            if (touched[0] < 0) say("touch: works");
            touched[0] = event.tfinger.x;
            touched[1] = event.tfinger.y;
            break;
        default:
            break;
        }
    }
    return true;
}

static void addLight(Lighting *lighting, const float color[3], const float vector[4], Uint32 kind, Uint32 shadowed)
{
    Light *light = &lighting->lights[lighting->count[0]++];
    for (int i = 0; i < 3; i++) light->color[i] = color[i];
    for (int i = 0; i < 4; i++) light->vector[i] = vector[i];
    light->mask = 1;
    light->kind = kind;
    light->shadowed = shadowed;
}

// A scene of cubes over a textured background, with its lights, then the controls over it where
// `controls`. Returns how many quads are the scene's.
static Uint32 buildScene(Uint32 width, Uint32 height, int cubes, int lights, float time, bool controls, Lighting *lighting)
{
    const float center[2] = { (float)width / 2, (float)height / 2 }, focal = (float)height;
    quad_count = 0;
    SDL_zerop(lighting);
    const float sun[3] = { 0.5f, 0.47f, 0.42f }, sun_way[4] = { -0.5f, -0.6f, -0.6f, 0 };
    addLight(lighting, sun, sun_way, 0, 1);
    for (int i = 1; i < lights; i++) {
        const float color[3] = { i % 3 == 0 ? 0.8f : 0.05f, i % 3 == 1 ? 0.8f : 0.05f, i % 3 == 2 ? 0.8f : 0.05f };
        const float at[4] = { SDL_sinf(time + i * 2.1f) * 250, SDL_cosf(time * 0.7f + i) * 150, 500, 700 };
        addLight(lighting, color, at, 1, 0);
    }
    const float back[4][3] = { { -1400, -800, 1200 }, { 1400, -800, 1200 }, { 1400, 800, 1200 }, { -1400, 800, 1200 } };
    const float toward[3] = { 0, 0, -1 };
    face(back, toward, focal, center, 1);
    const int across = 20;
    for (int i = 0; i < cubes; i++) {
        const int down = (cubes + across - 1) / across;
        const float at[3] = { ((float)(i % across) - (across - 1) / 2.0f) * 62, ((float)(i / across) - (float)(down - 1) / 2) * 62, 800 };
        cube(at, 20, time + (float)i * 0.3f, focal, center);
    }
    if (controls) {
        const float near_middle[3] = { 0, 0, 420 };
        cube(near_middle, 70, time, focal, center);
    }
    const Uint32 scene = quad_count;
    if (!controls) return scene;

    const float unit = (float)height / 24;
    flat(unit, unit, unit, unit, failures ? 255 : 40, failures ? 40 : 220, 60, -1);
    for (int button = 0; button < SDL_GAMEPAD_BUTTON_COUNT && button < 21; button++) {
        const bool down = pad && SDL_GetGamepadButton(pad, (SDL_GamepadButton)button);
        const Uint8 level = down ? 255 : pressed_before[button] ? 120 : 45;
        flat(unit + (float)button * unit * 1.4f, (float)height - unit * 2, unit, unit, down ? 255 : level / 2, level, down ? 80 : level, -1);
    }
    for (int stick = 0; stick < 2; stick++) {
        const float x = pad ? SDL_GetGamepadAxis(pad, stick ? SDL_GAMEPAD_AXIS_RIGHTX : SDL_GAMEPAD_AXIS_LEFTX) / 32768.0f : 0;
        const float y = pad ? SDL_GetGamepadAxis(pad, stick ? SDL_GAMEPAD_AXIS_RIGHTY : SDL_GAMEPAD_AXIS_LEFTY) / 32768.0f : 0;
        const float trigger = pad ? SDL_GetGamepadAxis(pad, stick ? SDL_GAMEPAD_AXIS_RIGHT_TRIGGER : SDL_GAMEPAD_AXIS_LEFT_TRIGGER) / 32767.0f : 0;
        const float left = stick ? (float)width - unit * 6 : unit, top = (float)height - unit * 8;
        flat(left, top, unit * 5, unit * 5, 30, 35, 50, -1);
        flat(left + unit * (2.25f + x * 2.2f), top + unit * (2.25f + y * 2.2f), unit / 2, unit / 2, 255, 220, 60, -1);
        flat(left, top - unit, unit * 5 * SDL_max(trigger, 0.02f), unit / 2, 255, 120, 40, -1);
    }
    if (touched[0] >= 0) flat(touched[0] * (float)width - unit / 2, touched[1] * (float)height - unit / 2, unit, unit, 255, 255, 255, -1);
    return scene;
}

// Draws a frame and shows it; or, not `shown`, draws it at the last size and waits for the GPU.
static bool frame(int cubes, int lights, SDL_GPUSampleCount samples, bool controls, bool shown)
{
    SDL_GPUCommandBuffer *commands = SDL_AcquireGPUCommandBuffer(gpu);
    if (!commands) return false;
    SDL_GPUTexture *swapchain = NULL;
    Uint32 width = targets.width, height = targets.height;
    if (shown && !SDL_WaitAndAcquireGPUSwapchainTexture(commands, window, &swapchain, &width, &height)) {
        say("swapchain: %s", SDL_GetError());
        SDL_CancelGPUCommandBuffer(commands);
        return false;
    }
    if (shown && !swapchain) return SDL_SubmitGPUCommandBuffer(commands);
    if (!makeTargets(width, height, samples)) {
        SDL_SubmitGPUCommandBuffer(commands);
        return false;
    }
    static Lighting lighting;
    const Uint32 scene = buildScene(width, height, cubes, lights, (float)SDL_GetTicks() / 1000, controls, &lighting);
    if (!sendGeometry(commands)) return false;

    const bool several = samples != SDL_GPU_SAMPLECOUNT_1;
    SDL_GPUColorTargetInfo color = { 0 };
    color.texture = targets.color;
    color.clear_color.a = 1;
    color.load_op = SDL_GPU_LOADOP_CLEAR;
    color.store_op = several ? SDL_GPU_STOREOP_RESOLVE : SDL_GPU_STOREOP_STORE;
    color.resolve_texture = targets.resolved;
    SDL_GPUDepthStencilTargetInfo depth = { 0 };
    depth.texture = targets.depth;
    depth.load_op = SDL_GPU_LOADOP_CLEAR;
    depth.store_op = depth.stencil_store_op = SDL_GPU_STOREOP_DONT_CARE;
    depth.stencil_load_op = SDL_GPU_LOADOP_DONT_CARE;
    SDL_GPURenderPass *pass = SDL_BeginGPURenderPass(commands, &color, 1, &depth);
    if (!pass) return false;
    drawQuads(commands, pass, scene_pipelines[several], checker, width, height, 0, scene, &lighting, true);
    SDL_EndGPURenderPass(pass);

    SDL_GPUTexture *drawn = several ? targets.resolved : targets.color;
    const Screen bright = { { 0, 0, 0, 0.8f }, { 1, 0, 0, 0 }, { 0 } };
    const Screen across = { { 1, 2.0f / (float)width, 0, 0 }, { 0 }, { 0 } };
    const Screen down = { { 1, 0, 2.0f / (float)height, 0 }, { 0 }, { 0 } };
    const Screen finish = { { 2, 0, 0, 0.35f }, { 1, 1, 0, 0 }, { 1, 0, 0, 0 } };
    const Screen ramp = { { 3, 0, 0, 1 }, { 0 }, { 0 } };
    screenPass(commands, targets.bloom[0], bloom_pipeline, drawn, drawn, &bright);
    screenPass(commands, targets.bloom[1], bloom_pipeline, targets.bloom[0], drawn, &across);
    screenPass(commands, targets.bloom[0], bloom_pipeline, targets.bloom[1], drawn, &down);
    screenPass(commands, targets.composed, finish_pipeline, targets.bloom[0], drawn, &finish);
    if (quad_count > scene) {
        SDL_GPUColorTargetInfo over = { 0 };
        over.texture = targets.composed;
        over.load_op = SDL_GPU_LOADOP_LOAD;
        over.store_op = SDL_GPU_STOREOP_STORE;
        pass = SDL_BeginGPURenderPass(commands, &over, 1, NULL);
        drawQuads(commands, pass, overlay_pipeline, blank, width, height, scene, quad_count - scene, &lighting, false);
        SDL_EndGPURenderPass(pass);
    }
    if (shown) {
        screenPass(commands, swapchain, window_pipeline, targets.composed, targets.composed, &ramp);
        return SDL_SubmitGPUCommandBuffer(commands);
    }
    SDL_GPUFence *fence = SDL_SubmitGPUCommandBufferAndAcquireFence(commands);
    if (!fence) return false;
    const bool waited = SDL_WaitForGPUFences(gpu, true, &fence, 1);
    SDL_ReleaseGPUFence(gpu, fence);
    return waited;
}

// Shows one scene, then draws it for `seconds` without showing it, which the display's rate would
// limit, and reports its speed. False to stop.
static bool measure(const char *name, int cubes, int lights, SDL_GPUSampleCount samples, int seconds)
{
    say("measuring: %s", name);
    for (int i = 0; i < 10; i++) {
        if (!events()) return false;
        if (!frame(cubes, lights, samples, false, true)) return check(false, name);
    }
    SDL_WaitForGPUIdle(gpu);
    const Uint64 start = SDL_GetTicksNS();
    Uint64 before = start, worst = 0;
    int frames = 0;
    while (SDL_GetTicksNS() - start < (Uint64)seconds * SDL_NS_PER_SECOND) {
        if (!events()) return false;
        if (!frame(cubes, lights, samples, false, false)) return check(false, name);
        const Uint64 now = SDL_GetTicksNS();
        worst = SDL_max(worst, now - before);
        before = now;
        frames++;
    }
    SDL_WaitForGPUIdle(gpu);
    const double took = (double)(SDL_GetTicksNS() - start) / SDL_NS_PER_SECOND;
    say("SPEED %s at %ux%u: %.1f fps, %.2f ms a frame, worst %.2f ms", name, targets.width, targets.height, frames / took, took * 1000 / frames, (double)worst / SDL_NS_PER_MS);
    return true;
}

static bool start(void)
{
    say("OpenReliant's SDL test, SDL %d.%d.%d on %s", SDL_VERSIONNUM_MAJOR(SDL_GetVersion()), SDL_VERSIONNUM_MINOR(SDL_GetVersion()), SDL_VERSIONNUM_MICRO(SDL_GetVersion()), SDL_GetPlatform());
    say("asking for the processors and memory");
    say("processors %d, memory %d MiB", SDL_GetNumLogicalCPUCores(), SDL_GetSystemRAM());
#ifdef __SWITCH__
    u64 memory = 0;
    svcGetInfo(&memory, InfoType_TotalMemorySize, CUR_PROCESS_HANDLE, 0);
    say("applet type %d, memory for the program %llu MiB, docked %d", (int)appletGetAppletType(), (unsigned long long)memory >> 20, appletGetOperationMode() == AppletOperationMode_Console);
#endif
#ifdef __SWITCH__
    // NVK refuses to open a GPU it isn't certified for without this.
    setenv("NVK_I_WANT_A_BROKEN_VULKAN_DRIVER", "1", 1);
#endif
    say("starting video");
    if (!check(SDL_Init(SDL_INIT_VIDEO), "SDL_Init video")) return false;
    say("starting audio");
    check(SDL_InitSubSystem(SDL_INIT_AUDIO), "SDL_Init audio");
    say("starting controllers");
    check(SDL_InitSubSystem(SDL_INIT_GAMEPAD), "SDL_Init gamepad");
    const SDL_DisplayMode *mode = SDL_GetCurrentDisplayMode(SDL_GetPrimaryDisplay());
    if (mode) say("display %dx%d at %.1f Hz", mode->w, mode->h, mode->refresh_rate);
#ifdef __SWITCH__
    const int width = mode ? mode->w : 1280, height = mode ? mode->h : 720;
    // SDL opens a window without this flag for OpenGL on the Switch.
    const SDL_WindowFlags graphics = SDL_WINDOW_VULKAN;
#else
    const int width = 1280, height = 720;
    const SDL_WindowFlags graphics = 0;
#endif
    say("opening the window");
    window = SDL_CreateWindow("OpenReliant SDL test", width, height, SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY | graphics);
    if (!check(window != NULL, "SDL_CreateWindow")) return false;
    say("opening the gpu");
#ifdef __SWITCH__
    gpu = SDL_CreateGPUDevice(SDL_GPU_SHADERFORMAT_SPIRV, false, "vulkan");
#else
    gpu = SDL_CreateGPUDevice(SDL_GPU_SHADERFORMAT_SPIRV | SDL_GPU_SHADERFORMAT_MSL, false, NULL);
#endif
    if (!check(gpu != NULL, "SDL_CreateGPUDevice")) return false;
    const SDL_PropertiesID properties = SDL_GetGPUDeviceProperties(gpu);
    say("gpu: driver %s, %s, %s", SDL_GetGPUDeviceDriver(gpu), SDL_GetStringProperty(properties, SDL_PROP_GPU_DEVICE_NAME_STRING, "?"), SDL_GetStringProperty(properties, SDL_PROP_GPU_DEVICE_DRIVER_INFO_STRING, "?"));
    spirv = (SDL_GetGPUShaderFormats(gpu) & SDL_GPU_SHADERFORMAT_SPIRV) != 0;
    say("claiming the window");
    if (!check(SDL_ClaimWindowForGPUDevice(gpu, window), "SDL_ClaimWindowForGPUDevice")) return false;

    const SDL_GPUTextureUsageFlags read = SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | SDL_GPU_TEXTUREUSAGE_SAMPLER;
    say("formats: float colour %d, packed floats %d, 16-bit colour %d, D32 %d, D16 %d",
        SDL_GPUTextureSupportsFormat(gpu, SCENE_FORMAT, SDL_GPU_TEXTURETYPE_2D, read),
        SDL_GPUTextureSupportsFormat(gpu, SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT, SDL_GPU_TEXTURETYPE_2D, read),
        SDL_GPUTextureSupportsFormat(gpu, SDL_GPU_TEXTUREFORMAT_B5G6R5_UNORM, SDL_GPU_TEXTURETYPE_2D, read),
        SDL_GPUTextureSupportsFormat(gpu, DEPTH_FORMAT, SDL_GPU_TEXTURETYPE_2D, SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET),
        SDL_GPUTextureSupportsFormat(gpu, SDL_GPU_TEXTUREFORMAT_D16_UNORM, SDL_GPU_TEXTURETYPE_2D, SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET));
    for (int count = SDL_GPU_SAMPLECOUNT_2; count <= SDL_GPU_SAMPLECOUNT_8; count++) {
        say("%d samples: colour %d, depth %d", 1 << count, SDL_GPUTextureSupportsSampleCount(gpu, SCENE_FORMAT, count), SDL_GPUTextureSupportsSampleCount(gpu, DEPTH_FORMAT, count));
    }
    say("present modes: immediate %d, mailbox %d", SDL_WindowSupportsGPUPresentMode(gpu, window, SDL_GPU_PRESENTMODE_IMMEDIATE), SDL_WindowSupportsGPUPresentMode(gpu, window, SDL_GPU_PRESENTMODE_MAILBOX));

    say("loading the shaders");
    device_vertex = SHADER(SDL_GPU_SHADERSTAGE_VERTEX, device_vert, 0, 1);
    device_fragment = SHADER(SDL_GPU_SHADERSTAGE_FRAGMENT, device_frag, 7, 4);
    screen_vertex = SHADER(SDL_GPU_SHADERSTAGE_VERTEX, bloom_vert, 0, 0);
    screen_fragment = SHADER(SDL_GPU_SHADERSTAGE_FRAGMENT, bloom_frag, 2, 1);
    if (!check(device_vertex && device_fragment && screen_vertex && screen_fragment, "the game's shaders")) return false;
    say("building the pipelines");
    Uint64 begun = SDL_GetTicks();
    scene_pipelines[0] = devicePipeline(SCENE_FORMAT, SDL_GPU_SAMPLECOUNT_1, true);
    say("the game's main pipeline took %llu ms", (unsigned long long)(SDL_GetTicks() - begun));
    begun = SDL_GetTicks();
    scene_pipelines[1] = devicePipeline(SCENE_FORMAT, SDL_GPU_SAMPLECOUNT_4, true);
    say("the same with 4 samples took %llu ms", (unsigned long long)(SDL_GetTicks() - begun));
    overlay_pipeline = devicePipeline(FINISHED_FORMAT, SDL_GPU_SAMPLECOUNT_1, false);
    begun = SDL_GetTicks();
    bloom_pipeline = screenPipeline(SCENE_FORMAT);
    finish_pipeline = screenPipeline(FINISHED_FORMAT);
    window_pipeline = screenPipeline(SDL_GetGPUSwapchainTextureFormat(gpu, window));
    say("the three screen pipelines took %llu ms", (unsigned long long)(SDL_GetTicks() - begun));
    if (!check(scene_pipelines[0] && scene_pipelines[1] && overlay_pipeline && bloom_pipeline && finish_pipeline && window_pipeline, "the game's pipelines")) return false;
    say("making textures");
    if (!check(makeResources() && makeChecker(), "textures, samplers and buffers")) return false;
    testCompressed();

    const SDL_AudioSpec spec = { SDL_AUDIO_F32, 2, 48000 };
    say("opening the sound device");
    sound = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
    check(sound && SDL_ResumeAudioStreamDevice(sound), "sound device");
    say("audio driver %s", SDL_GetCurrentAudioDriver() ? SDL_GetCurrentAudioDriver() : "none");
    beep(440);
    return true;
}

static void finish(void)
{
    if (pad) SDL_CloseGamepad(pad);
    SDL_DestroyAudioStream(sound);
    if (gpu) {
        SDL_WaitForGPUIdle(gpu);
        releaseTargets();
        SDL_GPUGraphicsPipeline *pipelines[] = { scene_pipelines[0], scene_pipelines[1], overlay_pipeline, bloom_pipeline, finish_pipeline, window_pipeline };
        for (size_t i = 0; i < SDL_arraysize(pipelines); i++) {
            if (pipelines[i]) SDL_ReleaseGPUGraphicsPipeline(gpu, pipelines[i]);
        }
        SDL_GPUShader *shaders[] = { device_vertex, device_fragment, screen_vertex, screen_fragment };
        for (size_t i = 0; i < SDL_arraysize(shaders); i++) {
            if (shaders[i]) SDL_ReleaseGPUShader(gpu, shaders[i]);
        }
        SDL_GPUTexture *textures[] = { checker, blank, shadow_maps, no_maps, no_reflections, no_behind };
        for (size_t i = 0; i < SDL_arraysize(textures); i++) {
            if (textures[i]) SDL_ReleaseGPUTexture(gpu, textures[i]);
        }
        SDL_GPUSampler *samplers[] = { wrap, clamp, compare };
        for (size_t i = 0; i < SDL_arraysize(samplers); i++) {
            if (samplers[i]) SDL_ReleaseGPUSampler(gpu, samplers[i]);
        }
        if (vertices) SDL_ReleaseGPUBuffer(gpu, vertices);
        if (indices) SDL_ReleaseGPUBuffer(gpu, indices);
        if (transfer) SDL_ReleaseGPUTransferBuffer(gpu, transfer);
        if (window) SDL_ReleaseWindowFromGPUDevice(gpu, window);
        SDL_DestroyGPUDevice(gpu);
    }
    if (window) SDL_DestroyWindow(window);
    SDL_Quit();
}

int main(int argc, char **argv)
{
    (void)argv;
    log_file = fopen(FOLDER "log.txt", "w");
    SDL_SetMainReady();
    SDL_SetLogOutputFunction(sdlLog, NULL);
    SDL_SetLogPriorities(SDL_LOG_PRIORITY_DEBUG);
#ifdef __SWITCH__
    // The driver writes its messages to stderr.
    if (freopen(FOLDER "driver.txt", "w", stderr)) setvbuf(stderr, NULL, _IONBF, 0);
#endif
    // With an argument, it stops after the measurements.
    const bool short_run = argc > 1;
    bool running = start();
    if (running) {
        check(SDL_SetGPUSwapchainParameters(gpu, window, SDL_GPU_SWAPCHAINCOMPOSITION_SDR, SDL_GPU_PRESENTMODE_VSYNC), "vsync");
        const int seconds = short_run ? 1 : 4;
        running = measure("empty scene, no anti-aliasing", 0, 1, SDL_GPU_SAMPLECOUNT_1, seconds) &&
                  measure("200 cubes, 4 lights, no anti-aliasing", 200, 4, SDL_GPU_SAMPLECOUNT_1, seconds) &&
                  measure("200 cubes, 4 lights, 4 samples", 200, 4, SDL_GPU_SAMPLECOUNT_4, seconds) &&
                  measure("200 cubes, 16 lights, 4 samples", 200, 16, SDL_GPU_SAMPLECOUNT_4, seconds);
        if (running && frame(60, 4, SDL_GPU_SAMPLECOUNT_4, true, true)) savePicture("picture.bmp");
        say("RESULT of the part that runs by itself: %d failed", failures);
        beep(880);
    }
    Uint64 since = SDL_GetTicks();
    int frames = 0;
    while (running && !short_run && events()) {
        if (!frame(60, 4, SDL_GPU_SAMPLECOUNT_4, true, true)) {
            check(false, "drawing");
            break;
        }
        frames++;
        if (SDL_GetTicks() - since >= 10000) {
            say("with vsync at %ux%u: %.1f fps", targets.width, targets.height, frames * 1000.0 / (double)(SDL_GetTicks() - since));
            since = SDL_GetTicks();
            frames = 0;
        }
    }
    finish();
    say("closed cleanly, %d failed", failures);
    if (log_file) fclose(log_file);
    return 0;
}
