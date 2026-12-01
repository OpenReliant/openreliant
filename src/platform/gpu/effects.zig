//! Mods' post effects ([#559](https://github.com/OpenReliant/openreliant/issues/559)): fragment
//! shaders a mod's player scripts register (`src/scripting/postprocessing.zig`), each drawn as a
//! pass over the whole frame, before the flight display and the menus are drawn over it or after.
//!
//! A pass reads the frame as the passes before it left it (`source`, set 2, binding 0), the frame
//! as it was before any effect (`frame_image`, binding 1) and the scene's depth (binding 2, which
//! the device draws for a frame whose passes read it, `usesDepth`), and gets the frame's size, the time and
//! four parameters the script sets (`Uniforms`, set 3, binding 0), as the shader compiler checks
//! (`shader_compiler.zig`). The passes take turns writing into two targets of the finished frame's
//! format, so each reads what the last wrote. A frame with no passes is drawn exactly as before.
//!
//! **Improvement:** the original has no post effects.

const std = @import("std");
const Allocator = std.mem.Allocator;
const c = @import("sdl");

const gpu = @import("../gpu.zig");
const sdl = @import("../sdl.zig");
const fail = sdl.fail;

const log = std.log.scoped(.gpu);

/// When a pass is drawn: over the scene, before the flight display and the menus are drawn over
/// it, or over everything.
pub const Stage = enum { before_hud, after_hud };

/// An effect's handle, which `add` gives.
pub const Id = enum(u32) { _ };

/// A pass the frame draws: an effect, when, and its parameters.
pub const Pass = struct {
    effect: Id,
    stage: Stage,
    parameters: [4]f32 = @splat(0),
};

/// The most passes a frame draws.
pub const max_passes = 64;

/// What a pass's shader reads, in std140's layout: the frame's size in pixels and the time in
/// seconds, then the script's four parameters.
pub const Uniforms = extern struct {
    size_time: [4]f32,
    parameters: [4]f32,

    comptime {
        std.debug.assert(@offsetOf(Uniforms, "parameters") == 16);
        std.debug.assert(@sizeOf(Uniforms) == 32);
    }
};

/// The three textures a pass reads: what the passes before it left, the frame before any effect,
/// and the scene's depth.
const samplers = 3;
const uniform_buffers = 1;

/// The binding of the scene's depth among a pass's textures, in set `texture_set`
/// ([Post effects](../../../docs/guide/scripting.md#post-effects)).
pub const depth_binding = 2;
const texture_set = 2;

/// Whether the fragment shader `spirv` reads the scene's depth: it declares a variable at
/// `depth_binding` of `texture_set`. The words are a SPIR-V module's: five of header, then
/// instructions, each starting with its length in words above its number.
pub fn usesDepth(spirv: []const u32) bool {
    const header = 5;
    const decorate = 71;
    const binding = 33;
    const descriptor_set = 34;
    // The ids decorated with the depth's binding, and with the textures' set. A module of a post
    // effect has three textures and a block at most.
    var bound: [8]u32 = undefined;
    var bound_count: usize = 0;
    var in_set: [8]u32 = undefined;
    var set_count: usize = 0;
    var at: usize = header;
    while (at < spirv.len) {
        const length = spirv[at] >> 16;
        if (length == 0 or at + length > spirv.len) return false;
        if (spirv[at] & 0xFFFF == decorate and length == 4) {
            const id = spirv[at + 1];
            const value = spirv[at + 3];
            if (spirv[at + 2] == binding and value == depth_binding and bound_count < bound.len) {
                bound[bound_count] = id;
                bound_count += 1;
            } else if (spirv[at + 2] == descriptor_set and value == texture_set and set_count < in_set.len) {
                in_set[set_count] = id;
                set_count += 1;
            }
        }
        at += length;
    }
    for (bound[0..bound_count]) |id| {
        if (std.mem.findScalar(u32, in_set[0..set_count], id) != null) return true;
    }
    return false;
}

test usesDepth {
    const header = [5]u32{ 0x07230203, 0x00010000, 0, 20, 0 };
    const decorate = (4 << 16) | 71;
    // Variable 9 at set 2, binding 2: the depth. Variable 7 at set 2, binding 0: the frame.
    const reads = header ++ [_]u32{ decorate, 7, 34, 2, decorate, 7, 33, 0, decorate, 9, 34, 2, decorate, 9, 33, 2 };
    try std.testing.expect(usesDepth(&reads));
    try std.testing.expect(!usesDepth(reads[0 .. reads.len - 8]));
    // Binding 2 of another set is the uniform block's, not a texture.
    const block = header ++ [_]u32{ decorate, 9, 34, 3, decorate, 9, 33, 2 };
    try std.testing.expect(!usesDepth(&block));
    // A module cut short reads nothing.
    try std.testing.expect(!usesDepth(reads[0 .. reads.len - 2]));
    try std.testing.expect(!usesDepth(&.{}));
}

/// An effect: its fragment shader, or null once it is removed, and the pipeline it draws with.
const Effect = struct {
    shader: ?*c.SDL_GPUShader,
    pipeline: ?*c.SDL_GPUGraphicsPipeline = null,
    /// Whether making its pipeline failed.
    failed: bool = false,
    /// Whether its shader reads the scene's depth, which is then drawn for it (`readsDepth`).
    reads_depth: bool = false,

    /// Its pipeline, made the first time it draws. Returns null if the pipeline can't be made, and
    /// the effect is left out from then on.
    fn pipelineFor(effect: *Effect, screen: Screen) ?*c.SDL_GPUGraphicsPipeline {
        if (effect.pipeline) |made| return made;
        if (effect.failed) return null;
        const fragment = effect.shader orelse return null;
        effect.pipeline = gpu.screenPassPipeline(screen.handle, screen.vertex_shader, fragment, screen.format) catch |err| {
            log.err("a mod's post effect is left out: {s}", .{@errorName(err)});
            effect.failed = true;
            return null;
        };
        return effect.pipeline;
    }
};

/// What drawing a pass needs from the GPU device.
pub const Screen = struct {
    handle: *c.SDL_GPUDevice,
    /// The screen-wide triangle's vertex shader (`shaders/bloom.glsl`).
    vertex_shader: *c.SDL_GPUShader,
    sampler: *c.SDL_GPUSampler,
    /// The finished frame's format, which the passes draw in.
    format: c.SDL_GPUTextureFormat,
    width: u32,
    height: u32,
};

/// The effects the mods have added, and the passes the next frame draws.
pub const Effects = struct {
    gpa: Allocator,
    /// Indexed by `Id`. A removed effect leaves its place empty, so the other ids don't change.
    effects: std.ArrayList(Effect) = .empty,
    passes: std.ArrayList(Pass) = .empty,
    /// The time in seconds, which the passes get.
    time: f32 = 0,
    /// The two targets the passes take turns writing into, and their size.
    targets: ?[2]*c.SDL_GPUTexture = null,
    size: [2]u32 = .{ 0, 0 },

    pub fn deinit(effects: *Effects, handle: *c.SDL_GPUDevice) void {
        for (effects.effects.items) |effect| release(handle, effect);
        effects.effects.deinit(effects.gpa);
        effects.passes.deinit(effects.gpa);
        effects.releaseTargets(handle);
    }

    /// Adds an effect of the compiled fragment shader `code`: SPIR-V words where the device takes
    /// SPIR-V, Metal's source otherwise.
    /// `reads_depth` says whether the shader reads the scene's depth (`usesDepth`).
    pub fn add(effects: *Effects, handle: *c.SDL_GPUDevice, spirv: bool, code: []const u8, reads_depth: bool) (sdl.Error || Allocator.Error)!Id {
        try effects.effects.ensureUnusedCapacity(effects.gpa, 1);
        const made = try gpu.shader(handle, spirv, c.SDL_GPU_SHADERSTAGE_FRAGMENT, code, samplers, uniform_buffers);
        effects.effects.appendAssumeCapacity(.{ .shader = made, .reads_depth = reads_depth });
        return @fromBackingInt(@intCast(effects.effects.items.len - 1));
    }

    /// Removes the effect `id` and the passes that draw it. SDL frees its shader and pipeline once
    /// the frames that use them are done.
    pub fn remove(effects: *Effects, handle: *c.SDL_GPUDevice, id: Id) void {
        const index = @backingInt(id);
        if (index >= effects.effects.items.len) return;
        release(handle, effects.effects.items[index]);
        effects.effects.items[index] = .{ .shader = null };
        var kept: usize = 0;
        for (effects.passes.items) |pass| {
            if (pass.effect == id) continue;
            effects.passes.items[kept] = pass;
            kept += 1;
        }
        effects.passes.shrinkRetainingCapacity(kept);
    }

    fn release(handle: *c.SDL_GPUDevice, effect: Effect) void {
        if (effect.pipeline) |made| c.SDL_ReleaseGPUGraphicsPipeline(handle, made);
        if (effect.shader) |made| c.SDL_ReleaseGPUShader(handle, made);
    }

    /// Sets the passes the next frame draws, in order, and the time in seconds. Passes past
    /// `max_passes` and passes of removed effects are left out.
    pub fn set(effects: *Effects, passes: []const Pass, time: f32) void {
        effects.time = time;
        effects.passes.clearRetainingCapacity();
        effects.passes.ensureTotalCapacity(effects.gpa, max_passes) catch return;
        for (passes) |pass| {
            if (effects.passes.items.len == max_passes) break;
            const index = @backingInt(pass.effect);
            if (index >= effects.effects.items.len or effects.effects.items[index].shader == null) continue;
            effects.passes.appendAssumeCapacity(pass);
        }
    }

    /// Whether a pass of the next frame reads the scene's depth, which the device then draws for
    /// it (`Gpu.drawDepth`).
    pub fn readsDepth(effects: *const Effects) bool {
        for (effects.passes.items) |pass| {
            if (effects.effects.items[@backingInt(pass.effect)].reads_depth) return true;
        }
        return false;
    }

    /// Whether the next frame draws a pass at `stage`.
    pub fn drawsAt(effects: *const Effects, stage: Stage) bool {
        for (effects.passes.items) |pass| if (pass.stage == stage) return true;
        return false;
    }

    /// Draws the passes at `stage` over `shown`, and returns the texture to show after them. That
    /// is `shown` itself if there are no passes at `stage` or they can't be drawn (the log says
    /// why).
    /// `depth` is the scene's depth, or a texture of nothing where no pass reads it.
    pub fn draw(effects: *Effects, commands: *c.SDL_GPUCommandBuffer, screen: Screen, stage: Stage, shown: *c.SDL_GPUTexture, frame_image: *c.SDL_GPUTexture, depth: *c.SDL_GPUTexture) *c.SDL_GPUTexture {
        if (!effects.drawsAt(stage)) return shown;
        const targets = effects.ensureTargets(screen) catch |err| {
            log.err("the mods' post effects are left out: {s}", .{@errorName(err)});
            return shown;
        };
        var source = shown;
        for (effects.passes.items) |pass| {
            if (pass.stage != stage) continue;
            const effect = &effects.effects.items[@backingInt(pass.effect)];
            const pipeline = effect.pipelineFor(screen) orelse continue;
            // Each pass writes into the target it doesn't read.
            const into = if (source == targets[0]) targets[1] else targets[0];
            const uniforms: Uniforms = .{
                .size_time = .{ @floatFromInt(screen.width), @floatFromInt(screen.height), effects.time, 0 },
                .parameters = pass.parameters,
            };
            gpu.drawScreenPass(commands, into, pipeline, screen.sampler, &.{ source, frame_image, depth }, std.mem.asBytes(&uniforms)) catch |err| {
                log.err("a mod's post effect is left out: {s}", .{@errorName(err)});
                continue;
            };
            source = into;
        }
        return source;
    }

    /// The two targets, made again if the frame's size has changed.
    fn ensureTargets(effects: *Effects, screen: Screen) sdl.Error![2]*c.SDL_GPUTexture {
        if (effects.targets) |made| {
            if (effects.size[0] == screen.width and effects.size[1] == screen.height) return made;
            effects.releaseTargets(screen.handle);
        }
        const first = try target(screen);
        errdefer c.SDL_ReleaseGPUTexture(screen.handle, first);
        const made: [2]*c.SDL_GPUTexture = .{ first, try target(screen) };
        effects.targets = made;
        effects.size = .{ screen.width, screen.height };
        return made;
    }

    fn releaseTargets(effects: *Effects, handle: *c.SDL_GPUDevice) void {
        const made = effects.targets orelse return;
        for (made) |texture| c.SDL_ReleaseGPUTexture(handle, texture);
        effects.targets = null;
    }
};

fn target(screen: Screen) sdl.Error!*c.SDL_GPUTexture {
    var info = std.mem.zeroes(c.SDL_GPUTextureCreateInfo);
    info.type = c.SDL_GPU_TEXTURETYPE_2D;
    info.format = screen.format;
    info.usage = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
    info.width = screen.width;
    info.height = screen.height;
    info.layer_count_or_depth = 1;
    info.num_levels = 1;
    info.sample_count = c.SDL_GPU_SAMPLECOUNT_1;
    return c.SDL_CreateGPUTexture(screen.handle, &info) orelse fail("SDL_CreateGPUTexture");
}

test "a frame's passes leave out effects that aren't there, and those past the most" {
    var effects: Effects = .{ .gpa = std.testing.allocator };
    defer {
        effects.effects.deinit(effects.gpa);
        effects.passes.deinit(effects.gpa);
    }
    // Two effects without shaders a test can make: the first stands, the second was removed.
    try effects.effects.append(effects.gpa, .{ .shader = @ptrFromInt(0x1000) });
    try effects.effects.append(effects.gpa, .{ .shader = null });
    const kept: Id = @fromBackingInt(0);
    const removed: Id = @fromBackingInt(1);
    var passes: [max_passes + 3]Pass = undefined;
    for (&passes, 0..) |*pass, at| pass.* = .{ .effect = if (at == 1) removed else kept, .stage = if (at % 2 == 0) .before_hud else .after_hud };
    passes[2].effect = @fromBackingInt(7);
    effects.set(&passes, 1.5);
    try std.testing.expectEqual(max_passes, effects.passes.items.len);
    for (effects.passes.items) |pass| try std.testing.expectEqual(kept, pass.effect);
    try std.testing.expectEqual(1.5, effects.time);
    try std.testing.expect(effects.drawsAt(.before_hud) and effects.drawsAt(.after_hud));
    // None set, none drawn.
    effects.set(&.{}, 2);
    try std.testing.expect(!effects.drawsAt(.before_hud));
}
