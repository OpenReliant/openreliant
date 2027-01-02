//! The GPU device: draws what Surrender's Direct3D driver hands over as Direct3D 7 drew it, with
//! SDL's GPU interface, on Metal, Vulkan or Direct3D 12. It stands where `IDirect3DDevice7` stood
//! ([`device.zig`](../engine/surrender/srd3d/device.zig)).
//!
//! The game's textures are small, and its draws are too: the driver draws a strip, a fan or one
//! blended polygon at a time. So each texture is a layer of an array holding the textures of its
//! size and levels, each vertex names its layer, and consecutive draws with the same render states
//! go to the GPU as one. `shaders/device.glsl` does what Direct3D 7's texture stages did.
//!
//! **Improvements**, each of which `Settings.original` turns off: the frame is drawn at the
//! display's own resolution, with several samples a pixel; textures are filtered trilinearly,
//! sixteen times anisotropic, and magnified with a Catmull-Rom filter, where the original filtered
//! bilinearly from the nearest level; colour is 32-bit, where the original drew in 16 bits; the
//! key lights cast shadows (`gpu/shadows.zig`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const c = @import("sdl");
const Window = @import("window.zig").Window;

const openreliant = @import("openreliant");
const device = openreliant.engine.surrender.srd3d.device;
const srd3d = openreliant.engine.surrender.srd3d.srd3d;
const srapiext = openreliant.engine.surrender.surrenderlib.srapiext;
const srshadow = openreliant.engine.surrender.surrenderlib.srshadow;
const srtexture = openreliant.engine.surrender.surrenderlib.srtexture;
const srgb = openreliant.engine.surrender.colour;
const Geometry = @import("gpu/geometry.zig").Geometry;
pub const shadow = @import("gpu/shadows.zig");
pub const effects = @import("gpu/effects.zig");
pub const variants = @import("gpu/variants.zig");
pub const programs = @import("gpu/programs.zig");
const sdl = @import("sdl.zig");

const macos = @import("macos.zig");
const builtin = @import("builtin");
const log = std.log.scoped(.gpu);

pub const Error = sdl.Error || Allocator.Error;
const fail = sdl.fail;

/// How the frame is drawn beyond what the original did.
pub const Settings = struct {
    /// 16-bit colour, dithered, as the original's 16-bit display modes drew: into a 16-bit colour
    /// buffer where the GPU draws into one, with a 16-bit depth buffer.
    sixteen_bit: bool = false,
    /// Samples a pixel, for anti-aliasing: 1, 2, 4 or 8, cut to what the GPU offers. The original
    /// took one.
    samples: u8 = 4,
    filter: Filter = .crisp,
    /// Bleeds a little light out of the frame's bright parts, its lights, glows, flares and the
    /// sun, as a camera does. The original drew none.
    bloom: bool = true,
    /// The sun's light in the space between the ships: shafts of shade behind what stands in
    /// front of the sun, its glare, and the glow of dust where a scene has any (`Gpu.sunDrawn`).
    /// It is part of the bloom's passes, so it needs the bloom. The original drew none.
    volumetric_light: bool = true,
    /// Whether highlights go brighter than white where the window's display can show it (`Output`).
    hdr: bool = true,
    /// How bright white and the highlights are in HDR (`Output`).
    hdr_levels: HdrLevels = .{},
    /// Dithers 32-bit colour as well, which keeps a dark gradient from banding.
    dither: bool = true,
    /// Waits for the display to show each frame, as DirectDraw's flip did.
    vsync: bool = true,
    /// Lights each pixel with the game's own directional and point lights, rather than each
    /// vertex, so that hulls of few polygons shade smoothly. The original lit each vertex.
    pixel_lighting: bool = true,
    /// Lights and filters in linear light, where the original lit the encoded colours: textures and
    /// colours are decoded, lit, and encoded again as each pixel is written. What is blended, the
    /// game's effects among it, is blended encoded, as it was made to be, into a frame of floats
    /// that eases what is stacked past white rather than clipping it. 16-bit colour keeps the
    /// original's way.
    linear_light: bool = true,
    /// Shadows from the key lights (`gpu/shadows.zig`), where each pixel is lit. The original drew
    /// none.
    shadows: Shadows = .high,
    /// Shadows in the cockpit as well: the canopy's struts on the dashboard.
    cockpit_shadows: bool = true,
    /// Shades the material maps of mod textures (`srtexture.Image.Maps`) when lighting each pixel:
    /// the surface normals, and the highlights from its roughness and metalness, instead of the
    /// driver's highlight pass. The original has no material maps.
    materials: bool = true,
    /// The frames' size, a share of the window's own at the display's density, or a size in pixels
    /// whatever the window's, which shows them scaled to fit.
    size: device.FrameSize = .window,

    pub const Shadows = shadow.Quality;
    pub const HdrLevels = device.HdrLevels;

    pub const Filter = enum {
        /// As the original: bilinear, from the nearest level.
        original,
        /// Trilinear, sixteen times anisotropic: steady at a distance and sharp at an angle.
        trilinear,
        /// Trilinear, and magnified with a Catmull-Rom filter: as sharp as the textures allow.
        crisp,
    };

    /// The original's look: 16-bit colour, one sample a pixel, bilinear filtering.
    pub const original: Settings = .{
        .sixteen_bit = true,
        .samples = 1,
        .filter = .original,
        .bloom = false,
        .volumetric_light = false,
        .hdr = false,
        .dither = false,
        .pixel_lighting = false,
        .linear_light = false,
        .shadows = .off,
        .materials = false,
    };
};

/// A vertex as the shader takes it: the driver's, less the specular colour, which Direct3D 7 left
/// unused with specular lighting off, and with its texture's layer.
const Vertex = extern struct {
    position: [4]f32,
    /// The driver's colour: its bytes blue, green, red and alpha.
    diffuse: u32,
    uv: [2]f32,
    /// -1 for none.
    layer: i32,
    /// For lighting each pixel: where it stands in the camera's frame, its normal there, and the
    /// lights that don't reach it, all ones for none.
    view: [3]f32,
    normal: [3]f32,
    light_mask: u32,
    /// What its pixels take besides their lights and colours.
    shading: Shading,

    comptime {
        std.debug.assert(@sizeOf(Vertex) == 64);
    }
};

/// A draw's shading as the shader reads it from each vertex, one word: the shadows its pixels take
/// in the low byte, how its texture is magnified in the next two bits, whether the key lights reach
/// past its terminator in the one after, whether its texture's normal map and material map are
/// shaded in the two after that, whether the normal map holds two channels (BC5 or RG16) in the
/// one after that, whether it is drawn as a hologram in the one after that, whether its
/// texture's emissive map is shaded in the one after that, whether a mod's surface function makes
/// it see-through in the one after that, how it keeps the light that mustn't bloom in the two
/// after that, whether it multiplies its colour by its alpha itself in the one after that, whether
/// it adds its light to what lies behind in linear light in the one after that, and whether it is a
/// glow in the one after that.
const Shading = packed struct(u32) {
    receives: device.Receives,
    magnify: srtexture.Image.Magnify,
    soft_terminator: bool,
    normal_map: bool = false,
    material_map: bool = false,
    /// The normal map holds x and y alone, in BC5 or at 16 bits, z left for the shader to work out,
    /// and the length of the normals' mean is in the material map's alpha (`srtexture.Image.Maps`).
    two_channel_normals: bool = false,
    /// It is drawn as a hologram (`device.State.hologram`).
    hologram: bool = false,
    emissive_map: bool = false,
    /// A mod's surface function makes it see-through (`device.State.see_through`).
    see_through: bool = false,
    /// How it keeps the light that mustn't bloom in the scene's alpha (`HeldBloom`).
    held_bloom: HeldBloom = .left,
    /// It multiplies its colour by its alpha itself, and is added at full strength, so that its
    /// alpha can carry the light it holds back (`HeldBloom.added`).
    premultiplies: bool = false,
    /// It adds its light to what lies behind it in linear light (`Run.adds_linearly`).
    adds_linearly: bool = false,
    /// It is a glow of the world's, such as a shot, an engine's glow, a fireball or a lit window, or a
    /// star, which HDR draws brighter (`isEffect`).
    effect: bool = false,
    _unused: u10 = 0,

    /// Whether a draw into the scene, whose vertices are lit or not, is a glow of the world's or a
    /// star: added to the scene, unlit, and, but for the stars' points and streaks, behind what stands
    /// nearer. Of what tests no depth, the sun is left as it is, whose light the last pass adds, and so
    /// are the lens flares, which are dimmer than what makes them.
    fn isEffect(state: device.State, primitive: device.Primitive, lit: bool) bool {
        const factors = state.blend orelse return false;
        const star = primitive == .points or primitive == .lines;
        return factors.adds() and (state.depth.testing or star) and !lit and !state.hologram and !state.adds_linearly and state.receives != .cockpit;
    }

    /// A draw's shading, its texture's maps shaded where `materials` (`Gpu.shadesMaterials`).
    fn of(state: device.State, materials: bool) Shading {
        const maps: srtexture.Image.Maps = if (state.texture) |image| (if (materials) image.maps else .{}) else .{};
        return .{
            .receives = state.receives,
            .magnify = if (state.texture) |image| image.magnify else .sharp,
            .soft_terminator = state.soft_terminator,
            .normal_map = maps.normal != null,
            .material_map = maps.orm != null,
            .two_channel_normals = if (maps.normal) |levels| levels[0].format == .bc5 or levels[0].format == .rg16 else false,
            .hologram = state.hologram,
            // The loadout's holograms don't glow.
            .emissive_map = maps.emissive != null and !state.hologram,
            .see_through = state.see_through,
        };
    }
};

/// The textures the device's fragment shader reads: the texture array, the shadows' maps, the
/// array's normal maps and material maps, the reflections' cube, the array's emissive maps, and
/// what lies behind the draws that add their light linearly (`Gpu.drawBehind`), and the panels
/// the flight display's instruments can be drawn into (`Gpu.drawPanels`).
const fragment_samplers = 8;

/// The uniform buffers the device's fragment shader reads: the frame's settings, its lights, its
/// shadows, and what the variants with mods' functions read (`variants.Uniforms`).
const fragment_uniforms = 4;

/// The most lights the shader takes in a frame. The driver lights the vertices with the rest.
const max_lights = 64;

/// The frame's directional and point lights as the shader takes them, in std140's layout.
const Lighting = extern struct {
    /// How many of `lights` there are, in the first.
    count: [4]u32 = @splat(0),
    lights: [max_lights]Light = @splat(.{}),

    const Light = extern struct {
        /// Red, green and blue; the fourth is unused.
        colour: [4]f32 = @splat(0),
        /// For a directional light, toward it, as long as its intensity; for a point light, where
        /// it stands, and its reach.
        vector: [4]f32 = @splat(0),
        mask: u32 = 0,
        kind: Kind = .directional,
        /// 1 where a caster shades what it lights.
        shadowed: u32 = 0,
        /// 1 where it reaches only the pixels whose light masks ask for it.
        inclusive: u32 = 0,

        const Kind = enum(u32) { directional = 0, point = 1 };
    };

    /// Takes as many of `list` as the shader does, from the first, and returns how many: their
    /// colours in linear light, where it is `linear`.
    fn take(lighting: *Lighting, list: []const device.Light, linear: bool) usize {
        const count = @min(list.len, max_lights);
        for (list[0..count], lighting.lights[0..count]) |light, *taken| {
            taken.* = switch (light.kind) {
                .directional => |directional| .{
                    .colour = colourOf(directional.colour, 1, linear),
                    .vector = .{ directional.toward[0], directional.toward[1], directional.toward[2], 0 },
                    .mask = light.mask,
                    .kind = .directional,
                    .shadowed = @intFromBool(light.shadowed),
                    .inclusive = @intFromBool(light.inclusive),
                },
                .point => |point| .{
                    .colour = colourOf(point.colour, point.intensity, linear),
                    .vector = .{ point.position[0], point.position[1], point.position[2], point.reach },
                    .mask = light.mask,
                    .kind = .point,
                    .inclusive = @intFromBool(light.inclusive),
                },
            };
        }
        lighting.count[0] = @intCast(count);
        return count;
    }

    /// A light's colour times `intensity`, decoded into linear light first where `linear`.
    fn colourOf(colour: [3]f32, intensity: f32, linear: bool) [4]f32 {
        var taken: [4]f32 = @splat(0);
        for (taken[0..3], colour) |*channel, given| channel.* = (if (linear) srgb.decoded(given) else given) * intensity;
        return taken;
    }

    comptime {
        std.debug.assert(@sizeOf(Light) == 48);
        std.debug.assert(@offsetOf(Lighting, "lights") == 16);
        // SDL's Vulkan device binds 4 KiB of each uniform push, so the shader sees no more.
        std.debug.assert(@sizeOf(Lighting) <= 4096);
    }
};

/// The primitives the shader draws; strips and fans go as lists.
const Topology = enum { points, lines, triangles };

/// What picks a pipeline: the topology, the render states, the variant of the fragment shader
/// (`gpu/variants.zig`), 0 for OpenReliant's own, and how the draw keeps the light that mustn't
/// bloom.
const PipelineKey = struct {
    topology: Topology,
    depth: srd3d.Depth,
    blend: ?srd3d.Factors,
    into: Into = .scene,
    variant: u16 = 0,
    held_bloom: HeldBloom = .left,
};

/// How a draw keeps the light that mustn't bloom in the scene's alpha, which the bloom takes off
/// before it blooms (`shaders/bloom.glsl`), while the bloom is on and the scene has an alpha
/// (`Gpu.holds_bloom`). Only a mod's surface function holds light back, by its registration's
/// `bloom` and the pixel's (`Surface.bloom` in `shaders/device.glsl`).
const HeldBloom = enum(u2) {
    /// It leaves the alpha as it is: drawn over the finished frame or into the reflections, blended
    /// by its alpha, which the blend needs, or added with OpenReliant's own shader, which holds
    /// nothing back.
    left,
    /// A solid draw replaces it with the light it holds back, none unless a mod's surface function
    /// holds some, so that a solid model drawn over a glow that holds light back blooms in full.
    replaced,
    /// A mod's surface function on a surface added over the scene adds the light it holds back.
    added,

    /// How a draw into `into` keeps it: into what lies behind as into the scene, so that the runs
    /// drawn there blend as they do in the scene.
    fn of(into: Into, blend: ?srd3d.Factors, variant: u16) HeldBloom {
        if (into == .finished or into == .reflections) return .left;
        const factors = blend orelse return .replaced;
        return if (variant != 0 and factors.adds()) .added else .left;
    }
};

/// What a pass of the device's shader draws into: the scene, in floats where the device lights in
/// linear light, several samples a pixel and with a depth buffer; the finished frame, which the
/// display is drawn over, of one sample and no depth; a face of the reflections' cube, in the
/// scene's format, of one sample and no depth; or what lies behind the draws that add their light
/// linearly (`Gpu.drawBehind`), the scene before the first of them, in the scene's format, of one
/// sample and no depth; or the depth that is read back (`Gpu.drawDepth`), of one sample and no
/// colour.
const Into = enum { scene, finished, reflections, behind, depth };

/// The pipeline that draws a run of the scene, of `key`, into what lies behind (`Gpu.drawBehind`):
/// its states as the scene's, but for the depth buffer, which the target has none of. The runs
/// before the first that adds linearly are the background layer's, which doesn't use it.
fn behindKey(key: PipelineKey) PipelineKey {
    var behind = key;
    behind.into = .behind;
    behind.depth = .{ .testing = false, .writing = false };
    return behind;
}

/// The pipeline that draws a run of the scene, of `key`, into the depth that is read back
/// (`Gpu.drawDepth`): its topology and its depth test, with no colour, drawn by `depth.glsl`,
/// which shades nothing.
fn depthKey(key: PipelineKey) PipelineKey {
    return .{ .topology = key.topology, .depth = key.depth, .blend = null, .into = .depth };
}

/// The pipelines the device makes as it starts (`Gpu.prepare`): the scene's, for each layer and
/// blend mode in each topology, and those that test no depth again for what is drawn over the
/// finished frame, into the reflections and into what lies behind, which have no depth buffer.
/// Each once, though layers and modes share them.
const prepared = keys: {
    const layers = std.enums.values(srd3d.Layer);
    const modes = std.enums.values(srapiext.Material.Blend);
    const topologies = std.enums.values(Topology);
    var found: [layers.len * modes.len * topologies.len * 4]PipelineKey = undefined;
    var count: usize = 0;
    @setEvalBranchQuota(40_000);
    for (layers) |layer| for (modes) |mode| for (topologies) |drawn| {
        const scene: PipelineKey = .{ .topology = drawn, .depth = srd3d.depth(layer, mode), .blend = srd3d.factors(mode) };
        var over = scene;
        over.into = .finished;
        var reflected = scene;
        reflected.into = .reflections;
        for ([_]PipelineKey{ scene, over, reflected, behindKey(scene) }) |key| {
            if (key.into != .scene and key.depth.testing) continue;
            const known = for (found[0..count]) |seen| {
                if (std.meta.eql(seen, key)) break true;
            } else false;
            if (known) continue;
            found[count] = key;
            count += 1;
        }
    };
    break :keys found[0..count].*;
};

/// A texture's size, levels and format: textures alike share arrays.
const Shape = struct { width: u32, height: u32, levels: u32, format: srtexture.Level.Format = .rgba8 };

/// The most layers an array takes: the fewest Vulkan guarantees. More textures of a shape go to a
/// second array.
const max_layers = 256;

/// The layers a new array of the cache's largest textures, 256x256, starts with; it grows as more
/// come (`Gpu.uploadTextures`).
const first_layers = 16;

/// The side of the cache's largest textures.
const cache_side = 256;

/// The number of layers a new array of `shape` starts with: as many as fit in the memory that
/// `first_layers` of the cache's largest textures use, and at least one, so large mod textures
/// don't reserve more memory than they use.
fn firstLayers(shape: Shape) u32 {
    const room = first_layers * cache_side * cache_side;
    return std.math.clamp(room / (shape.width * shape.height), 1, first_layers);
}

test firstLayers {
    try std.testing.expectEqual(first_layers, firstLayers(.{ .width = 256, .height = 256, .levels = 9 }));
    try std.testing.expectEqual(first_layers, firstLayers(.{ .width = 8, .height = 4, .levels = 1 }));
    try std.testing.expectEqual(4, firstLayers(.{ .width = 512, .height = 512, .levels = 10 }));
    try std.testing.expectEqual(1, firstLayers(.{ .width = 4096, .height = 4096, .levels = 13 }));
}

const Array = struct {
    shape: Shape,
    texture: *c.SDL_GPUTexture,
    capacity: u32,
    count: u32,
    /// Its textures' maps of each kind, each at its texture's layer (`mapFormat`): made as the
    /// first texture with such a map goes up.
    maps: std.EnumArray(MapKind, ?*c.SDL_GPUTexture) = .initFill(null),
    /// The layers whose textures were let go of (`Gpu.release`), which the next textures of its
    /// shape take before it grows.
    free: std.ArrayList(u16) = .empty,
};

/// The kinds of map a texture can have (`srtexture.Image.Maps`).
const MapKind = std.meta.FieldEnum(srtexture.Image.Maps);

/// A texture `Gpu.uploadTextures` made for an array, which takes its place once nothing can fail
/// any more: a larger one for the array's texture or for one of its maps, which takes its layers,
/// or the first texture of a kind of map.
const Made = struct {
    array: u16,
    /// The kind of map it holds, or null for the array's own texture.
    map: ?MapKind,
    texture: *c.SDL_GPUTexture,
};

/// The memory the finest levels of one array's layers take at most. A larger array wastes more
/// in the layers it has yet to fill, and takes twice its size for a moment each time it grows,
/// which a few dozen 4096 by 4096 textures in one array made gigabytes of.
const array_bytes = 256 * 1024 * 1024;

/// The most layers an array of `shape` takes: as many as `array_bytes` hold, at least one and at
/// most `max_layers`. More textures of the shape go to another array. The game's own textures,
/// 256 by 256 at most, get `max_layers`.
fn mostLayers(shape: Shape) u32 {
    const layer = @max(shape.format.size(shape.width, shape.height), 1);
    return @intCast(std.math.clamp(array_bytes / layer, 1, max_layers));
}

test mostLayers {
    try std.testing.expectEqual(max_layers, mostLayers(.{ .width = 256, .height = 256, .levels = 9 }));
    // Mods' pictures: 16 of 4096 by 4096 compressed, 4 uncompressed, and 8 of 8192 by 4096.
    try std.testing.expectEqual(16, mostLayers(.{ .width = 4096, .height = 4096, .levels = 13, .format = .bc7 }));
    try std.testing.expectEqual(4, mostLayers(.{ .width = 4096, .height = 4096, .levels = 13 }));
    try std.testing.expectEqual(8, mostLayers(.{ .width = 8192, .height = 4096, .levels = 14, .format = .bc7 }));
    try std.testing.expectEqual(1, mostLayers(.{ .width = 8192, .height = 8192, .levels = 14 }));
}

/// The layers an array of `shape` that holds `count` textures grows to: the next power of two, at
/// most `mostLayers`.
fn grownCapacity(shape: Shape, count: u32) u32 {
    return @min(std.math.ceilPowerOfTwoAssert(u32, count), mostLayers(shape));
}

/// The format of the arrays of material maps, whose values are linear.
const map_format = c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;

/// The SDL format of textures of `format`, read decoded from sRGB where `decoded`: the images, in
/// linear light, so that sampling decodes them.
fn sdlFormat(format: srtexture.Level.Format, decoded: bool) c.SDL_GPUTextureFormat {
    return switch (format) {
        .rgba8 => if (decoded) c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB else c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM,
        .bc1 => if (decoded) c.SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM_SRGB else c.SDL_GPU_TEXTUREFORMAT_BC1_RGBA_UNORM,
        .bc3 => if (decoded) c.SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM_SRGB else c.SDL_GPU_TEXTUREFORMAT_BC3_RGBA_UNORM,
        .bc5 => c.SDL_GPU_TEXTUREFORMAT_BC5_RG_UNORM,
        .bc7 => if (decoded) c.SDL_GPU_TEXTUREFORMAT_BC7_RGBA_UNORM_SRGB else c.SDL_GPU_TEXTUREFORMAT_BC7_RGBA_UNORM,
        .rgba16 => c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_UNORM,
        .rg16 => c.SDL_GPU_TEXTUREFORMAT_R16G16_UNORM,
    };
}

/// The compressed formats `handle` takes for texture arrays, plain and decoded from sRGB alike.
fn compressedFormats(handle: *c.SDL_GPUDevice) std.EnumSet(srtexture.Level.Format) {
    var taken: std.EnumSet(srtexture.Level.Format) = .empty;
    for (std.enums.values(srtexture.Level.Format)) |format| {
        if (!format.compressed()) continue;
        const both = for ([_]bool{ false, true }) |decoded| {
            if (!c.SDL_GPUTextureSupportsFormat(handle, sdlFormat(format, decoded), c.SDL_GPU_TEXTURETYPE_2D_ARRAY, c.SDL_GPU_TEXTUREUSAGE_SAMPLER)) break false;
        } else true;
        if (both) taken.insert(format);
    }
    return taken;
}

/// The formats of a compressed array's maps: normal maps in two channels, material maps and
/// emissive maps in four.
pub const compressed_normals: srtexture.Level.Format = .bc5;
pub const compressed_materials: srtexture.Level.Format = .bc7;
pub const compressed_emissive: srtexture.Level.Format = .bc7;

/// The SDL format of the maps of `kind` beside images of `format`. Normal and material maps hold
/// linear values, an uncompressed normal map two channels of 16 bits; an emissive map holds
/// colours, read decoded from sRGB where `decoded`, as the images are.
fn mapFormat(kind: MapKind, format: srtexture.Level.Format, decoded: bool) c.SDL_GPUTextureFormat {
    return switch (kind) {
        .normal => sdlFormat(if (format.compressed()) compressed_normals else .rg16, false),
        .orm => if (format.compressed()) sdlFormat(compressed_materials, false) else map_format,
        .emissive => sdlFormat(if (format.compressed()) compressed_emissive else .rgba8, decoded),
    };
}

/// The reflections' cube's side in pixels, and its mipmap levels, down to a pixel.
const reflection_side = 256;
const reflection_levels = std.math.log2_int(u32, reflection_side) + 1;

/// A cube's faces.
const cube_face_count = 6;

/// The reflections' sampler: trilinear between the cube's levels, the faces' edges held.
fn reflectionSampler(handle: *c.SDL_GPUDevice) sdl.Error!*c.SDL_GPUSampler {
    var info = std.mem.zeroes(c.SDL_GPUSamplerCreateInfo);
    info.min_filter = c.SDL_GPU_FILTER_LINEAR;
    info.mag_filter = c.SDL_GPU_FILTER_LINEAR;
    info.mipmap_mode = c.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR;
    info.address_mode_u = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    info.address_mode_v = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    info.address_mode_w = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
    info.max_lod = reflection_levels;
    return c.SDL_CreateGPUSampler(handle, &info) orelse fail("SDL_CreateGPUSampler");
}

/// Where a texture lies: its array and its layer. The device keeps it as the handle of the image's
/// texture (`srtexture.Image.texture`), as the driver's `texture_upload` keeps the device texture
/// it makes.
const Slot = packed struct(u32) {
    layer: u16,
    array: u16,

    /// Where the texture made of `image` lies; null for an image never drawn.
    fn of(image: srtexture.Image) ?Slot {
        const texture = image.texture orelse return null;
        return .ofHandle(texture.handle);
    }

    fn ofHandle(handle: usize) Slot {
        return @bitCast(@as(u32, @intCast(handle)));
    }

    /// The handle an image keeps for it.
    fn asHandle(slot: Slot) usize {
        return @as(u32, @bitCast(slot));
    }
};

/// A run of the frame's indices drawn with one pipeline and one array.
const Run = struct {
    key: PipelineKey,
    /// Its surface function's parameters, where its variant has one.
    parameters: [4]f32 = @splat(0),
    /// The share of its surface function's light that blooms (`variants.Picked.bloom`).
    bloom: f32 = 1,
    /// What turns a point of the camera's frame into its object's, where its variant has a surface
    /// function (`device.Frame.toObject`).
    object: [3][4]f32 = variants.no_object,
    /// The face of the reflections' cube it is drawn into, or null for the frame.
    face: ?u3 = null,
    /// Null while no vertex of the run has a texture.
    array: ?u16,
    /// Read held at its texture's edges (`edge_sampler`): a point-filtered draw's, which the
    /// original never filtered past its edges.
    held: bool = false,
    /// It adds its light to what lies behind it in linear light, as light adds, rather than to the
    /// encoded colour as the game's effects add theirs: a draw of the scene that adds, of an object
    /// that asks for it (`device.State.adds_linearly`). It reads what lies behind from the scene
    /// drawn before the frame's first such run (`Gpu.drawBehind`).
    adds_linearly: bool = false,
    /// It is part of the cockpit (`device.Receives.cockpit`), which the depth that is read back
    /// leaves out: the cockpit is no part of the scene outside.
    cockpit: bool = false,
    /// The panel a run drawn over the finished frame goes into instead (`device.State.panel`).
    panel: ?device.Panel = null,
    first: u32,
    count: u32,
};

/// A texture placed in its layer this frame, with its maps, to go up to the GPU before the frame is
/// drawn. An image freed before then takes its upload with it (`Gpu.release`).
const Upload = struct {
    levels: []const srtexture.Level,
    maps: srtexture.Image.Maps = .{},
    slot: Slot,
    /// The image whose pixels go up, which is told when the GPU holds them (`Image.held`).
    image: ?*srtexture.Image = null,
};

pub const Gpu = struct {
    gpa: Allocator,
    handle: *c.SDL_GPUDevice,
    window: *c.SDL_Window,
    capture_only: bool,
    /// The frame that waits to be drawn (`open`).
    opened: ?Opened = null,
    /// Whether the window still has to take the vsync of the settings (`updateVsync`).
    vsync_changed: bool = false,
    settings: Settings,
    samples: c.SDL_GPUSampleCount,
    /// Lights in linear light, into a frame of floats (`Settings.linear_light`).
    linear: bool,
    /// What the scene is drawn into: floats where it lights in linear light, the display's own
    /// format otherwise.
    colour_format: c.SDL_GPUTextureFormat,
    /// Whether the scene's alpha keeps the light that mustn't bloom (`HeldBloom`): while the bloom is
    /// on, in a format with an alpha (`floatFormat`).
    holds_bloom: bool,
    /// What the finished frame is kept in, encoded for the display, which the display is drawn over.
    finish_format: c.SDL_GPUTextureFormat,
    /// Whether the window may show HDR, and what it shows now (`updateOutput`).
    hdr: bool = false,
    output: Output = .{},
    /// The display the window opened on (`updateOutput`).
    opened_on: c.SDL_DisplayID = 0,
    /// Compositions the window has refused, which are not asked for again.
    refused: std.EnumSet(Output.Composition) = .empty,
    depth_format: c.SDL_GPUTextureFormat,
    vertex_shader: *c.SDL_GPUShader,
    fragment_shader: *c.SDL_GPUShader,
    /// The stages that draw the scene's depth as it is read back (`drawDepth`, `depth.glsl`).
    depth_vertex_shader: *c.SDL_GPUShader,
    depth_fragment_shader: *c.SDL_GPUShader,
    sampler: *c.SDL_GPUSampler,
    /// What the images drawn over the finished frame, the display's and the menus', and the
    /// point-filtered draws, the background image's, are read with: as `sampler`, but held at their
    /// edges rather than wrapping, as Direct3D 7 wrapped the scene's textures, so that a filter at an
    /// image's edge reads nothing from its far side.
    edge_sampler: *c.SDL_GPUSampler,
    /// What the screen's passes read with: no wrapping, so a blur does not pull in the far edge.
    screen_sampler: *c.SDL_GPUSampler,
    /// The screen's passes (`shaders/bloom.glsl`): the bloom's, and the last, which finishes the
    /// frame, adding the bloom back and easing a frame of floats into the display's.
    screen_vertex_shader: ?*c.SDL_GPUShader = null,
    screen_fragment_shader: ?*c.SDL_GPUShader = null,
    /// Draws the bloom's passes, into targets of the scene's format.
    bloom_pipeline: ?*c.SDL_GPUGraphicsPipeline = null,
    /// Draws the last pass, into the finished frame.
    finish_pipeline: ?*c.SDL_GPUGraphicsPipeline = null,
    /// Puts the finished frame on the screen through the gamma ramp, in the swapchain's format,
    /// which it was made for; made the first time the brightness is other than 1.
    gamma_pipeline: ?*c.SDL_GPUGraphicsPipeline = null,
    gamma_format: c.SDL_GPUTextureFormat = c.SDL_GPU_TEXTUREFORMAT_INVALID,
    /// Writes an HDR frame into a screenshot with 8 bits per channel; made the first screenshot of
    /// one (`capture`).
    screenshot_pipeline: ?*c.SDL_GPUGraphicsPipeline = null,
    /// Whether the GPU takes SPIR-V, rather than Metal's shaders.
    spirv: bool,
    /// The brightness the display's gamma ramp is set to (`Device.gamma`): 1 puts the finished
    /// frame on the screen as it is. Where the ramp's pass can't be made, the frame goes as it is.
    brightness: f32 = 1,
    gamma_failed: bool = false,
    /// The frame's sun (`Device.sun`), whose light the frame's finish draws (`sunDrawn`).
    sun: device.Sun = .{},
    /// The scene's depth as this frame read it back (`drawDepth`), or null where nothing reads it.
    read_depth: ?*c.SDL_GPUTexture = null,
    /// Whether the screen's passes are OpenReliant's own. A mod's `bloom.glsl` in their place
    /// (`programs.Replacements`) may have no pass for the sun's light, as one written before that
    /// pass has none, so the light is left out with it.
    own_screen_passes: bool = true,
    pipelines: std.AutoHashMapUnmanaged(PipelineKey, *c.SDL_GPUGraphicsPipeline) = .empty,
    /// Whether the log has said that an image whose pixels were let go of was drawn again
    /// (`warnReleased`).
    warned_released: bool = false,
    arrays: std.ArrayList(Array) = .empty,
    /// The textures placed and changed that wait to go up to the GPU, oldest first.
    uploads: std.ArrayList(Upload) = .empty,
    /// How many of `uploads`, from the first, the frame being recorded copies up. They are done,
    /// and their images told that the GPU holds their pixels, only once the frame has gone to the
    /// GPU (`sent`); until then they wait, so that a frame that fails loses none of them.
    sending: usize = 0,
    /// The textures `uploadTextures` has made, which nothing has taken yet (`Made`).
    made: std.ArrayList(Made) = .empty,
    /// The layers of the textures handed back this frame (`release`), which go to their arrays'
    /// free lists as the next frame begins, since this frame may still draw from them.
    released: std.ArrayList(Slot) = .empty,
    /// Set by `deinit`. Textures handed back after that are ignored: the texture table's images are
    /// freed after the GPU when openreliant quits. The GPU's memory outlasts them, since openreliant
    /// makes it in the arena that lasts the whole run.
    closed: bool = false,
    /// A white texel, bound for runs with no texture.
    blank: Slot = undefined,
    /// A texel bound for the maps of an array without them, which the shader never reads.
    no_maps: *c.SDL_GPUTexture = undefined,
    /// OpenReliant's: the reflections' cube (`srcore.cube_faces`), what a material's pixels
    /// reflect: the surroundings as the scene draws them, in its format. Made as it is first drawn.
    reflections: ?*c.SDL_GPUTexture = null,
    /// A cube bound in place of the reflections where there are none, which the shader never reads.
    no_reflections: *c.SDL_GPUTexture = undefined,
    /// The reflections' sampler: trilinear, the faces' edges held.
    reflection_sampler: *c.SDL_GPUSampler = undefined,
    /// What lies behind the draws that add their light linearly, while the frame's scene is drawn,
    /// where it has any (`drawBehind`).
    behind: ?*c.SDL_GPUTexture = null,
    /// A texture bound in place of what lies behind where nothing is, which the shader never reads.
    no_behind: *c.SDL_GPUTexture = undefined,
    /// OpenReliant's: the panels the flight display's instruments are drawn into, a layer each,
    /// in the finished frame's format (`drawPanels`). Made the first time a frame draws into one.
    panels: ?*c.SDL_GPUTexture = null,
    /// The panels that hold something, which are cleared once nothing draws into them.
    panels_held: std.StaticBitSet(device.panel_count) = .empty,
    /// The face of the reflections the draws go to, while they are drawn.
    face: ?u3 = null,
    /// Whether the reflections were drawn this frame.
    reflected: bool = false,
    /// Whether a texture with a material map has gone up: the reflections are drawn only then.
    has_materials: bool = false,
    /// Set where the reflections' cube can't be made, which leaves them out.
    reflections_failed: bool = false,
    vertices: std.ArrayList(Vertex) = .empty,
    indices: std.ArrayList(u32) = .empty,
    runs: std.ArrayList(Run) = .empty,
    /// Where the runs drawn over the finished frame begin; null while the frame holds none.
    overlay_from: ?u32 = null,
    geometry: ?Geometry = null,
    targets: ?Targets = null,
    /// Set when a draw was lost for want of memory: the frame is not shown.
    failed: bool = false,
    /// The frame's lights, for lighting each pixel.
    lighting: Lighting = .{},
    shadows: shadow.Shadows,
    /// The compressed formats the GPU takes for textures (`takes`).
    compressed: std.EnumSet(srtexture.Level.Format),
    /// The mods' post effects (`gpu/effects.zig`), and the texture the last frame showed after
    /// them, which a screenshot copies.
    post: effects.Effects,
    shown: ?*c.SDL_GPUTexture = null,
    /// Where each frame's post effects come from, if anywhere.
    effect_source: ?EffectSource = null,
    /// The variants of the fragment shader with mods' functions in them.
    mod_shaders: variants.Variants = .{},
    /// Whether the mods' shaders draw (MOD EFFECTS): their post effects, and the variants with their
    /// functions in them. Off, every draw takes variant 0, the device shader the GPU started with.
    mod_effects: bool = true,
    /// The code it draws each of OpenReliant's shaders with: a mod's replacement, or its own.
    code: std.EnumArray(programs.Name, programs.Stages),

    /// Gives the passes of the mods' post effects for a frame, in order, in `buffer`.
    pub const EffectSource = struct {
        context: *anyopaque,
        passes: *const fn (context: *anyopaque, buffer: *[effects.max_passes]effects.Pass) []const effects.Pass,
    };

    const Targets = struct {
        width: u32,
        height: u32,
        /// Drawn into, with several samples a pixel when anti-aliasing.
        colour: *c.SDL_GPUTexture,
        /// What the samples resolve to, when there are several.
        resolved: ?*c.SDL_GPUTexture,
        depth: *c.SDL_GPUTexture,
        /// Half the frame across and down, which the bloom is worked out in: two, to blur along
        /// one axis into the other and back.
        bloom: ?[2]*c.SDL_GPUTexture,
        bloom_width: u32 = 0,
        bloom_height: u32 = 0,
        /// The frame with its bloom added back, which is what goes to the screen and to a
        /// screenshot; null where nothing blooms and the frame itself is what is shown.
        composed: ?*c.SDL_GPUTexture,
        /// What lies behind the draws that add their light linearly (`Gpu.drawBehind`), in the
        /// scene's format, of one sample; made the first time a frame has such a draw.
        behind: ?*c.SDL_GPUTexture = null,
        /// The scene's depth as it is read back (`Gpu.drawDepth`), of one sample; made the first
        /// time a frame reads it.
        read_depth: ?*c.SDL_GPUTexture = null,

        /// What the frame was drawn into.
        fn frame(targets: Targets) *c.SDL_GPUTexture {
            return targets.resolved orelse targets.colour;
        }

        /// What is shown: the frame, or the frame with its bloom.
        fn finished(targets: Targets) *c.SDL_GPUTexture {
            return targets.composed orelse targets.frame();
        }
    };

    /// How bright a colour must be before it blooms, and how much of the bloom is added back.
    const bloom_threshold: f32 = 0.35;
    /// The sun's light (`sunDrawn`): how much of the sky's light a shaft takes away at most, and
    /// how much of the sun's glare is added.
    const shaft_strength: f32 = 0.18;
    const glare_strength: f32 = 0.8;

    /// Whether this frame draws the sun's light: its shafts and glare where the sun stands ahead,
    /// and the dust's glow where the scene has dust. It is part of the bloom's passes, so it needs
    /// the bloom, and OpenReliant's own shader for them (`own_screen_passes`).
    fn sunDrawn(gpu: *const Gpu) bool {
        if (!gpu.settings.volumetric_light or !gpu.settings.bloom or gpu.bloom_pipeline == null or !gpu.own_screen_passes) return false;
        return gpu.sunShare() > 0 or gpu.sun.dust > 0;
    }

    /// How much of the sun's light shows on this frame (`device.Sun.shareAt`).
    fn sunShare(gpu: *const Gpu) f32 {
        const size = gpu.frameSize();
        return gpu.sun.shareAt(@as(f32, @floatFromInt(size[0])) / @as(f32, @floatFromInt(size[1])));
    }
    const bloom_strength: f32 = 0.9;

    /// One GPU device a run: the textures' slots it keeps in their images are its own. It draws
    /// with the mods' replacements for OpenReliant's shaders, `replaced`, whose code must outlast
    /// it.
    pub fn init(gpa: Allocator, window: *const Window, settings: Settings, replaced: *const programs.Replacements) Error!Gpu {
        const handle = window.gpu;
        const capture_only = window.mode == .capture;
        const formats = c.SDL_GetGPUShaderFormats(handle);
        const spirv = formats & c.SDL_GPU_SHADERFORMAT_SPIRV != 0;
        if (!spirv and formats & c.SDL_GPU_SHADERFORMAT_MSL == 0) {
            log.err("the GPU takes neither SPIR-V nor Metal's shaders", .{});
            return error.Sdl;
        }
        const code = programs.chosen(replaced, spirv);
        const device_code = code.get(.device);
        const vertex_shader = try shader(handle, spirv, c.SDL_GPU_SHADERSTAGE_VERTEX, device_code.vertex, 0, 1);
        errdefer c.SDL_ReleaseGPUShader(handle, vertex_shader);
        const fragment_shader = try shader(handle, spirv, c.SDL_GPU_SHADERSTAGE_FRAGMENT, device_code.fragment, fragment_samplers, fragment_uniforms);
        errdefer c.SDL_ReleaseGPUShader(handle, fragment_shader);
        const depth_code = code.get(.depth);
        const depth_vertex_shader = try shader(handle, spirv, c.SDL_GPU_SHADERSTAGE_VERTEX, depth_code.vertex, 0, 1);
        errdefer c.SDL_ReleaseGPUShader(handle, depth_vertex_shader);
        const depth_fragment_shader = try shader(handle, spirv, c.SDL_GPU_SHADERSTAGE_FRAGMENT, depth_code.fragment, 0, 0);
        errdefer c.SDL_ReleaseGPUShader(handle, depth_fragment_shader);
        // Shadows darken what each pixel is lit by, so they need each pixel lit.
        var shadows: shadow.Shadows = try .init(handle, spirv, if (settings.pixel_lighting) settings.shadows else .off, code.get(.shadow));
        errdefer shadows.deinit(handle);

        const sampler = try textureSampler(handle, settings.filter, c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT);
        errdefer c.SDL_ReleaseGPUSampler(handle, sampler);
        const edge_sampler = try textureSampler(handle, settings.filter, c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE);
        errdefer c.SDL_ReleaseGPUSampler(handle, edge_sampler);

        // 16-bit colour where the GPU draws into it; elsewhere the shader's dither alone.
        const sixteen = settings.sixteen_bit and c.SDL_GPUTextureSupportsFormat(
            handle,
            c.SDL_GPU_TEXTUREFORMAT_B5G6R5_UNORM,
            c.SDL_GPU_TEXTURETYPE_2D,
            c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER,
        );
        const linear = settings.linear_light and !settings.sixteen_bit;
        // The mods' own shader for the screen's passes doesn't know the window's HDR encodings.
        const hdr = settings.hdr and linear and !capture_only and replaced.get(.bloom) == null;
        const finish_format: c.SDL_GPUTextureFormat = if (sixteen)
            c.SDL_GPU_TEXTUREFORMAT_B5G6R5_UNORM
        else if (hdr)
            c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT
        else
            c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
        const colour_format = if (linear) floatFormat(handle, settings.bloom) else finish_format;
        const depth_format: c.SDL_GPUTextureFormat = if (settings.sixteen_bit)
            c.SDL_GPU_TEXTUREFORMAT_D16_UNORM
        else if (c.SDL_GPUTextureSupportsFormat(handle, c.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, c.SDL_GPU_TEXTURETYPE_2D, c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET))
            c.SDL_GPU_TEXTUREFORMAT_D32_FLOAT
        else
            c.SDL_GPU_TEXTUREFORMAT_D24_UNORM;
        const samples = sampleCount(handle, colour_format, depth_format, settings.samples);
        if (!capture_only and !c.SDL_SetGPUSwapchainParameters(handle, window.handle, c.SDL_GPU_SWAPCHAINCOMPOSITION_SDR, presentMode(handle, window.handle, settings.vsync))) return fail("SDL_SetGPUSwapchainParameters");

        var screen_info = std.mem.zeroes(c.SDL_GPUSamplerCreateInfo);
        screen_info.min_filter = c.SDL_GPU_FILTER_LINEAR;
        screen_info.mag_filter = c.SDL_GPU_FILTER_LINEAR;
        screen_info.mipmap_mode = c.SDL_GPU_SAMPLERMIPMAPMODE_NEAREST;
        screen_info.address_mode_u = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        screen_info.address_mode_v = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        screen_info.address_mode_w = c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE;
        const screen_sampler = c.SDL_CreateGPUSampler(handle, &screen_info) orelse return fail("SDL_CreateGPUSampler");
        errdefer c.SDL_ReleaseGPUSampler(handle, screen_sampler);

        var gpu: Gpu = .{
            .gpa = gpa,
            .screen_sampler = screen_sampler,
            .handle = handle,
            .window = window.handle,
            .capture_only = capture_only,
            .spirv = spirv,
            .settings = settings,
            .samples = samples,
            .linear = linear,
            .colour_format = colour_format,
            .holds_bloom = settings.bloom and hasAlpha(colour_format),
            .finish_format = finish_format,
            .hdr = hdr,
            .opened_on = if (hdr) c.SDL_GetDisplayForWindow(window.handle) else 0,
            .depth_format = depth_format,
            .vertex_shader = vertex_shader,
            .fragment_shader = fragment_shader,
            .depth_vertex_shader = depth_vertex_shader,
            .depth_fragment_shader = depth_fragment_shader,
            .own_screen_passes = replaced.get(.bloom) == null,
            .sampler = sampler,
            .edge_sampler = edge_sampler,
            .shadows = shadows,
            .post = .{ .gpa = gpa },
            .compressed = compressedFormats(handle),
            .code = code,
        };
        gpu.blank = try gpu.place(&blank_levels, .{}, null);
        gpu.no_maps = try gpu.arrayTexture(.{ .width = 1, .height = 1, .levels = 1 }, 1, map_format);
        gpu.no_reflections = try gpu.cubeTexture(1, 1, c.SDL_GPU_TEXTUREUSAGE_SAMPLER);
        gpu.no_behind = try gpu.target(.{ 1, 1 }, map_format, c.SDL_GPU_TEXTUREUSAGE_SAMPLER, c.SDL_GPU_SAMPLECOUNT_1);
        gpu.reflection_sampler = try reflectionSampler(handle);
        if (settings.bloom or linear) try gpu.startScreen();
        gpu.prepare();
        return gpu;
    }

    /// The sample counts the frame can take, and how many samples a pixel each is.
    const sample_counts = [_]struct { u8, c.SDL_GPUSampleCount }{
        .{ 1, c.SDL_GPU_SAMPLECOUNT_1 },
        .{ 2, c.SDL_GPU_SAMPLECOUNT_2 },
        .{ 4, c.SDL_GPU_SAMPLECOUNT_4 },
        .{ 8, c.SDL_GPU_SAMPLECOUNT_8 },
    };

    /// The most samples a pixel up to `wanted` that the GPU draws into frames of `colour` and
    /// `depth` with.
    fn sampleCount(handle: *c.SDL_GPUDevice, colour: c.SDL_GPUTextureFormat, depth: c.SDL_GPUTextureFormat, wanted: u8) c.SDL_GPUSampleCount {
        var samples: c.SDL_GPUSampleCount = c.SDL_GPU_SAMPLECOUNT_1;
        for (sample_counts[1..]) |option| {
            if (option[0] <= wanted and
                c.SDL_GPUTextureSupportsSampleCount(handle, colour, option[1]) and
                c.SDL_GPUTextureSupportsSampleCount(handle, depth, option[1])) samples = option[1];
        }
        return samples;
    }

    /// The most samples a pixel the GPU draws the frame with.
    pub fn mostSamples(gpu: Gpu) u8 {
        const most = sampleCount(gpu.handle, gpu.colour_format, gpu.depth_format, std.math.maxInt(u8));
        for (sample_counts) |option| if (option[1] == most) return option[0];
        return 1;
    }

    /// What the window holds, from what SDL says of its display.
    ///
    /// **Improvement:** the original's screen went no further than white.
    ///
    /// On Windows only the display the window opened on shows HDR
    /// ([#1660](https://github.com/OpenReliant/openreliant/issues/1660)).
    const Output = struct {
        composition: Composition = .sdr,
        /// The system's white in scRGB's units of 80 nits, as SDL gives it.
        white: f32 = 1,
        /// How many times as bright as the system's white the display goes.
        headroom: f32 = 1,
        /// Whether SDL's levels stand for nits. Apple's systems count from white, whatever its
        /// brightness.
        absolute: bool = builtin.target.os.tag != .macos,
        /// The white and the peak the player has chosen, in nits, where `absolute`.
        levels: Settings.HdrLevels = .{},

        const Composition = enum(u2) { sdr, extended_linear, hdr10 };

        /// scRGB's unit (IEC 61966-2-2).
        const scrgb_nits: f32 = 80;
        /// HDR's reference white (ITU-R BT.2408), for a display that says nothing of its own.
        const reference_nits: f32 = 203;
        /// The brightest a highlight goes unless the player chooses a peak, so that a sun doesn't
        /// dazzle on a display that goes further.
        const most_nits: f32 = 1000;
        /// Below this, a display shows no more than SDR does.
        const least_headroom: f32 = 1.05;

        fn sdlComposition(composition: Composition) c.SDL_GPUSwapchainComposition {
            return switch (composition) {
                .sdr => c.SDL_GPU_SWAPCHAINCOMPOSITION_SDR,
                .extended_linear => c.SDL_GPU_SWAPCHAINCOMPOSITION_HDR_EXTENDED_LINEAR,
                .hdr10 => c.SDL_GPU_SWAPCHAINCOMPOSITION_HDR10_ST2084,
            };
        }

        /// White in nits, where `absolute`: the player's choice or the system's, or BT.2408's for an
        /// HDR10 window where SDL gives no white.
        fn whiteNits(output: Output) f32 {
            if (output.levels.white.nits()) |chosen| return chosen;
            if (output.composition == .hdr10 and output.white <= 1) return reference_nits;
            return output.white * scrgb_nits;
        }

        /// The brightest a highlight goes, in nits, where `absolute`: the player's choice, or what the
        /// display shows up to `most_nits`.
        fn peakNits(output: Output) f32 {
            if (output.levels.peak.nits()) |chosen| return chosen;
            return @min(output.headroom * output.white * scrgb_nits, most_nits);
        }

        /// White in the units the composition holds.
        fn whiteLevel(output: Output) f32 {
            return switch (output.composition) {
                .sdr => 1,
                .extended_linear => if (output.absolute) output.whiteNits() / scrgb_nits else output.white,
                .hdr10 => output.whiteNits(),
            };
        }

        /// The brightest a highlight goes, in times white. A system that counts from white gives no
        /// nits, so there highlights go as far as its headroom.
        fn peakOverWhite(output: Output) f32 {
            return if (output.absolute) output.peakNits() / output.whiteNits() else output.headroom;
        }

        /// The level highlights are eased toward, encoded in sRGB: 1 in SDR.
        fn peak(output: Output) f32 {
            const over = output.peakOverWhite();
            if (output.composition == .sdr or over <= 1) return 1;
            return 1.055 * std.math.pow(f32, over, 1.0 / 2.4) - 0.055;
        }
    };

    test Output {
        // Without headroom, highlights are eased to white, as in SDR.
        try std.testing.expectEqual(1, (Output{}).peak());
        try std.testing.expectEqual(1, (Output{ .composition = .extended_linear, .absolute = true }).peak());
        // The peak is the display's in nits, whatever its white, and 1000 at most.
        const dim: Output = .{ .composition = .extended_linear, .white = 1, .headroom = 13.25, .absolute = true };
        try std.testing.expectEqual(80, dim.whiteNits());
        try std.testing.expectEqual(1000, dim.peakNits());
        const small: Output = .{ .composition = .extended_linear, .white = 2.5, .headroom = 3, .absolute = true };
        try std.testing.expectEqual(600, small.peakNits());
        try std.testing.expectEqual(2.5, small.whiteLevel());
        // The player's levels stand in place of the system's, and leave the display's peak as it is.
        var chosen = dim;
        chosen.levels = .{ .white = .of(200) };
        try std.testing.expectEqual(2.5, chosen.whiteLevel());
        try std.testing.expectEqual(1000, chosen.peakNits());
        chosen.levels.peak = .of(1500);
        try std.testing.expectEqual(1500, chosen.peakNits());
        // HDR10 counts in nits, and an unknown white doesn't raise the display's peak.
        const hdr10: Output = .{ .composition = .hdr10, .white = 1, .headroom = 7.5, .absolute = true };
        try std.testing.expectEqual(203, hdr10.whiteLevel());
        try std.testing.expectEqual(600, hdr10.peakNits());
        // Where the system counts from white, only the headroom counts, and all of it.
        const relative: Output = .{ .composition = .extended_linear, .headroom = 16, .absolute = false, .levels = .{ .white = .of(300) } };
        try std.testing.expectEqual(1, relative.whiteLevel());
        try std.testing.expectEqual(16, relative.peakOverWhite());
    }

    /// Follows the window's display: HDR while the display has headroom, SDR otherwise. The headroom
    /// changes as the window moves between displays, and on a Mac with the display's brightness.
    fn updateOutput(gpu: *Gpu) void {
        if (!gpu.hdr) return;
        const properties = c.SDL_GetWindowProperties(gpu.window);
        var headroom = c.SDL_GetFloatProperty(properties, c.SDL_PROP_WINDOW_HDR_HEADROOM_FLOAT, 1);
        var most = headroom;
        // SDL gives a window the headroom of the display it opened on, and leaves it as the window
        // moves to another: macOS is asked for its own, and on Windows another display shows SDR.
        switch (builtin.target.os.tag) {
            .macos => if (macos.headroom(c.SDL_GetPointerProperty(properties, c.SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, null))) |screen| {
                headroom = screen.now;
                most = screen.most;
            },
            .windows => if (c.SDL_GetDisplayForWindow(gpu.window) != gpu.opened_on) {
                headroom = 1;
                most = 1;
            },
            else => {},
        }
        const white = c.SDL_GetFloatProperty(properties, c.SDL_PROP_WINDOW_SDR_WHITE_LEVEL_FLOAT, 1);
        const before = gpu.output;
        gpu.output.headroom = headroom;
        gpu.output.white = white;
        gpu.output.levels = gpu.settings.hdr_levels;
        const wanted: Output.Composition = if (most < Output.least_headroom) .sdr else for ([_]Output.Composition{ .extended_linear, .hdr10 }) |each| {
            if (!gpu.refused.contains(each) and c.SDL_WindowSupportsGPUSwapchainComposition(gpu.handle, gpu.window, Output.sdlComposition(each))) break each;
        } else .sdr;
        if (wanted != gpu.output.composition) {
            if (c.SDL_SetGPUSwapchainParameters(gpu.handle, gpu.window, Output.sdlComposition(wanted), presentMode(gpu.handle, gpu.window, gpu.settings.vsync))) {
                gpu.output.composition = wanted;
            } else {
                log.warn("the window can't show {t}: {s}", .{ wanted, c.SDL_GetError() });
                gpu.refused.insert(wanted);
            }
        }
        if (gpu.output.composition != before.composition or @abs(headroom - before.headroom) > 0.1 or white != before.white or !std.meta.eql(gpu.output.levels, before.levels)) {
            if (gpu.output.absolute)
                log.info("the window shows {t}, with headroom {d:.2} and white {d:.2}: white at {d:.0} nits, highlights up to {d:.0}", .{ gpu.output.composition, headroom, white, gpu.output.whiteNits(), gpu.output.peakNits() })
            else
                log.info("the window shows {t}, with headroom {d:.2}", .{ gpu.output.composition, headroom });
        }
    }

    /// How the frames go to the window: as the display shows each, with vsync; otherwise at once,
    /// or each replacing the last waiting, where the window offers either.
    fn presentMode(handle: *c.SDL_GPUDevice, window: *c.SDL_Window, vsync: bool) c.SDL_GPUPresentMode {
        if (vsync) return c.SDL_GPU_PRESENTMODE_VSYNC;
        if (c.SDL_WindowSupportsGPUPresentMode(handle, window, c.SDL_GPU_PRESENTMODE_IMMEDIATE)) return c.SDL_GPU_PRESENTMODE_IMMEDIATE;
        if (c.SDL_WindowSupportsGPUPresentMode(handle, window, c.SDL_GPU_PRESENTMODE_MAILBOX)) return c.SDL_GPU_PRESENTMODE_MAILBOX;
        return c.SDL_GPU_PRESENTMODE_VSYNC;
    }

    /// Waits for the display to show each frame, or not, from the next frame on.
    fn setVsync(gpu: *Gpu, vsync: bool) void {
        if (gpu.settings.vsync == vsync) return;
        gpu.settings.vsync = vsync;
        gpu.vsync_changed = true;
    }

    /// Gives the window the vsync of the settings (`setVsync`).
    fn updateVsync(gpu: *Gpu) void {
        if (!gpu.vsync_changed) return;
        gpu.vsync_changed = false;
        if (!c.SDL_SetGPUSwapchainParameters(gpu.handle, gpu.window, Output.sdlComposition(gpu.output.composition), presentMode(gpu.handle, gpu.window, gpu.settings.vsync)))
            log.warn("vsync is left as it was: {s}", .{c.SDL_GetError()});
    }

    /// Draws the frame with `samples` a pixel from the next frame on, as many as the GPU offers up
    /// to it: the frame's targets are made again, and the pipelines, which the GPU compiles as the
    /// device starts (`prepare`).
    fn setSamples(gpu: *Gpu, samples: u8) void {
        gpu.settings.samples = samples;
        const count = sampleCount(gpu.handle, gpu.colour_format, gpu.depth_format, samples);
        if (count == gpu.samples) return;
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
        gpu.releaseTargets();
        gpu.releasePipelines();
        gpu.samples = count;
        gpu.prepare();
    }

    /// What reads the textures, filtered as `filter` has them, `address` at their edges.
    fn textureSampler(handle: *c.SDL_GPUDevice, filter: Settings.Filter, address: c.SDL_GPUSamplerAddressMode) sdl.Error!*c.SDL_GPUSampler {
        const modern = filter != .original;
        var info = std.mem.zeroes(c.SDL_GPUSamplerCreateInfo);
        info.min_filter = c.SDL_GPU_FILTER_LINEAR;
        info.mag_filter = c.SDL_GPU_FILTER_LINEAR;
        info.mipmap_mode = if (modern) c.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR else c.SDL_GPU_SAMPLERMIPMAPMODE_NEAREST;
        info.address_mode_u = address;
        info.address_mode_v = address;
        info.address_mode_w = address;
        info.max_lod = 1000;
        info.enable_anisotropy = modern;
        info.max_anisotropy = if (modern) 16 else 1;
        return c.SDL_CreateGPUSampler(handle, &info) orelse fail("SDL_CreateGPUSampler");
    }

    /// Draws with `wanted` from the next frame on, as far as it can while it runs: but for 16-bit
    /// colour and linear light, which change the formats the device made as it started, and the
    /// frames' size, which the driver keeps. What it can't make is logged, and left as it was.
    pub fn apply(gpu: *Gpu, wanted: Settings) void {
        gpu.setVsync(wanted.vsync);
        gpu.setSamples(wanted.samples);
        gpu.settings.dither = wanted.dither;
        gpu.settings.cockpit_shadows = wanted.cockpit_shadows;
        gpu.settings.materials = wanted.materials;
        gpu.settings.volumetric_light = wanted.volumetric_light;
        gpu.settings.hdr_levels = wanted.hdr_levels;
        if (wanted.filter != gpu.settings.filter) gpu.setFilter(wanted.filter) catch |err| log.err("the texture filter is left as it was: {s}", .{@errorName(err)});
        if (wanted.bloom != gpu.settings.bloom) gpu.setBloom(wanted.bloom) catch |err| log.err("the bloom is left as it was: {s}", .{@errorName(err)});
        if (wanted.pixel_lighting != gpu.settings.pixel_lighting or wanted.shadows != gpu.settings.shadows) {
            gpu.setLighting(wanted.pixel_lighting, wanted.shadows) catch |err| log.err("the shadows are left out: {s}", .{@errorName(err)});
        }
    }

    fn setFilter(gpu: *Gpu, filter: Settings.Filter) sdl.Error!void {
        const sampler = try textureSampler(gpu.handle, filter, c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT);
        errdefer c.SDL_ReleaseGPUSampler(gpu.handle, sampler);
        const edge_sampler = try textureSampler(gpu.handle, filter, c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE);
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.sampler);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.edge_sampler);
        gpu.sampler = sampler;
        gpu.edge_sampler = edge_sampler;
        gpu.settings.filter = filter;
    }

    /// The bloom on or off: its pipeline made or let go, and the frame's targets made again, with
    /// the bloom's or without.
    fn setBloom(gpu: *Gpu, on: bool) Error!void {
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
        gpu.releaseTargets();
        gpu.settings.bloom = on;
        if (gpu.bloom_pipeline) |made| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, made);
        gpu.bloom_pipeline = null;
        // A frame of floats keeps an alpha while it blooms (`floatFormat`), and the pipelines go
        // with its format.
        const format = if (gpu.linear) floatFormat(gpu.handle, on) else gpu.colour_format;
        if (format != gpu.colour_format) {
            gpu.releasePipelines();
            gpu.colour_format = format;
            gpu.samples = sampleCount(gpu.handle, format, gpu.depth_format, gpu.settings.samples);
        }
        gpu.holds_bloom = on and hasAlpha(gpu.colour_format);
        if (on) try gpu.startScreen();
        gpu.prepare();
    }

    /// Lets go of every pipeline the device made for its passes.
    fn releasePipelines(gpu: *Gpu) void {
        var made = gpu.pipelines.valueIterator();
        while (made.next()) |pipeline_| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, pipeline_.*);
        gpu.pipelines.clearRetainingCapacity();
    }

    /// Each pixel lit, or each vertex, and the shadows of `quality`, which take each pixel lit: their
    /// maps made again, the ones before let go first. Where the new can't be made, there are none.
    fn setLighting(gpu: *Gpu, pixel_lighting: bool, quality: Settings.Shadows) Error!void {
        gpu.settings.pixel_lighting = pixel_lighting;
        gpu.settings.shadows = quality;
        const drawn: Settings.Shadows = if (pixel_lighting) quality else .off;
        if (drawn == gpu.shadows.quality) return;
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
        const none: shadow.Shadows = try .init(gpu.handle, gpu.spirv, .off, gpu.code.get(.shadow));
        gpu.shadows.deinit(gpu.handle);
        gpu.shadows = none;
        if (drawn == .off) return;
        const made: shadow.Shadows = try .init(gpu.handle, gpu.spirv, drawn, gpu.code.get(.shadow));
        gpu.shadows.deinit(gpu.handle);
        gpu.shadows = made;
    }

    /// Makes every pipeline the frame can draw with (`prepared`), rather than each the first time
    /// it is drawn: the system compiles a pipeline's shaders for its states, which can take a
    /// quarter of a second the first time, and would hold up the frame in which an effect first
    /// shows. One the system refuses is tried again, and the failure logged, as it is drawn.
    fn prepare(gpu: *Gpu) void {
        for (prepared) |key| _ = gpu.pipeline(gpu.withHeldBloom(key)) catch continue;
    }

    /// `key` with how its draws keep the light that mustn't bloom: as `HeldBloom.of` says while
    /// the scene's alpha keeps it (`holds_bloom`), else `.left`.
    fn withHeldBloom(gpu: *const Gpu, key: PipelineKey) PipelineKey {
        var drawn = key;
        drawn.held_bloom = if (gpu.holds_bloom) .of(key.into, key.blend, key.variant) else .left;
        return drawn;
    }

    /// Floats for a frame that keeps what is stacked past white: 32 bits a pixel where the GPU
    /// draws into them and nothing blooms, 64 otherwise, whose alpha keeps the light that mustn't
    /// bloom (`HeldBloom`).
    fn floatFormat(handle: *c.SDL_GPUDevice, bloom: bool) c.SDL_GPUTextureFormat {
        const usage = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
        const packed_floats = !bloom and c.SDL_GPUTextureSupportsFormat(handle, c.SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT, c.SDL_GPU_TEXTURETYPE_2D, usage);
        return if (packed_floats) c.SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT else c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT;
    }

    pub fn deinit(gpu: *Gpu) void {
        // SDL wants a frame sent once it holds the window's texture.
        if (gpu.opened) |opened| {
            opened.clear();
            _ = c.SDL_SubmitGPUCommandBuffer(opened.commands);
        }
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
        gpu.releasePipelines();
        gpu.pipelines.deinit(gpu.gpa);
        for (gpu.arrays.items) |*array| {
            c.SDL_ReleaseGPUTexture(gpu.handle, array.texture);
            for (array.maps.values) |texture| if (texture) |made| c.SDL_ReleaseGPUTexture(gpu.handle, made);
            array.free.deinit(gpu.gpa);
        }
        c.SDL_ReleaseGPUTexture(gpu.handle, gpu.no_maps);
        if (gpu.reflections) |cube| c.SDL_ReleaseGPUTexture(gpu.handle, cube);
        c.SDL_ReleaseGPUTexture(gpu.handle, gpu.no_reflections);
        c.SDL_ReleaseGPUTexture(gpu.handle, gpu.no_behind);
        if (gpu.panels) |panels| c.SDL_ReleaseGPUTexture(gpu.handle, panels);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.reflection_sampler);
        gpu.arrays.deinit(gpu.gpa);
        gpu.uploads.deinit(gpu.gpa);
        gpu.made.deinit(gpu.gpa);
        gpu.released.deinit(gpu.gpa);
        gpu.vertices.deinit(gpu.gpa);
        gpu.indices.deinit(gpu.gpa);
        gpu.runs.deinit(gpu.gpa);
        Geometry.release(&gpu.geometry, gpu.handle);
        gpu.shadows.deinit(gpu.handle);
        gpu.post.deinit(gpu.handle);
        gpu.mod_shaders.deinit(gpu.gpa, gpu.handle);
        gpu.releaseTargets();
        if (gpu.bloom_pipeline) |p| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, p);
        if (gpu.finish_pipeline) |p| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, p);
        if (gpu.gamma_pipeline) |p| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, p);
        if (gpu.screenshot_pipeline) |p| c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, p);
        if (gpu.screen_vertex_shader) |shader_| c.SDL_ReleaseGPUShader(gpu.handle, shader_);
        if (gpu.screen_fragment_shader) |shader_| c.SDL_ReleaseGPUShader(gpu.handle, shader_);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.screen_sampler);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.sampler);
        c.SDL_ReleaseGPUSampler(gpu.handle, gpu.edge_sampler);
        c.SDL_ReleaseGPUShader(gpu.handle, gpu.vertex_shader);
        c.SDL_ReleaseGPUShader(gpu.handle, gpu.fragment_shader);
        c.SDL_ReleaseGPUShader(gpu.handle, gpu.depth_vertex_shader);
        c.SDL_ReleaseGPUShader(gpu.handle, gpu.depth_fragment_shader);
        gpu.closed = true;
    }

    /// The shaders and pipelines the screen's passes draw with: a triangle over the whole screen,
    /// so there is nothing to bind but what it reads.
    fn startScreen(gpu: *Gpu) Error!void {
        try gpu.screenShaders();
        if (gpu.settings.bloom and gpu.bloom_pipeline == null) gpu.bloom_pipeline = try gpu.screenPipeline(gpu.colour_format);
        if (gpu.finish_pipeline == null) gpu.finish_pipeline = try gpu.screenPipeline(gpu.finish_format);
    }

    /// The screen's passes' shaders, made the first time they are needed.
    fn screenShaders(gpu: *Gpu) sdl.Error!void {
        const spirv = gpu.spirv;
        const bloom = gpu.code.get(.bloom);
        if (gpu.screen_vertex_shader == null) gpu.screen_vertex_shader = try shader(gpu.handle, spirv, c.SDL_GPU_SHADERSTAGE_VERTEX, bloom.vertex, 0, 1);
        if (gpu.screen_fragment_shader == null) gpu.screen_fragment_shader = try shader(gpu.handle, spirv, c.SDL_GPU_SHADERSTAGE_FRAGMENT, bloom.fragment, 2, 1);
    }

    /// The gamma ramp's pass into the swapchain, whose format is `format`: made the first time it
    /// is needed, and again where the format has changed.
    fn gammaPipeline(gpu: *Gpu, format: c.SDL_GPUTextureFormat) sdl.Error!*c.SDL_GPUGraphicsPipeline {
        if (gpu.gamma_pipeline) |made| {
            if (gpu.gamma_format == format) return made;
            c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, made);
            gpu.gamma_pipeline = null;
        }
        try gpu.screenShaders();
        const made = try gpu.screenPipeline(format);
        gpu.gamma_pipeline = made;
        gpu.gamma_format = format;
        return made;
    }

    /// The screenshot's pass from an HDR frame into 8 bits per channel, made the first time
    /// it is needed.
    fn screenshotPipeline(gpu: *Gpu) sdl.Error!*c.SDL_GPUGraphicsPipeline {
        if (gpu.screenshot_pipeline) |made| return made;
        try gpu.screenShaders();
        const made = try gpu.screenPipeline(c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM);
        gpu.screenshot_pipeline = made;
        return made;
    }

    fn screenPipeline(gpu: *Gpu, format: c.SDL_GPUTextureFormat) sdl.Error!*c.SDL_GPUGraphicsPipeline {
        return screenPassPipeline(gpu.handle, gpu.screen_vertex_shader.?, gpu.screen_fragment_shader.?, format);
    }

    /// Which of the screen's passes the shader runs, as `frame.settings.x` picks it
    /// (`shaders/bloom.glsl`).
    const ScreenPass = enum(u3) {
        /// Takes the frame's bright parts, past a threshold.
        bright,
        /// Blurs along one axis.
        blur,
        /// Adds the bloom back and finishes the frame.
        finish,
        /// Puts the finished frame on the screen through the gamma ramp.
        gamma,
        /// Works the sun's light out from the scene's depth, before the bright parts are blurred:
        /// its shafts, its glare and the dust's glow.
        sun,
        /// Writes an HDR frame into a screenshot, its highlights eased toward white (`capture`).
        screenshot,
    };

    /// What the screen's passes read, in std140's layout (`shaders/bloom.glsl`).
    const ScreenUniforms = extern struct {
        /// Which pass, a texel along a blur's axis, and the threshold or the bloom's strength.
        settings: [4]f32,
        /// 1 for a frame of floats, whose highlights are eased before they bloom and as the last
        /// pass finishes it; 1 for the last pass, or a screenshot of an HDR frame, to dither; and
        /// 1 where the frame's alpha keeps the light that mustn't bloom (`HeldBloom`).
        finish: [4]f32 = @splat(0),
        /// For the sun's pass, the part of the frame the scene is drawn in, from 0 to 1: its left,
        /// top, right and bottom. The rest, such as a cutscene's bars, is left as it is. For the
        /// last pass, the first is the level highlights are eased toward, and the next two, past
        /// white, how far the sun's disc reaches in frame heights and the frame's width over its
        /// height. `settings` holds the sun's place on the frame for it, rather than a texel.
        area: [4]f32 = .{ 0, 0, 1, 1 },

        /// The uniforms of `pass`, stepping `texel` along a blur's axis, with the threshold or the
        /// bloom's strength `level`, and `finishing` as `finish`.
        fn of(pass: ScreenPass, texel: [2]f32, level: f32, finishing: [4]f32) ScreenUniforms {
            return .{ .settings = .{ @floatFromInt(@backingInt(pass)), texel[0], texel[1], level }, .finish = finishing };
        }

        comptime {
            std.debug.assert(@offsetOf(ScreenUniforms, "finish") == 16);
            std.debug.assert(@offsetOf(ScreenUniforms, "area") == 32);
            std.debug.assert(@sizeOf(ScreenUniforms) == 48);
        }
    };

    /// One of the screen's passes: draws the screen-wide triangle into `target`, reading `source`
    /// and, for the last pass, the frame itself.
    fn screenPass(
        gpu: *Gpu,
        commands: *c.SDL_GPUCommandBuffer,
        into: *c.SDL_GPUTexture,
        pipeline_: *c.SDL_GPUGraphicsPipeline,
        source: *c.SDL_GPUTexture,
        frame_image: *c.SDL_GPUTexture,
        uniforms: ScreenUniforms,
    ) sdl.Error!void {
        return drawScreenPass(commands, into, pipeline_, gpu.screen_sampler, &.{ source, frame_image }, std.mem.asBytes(&uniforms));
    }

    pub fn interface(gpu: *Gpu) device.Device {
        return .{ .ptr = gpu, .vtable = &vtable };
    }

    const vtable: device.Device.VTable = .{
        .begin = begin,
        .end = end,
        .draw = draw,
        .overlay = overlay,
        .lights = lights,
        .shadow_settings = shadowSettings,
        .shadows = takeShadows,
        .gamma = setGamma,
        .sun = setSun,
        .materials = materials,
        .reflections = reflectionsFace,
    };

    /// The frame's sun, whose light the frame's finish draws (`finish`).
    fn setSun(ptr: *anyopaque, sun: device.Sun) void {
        from(ptr).sun = sun;
    }

    /// The gamma ramp, which the frame goes to the screen through (`present`).
    fn setGamma(ptr: *anyopaque, brightness: f32) void {
        from(ptr).brightness = brightness;
    }

    fn shadowSettings(ptr: *anyopaque) ?srshadow.Settings {
        const gpu = from(ptr);
        var settings = gpu.shadows.quality.settings() orelse return null;
        settings.cockpit = gpu.settings.cockpit_shadows;
        return settings;
    }

    fn takeShadows(ptr: *anyopaque, frame: *const srshadow.Frame) void {
        from(ptr).shadows.take(frame);
    }

    /// Takes the frame's lights, as many as the shader does, for it to light each pixel with,
    /// unless the settings say otherwise.
    fn lights(ptr: *anyopaque, list: []const device.Light) usize {
        const gpu = from(ptr);
        gpu.lighting.count[0] = 0;
        if (!gpu.settings.pixel_lighting) return 0;
        return gpu.lighting.take(list, gpu.linear);
    }

    /// What follows is drawn over the finished frame rather than into it, so that the bloom, which
    /// the game has none of, does not reach it.
    fn overlay(ptr: *anyopaque) void {
        const gpu = from(ptr);
        gpu.overlay_from = @intCast(gpu.runs.items.len);
    }

    fn from(ptr: *anyopaque) *Gpu {
        return @ptrCast(@alignCast(ptr));
    }

    /// The frame's size in pixels, as the settings have it (`Settings.size`).
    pub fn frameSize(gpu: Gpu) [2]u32 {
        return gpu.settings.size.of(gpu.windowSize());
    }

    /// The window's size in pixels, at the display's own density.
    pub fn windowSize(gpu: Gpu) [2]u32 {
        var width: c_int = 0;
        var height: c_int = 0;
        _ = c.SDL_GetWindowSizeInPixels(gpu.window, &width, &height);
        return .{ @intCast(@max(width, 1)), @intCast(@max(height, 1)) };
    }

    fn begin(ptr: *anyopaque) void {
        const gpu = from(ptr);
        gpu.freeReleased();
        gpu.vertices.clearRetainingCapacity();
        gpu.indices.clearRetainingCapacity();
        gpu.runs.clearRetainingCapacity();
        gpu.overlay_from = null;
        gpu.failed = false;
        gpu.face = null;
        gpu.reflected = false;
        gpu.behind = null;
        gpu.shadows.clear();
    }

    fn draw(ptr: *anyopaque, state: device.State, primitive: device.Primitive, vertices: []const device.Vertex, indices: ?[]const u16) void {
        const gpu = from(ptr);
        gpu.record(state, primitive, vertices, indices) catch |err| {
            if (!gpu.failed) log.err("the frame is not shown: {s}", .{@errorName(err)});
            gpu.failed = true;
        };
    }

    /// Adds a draw to the frame: its vertices, with their texture's layer, and its primitives as a
    /// list, run on from the last draw where the pipeline and the array allow.
    fn record(gpu: *Gpu, state: device.State, primitive: device.Primitive, vertices: []const device.Vertex, indices: ?[]const u16) Error!void {
        const slot: ?Slot = if (state.texture) |image| try gpu.slotOf(image) else null;
        const into: Into = if (gpu.face != null) .reflections else if (gpu.overlay_from == null) .scene else .finished;
        const lit = into != .finished and vertices.len > 0 and vertices[0].light_mask != device.no_lights;
        const picked: variants.Picked = if (gpu.mod_effects) gpu.mod_shaders.pick(state.surface, if (state.texture) |image| image.surface else null, lit) else .{};
        const key = gpu.withHeldBloom(.{
            .topology = topology(primitive),
            .depth = state.depth,
            .blend = state.blend,
            .into = into,
            .variant = picked.variant,
        });
        var shading: Shading = .of(state, gpu.shadesMaterials());
        shading.held_bloom = key.held_bloom;
        shading.premultiplies = key.held_bloom == .added and state.blend.?.source == .source_alpha;
        const adds = if (state.blend) |factors| factors.adds() else false;
        shading.adds_linearly = into == .scene and state.adds_linearly and adds;
        shading.effect = into == .scene and Shading.isEffect(state, primitive, lit);
        const base: u32 = @intCast(gpu.vertices.items.len);
        try gpu.vertices.ensureUnusedCapacity(gpu.gpa, vertices.len);
        for (vertices) |v| gpu.vertices.appendAssumeCapacity(.{
            .position = .{ v.x, v.y, v.z, v.rhw },
            .diffuse = v.diffuse,
            .uv = .{ v.u, v.v },
            .layer = if (slot) |s| s.layer else -1,
            .view = v.view,
            .normal = v.normal,
            .light_mask = v.light_mask,
            .shading = shading,
        });
        const first: u32 = @intCast(gpu.indices.items.len);
        try appendList(gpu.gpa, &gpu.indices, primitive, base, vertices.len, indices);
        const count: u32 = @as(u32, @intCast(gpu.indices.items.len)) - first;
        if (count == 0) return;
        const run: Run = .{
            .key = key,
            .parameters = picked.parameters,
            .bloom = picked.bloom,
            .object = if (picked.surface) state.frame.toObject() else variants.no_object,
            .face = gpu.face,
            .array = if (slot) |s| s.array else null,
            .held = state.filter == .point,
            .adds_linearly = shading.adds_linearly,
            .cockpit = state.receives == .cockpit,
            .panel = if (into == .finished) state.panel else null,
            .first = first,
            .count = count,
        };
        if (gpu.runs.items.len > 0 and join(&gpu.runs.items[gpu.runs.items.len - 1], run)) return;
        try gpu.runs.append(gpu.gpa, run);
    }

    /// Where an image's texture lies, placing it the first time, and sending its pixels up again
    /// into the same layer when they have changed. An image whose pixels were let go of
    /// (`srtexture.Image.releasePixels`) is never sent up again: it keeps the texture it has, or
    /// draws without a texture if it has none (`warnReleased`).
    fn slotOf(gpu: *Gpu, image: *srtexture.Image) Error!?Slot {
        if (image.levels.len == 0) return null;
        if (Slot.of(image.*)) |slot| {
            if (image.changed) {
                if (image.holdsPixels()) {
                    try gpu.queue(.{ .levels = image.levels, .maps = image.maps, .slot = slot, .image = image });
                } else gpu.warnReleased(image);
                image.changed = false;
            }
            return slot;
        }
        if (!image.holdsPixels()) {
            gpu.warnReleased(image);
            return null;
        }
        // An image compressed in a format the GPU doesn't take draws without its texture. The
        // texture table compresses only to formats the GPU takes (`takes`).
        if (!gpu.takes(image.levels[0].format)) return null;
        const slot = try gpu.place(image.levels, image.maps, image);
        image.texture = .{ .handle = slot.asHandle(), .holder = gpu.holder() };
        image.changed = false;
        return slot;
    }

    /// Sends `image`'s texture up with the next frame, as drawing it would (`slotOf`), so that the
    /// frame that first draws it isn't held up by the upload: a large texture with its maps takes
    /// tens of milliseconds. A mission's loading sends up every texture it loaded this way, and the
    /// game's start sends up the sun's redrawn textures.
    pub fn sendAhead(gpu: *Gpu, image: *srtexture.Image) void {
        _ = gpu.slotOf(image) catch |err| log.warn("can't send a {d}x{d} texture up ahead: {t}", .{ image.width(), image.height(), err });
    }

    /// Waits until the GPU has done all it was sent, such as the textures sent up ahead, so that the
    /// next frame doesn't wait for them.
    pub fn finishSending(gpu: *Gpu) void {
        _ = c.SDL_WaitForGPUIdle(gpu.handle);
    }

    /// Says in the log, the first time, that an image whose pixels were let go of is drawn again
    /// (`slotOf`).
    fn warnReleased(gpu: *Gpu, image: *const srtexture.Image) void {
        if (gpu.warned_released) return;
        gpu.warned_released = true;
        log.warn("a {d}x{d} texture is drawn again after its pixels were let go of, so it isn't sent up again", .{ image.width(), image.height() });
    }

    /// Queues `item`, in place of one for the same layer that still waits, which it supersedes:
    /// a texture that changes every frame, such as the power ball, waits once while frames fail to
    /// go to the GPU, as it stands now.
    fn queue(gpu: *Gpu, item: Upload) Allocator.Error!void {
        for (gpu.uploads.items) |*waiting| if (waiting.slot == item.slot) {
            waiting.* = item;
            return;
        };
        try gpu.uploads.append(gpu.gpa, item);
    }

    /// What the images it made textures of hand them back to (`release`).
    fn holder(gpu: *Gpu) srtexture.Holder {
        return .{ .ptr = gpu, .release = release };
    }

    /// Gives a texture a layer to go up to the GPU with the frame with its maps: one handed back in
    /// an array of its shape, or else one in an array of its shape with room, or in a new one.
    fn place(gpu: *Gpu, levels: []const srtexture.Level, maps: srtexture.Image.Maps, image: ?*srtexture.Image) Error!Slot {
        const shape: Shape = .{ .width = levels[0].width, .height = levels[0].height, .levels = @intCast(levels.len), .format = levels[0].format };
        try gpu.uploads.ensureUnusedCapacity(gpu.gpa, 1);
        const slot = gpu.reused(shape) orelse try gpu.newLayer(shape);
        gpu.uploads.appendAssumeCapacity(.{ .levels = levels, .maps = maps, .slot = slot, .image = image });
        if (maps.orm != null) gpu.has_materials = true;
        return slot;
    }

    /// A layer handed back in an array of `shape` (`release`), if there is one.
    fn reused(gpu: *Gpu, shape: Shape) ?Slot {
        for (gpu.arrays.items, 0..) |*array, index| {
            if (!std.meta.eql(array.shape, shape)) continue;
            const layer = array.free.pop() orelse continue;
            return .{ .array = @intCast(index), .layer = layer };
        }
        return null;
    }

    /// The next layer of an array of `shape` with room, or the first of a new one.
    fn newLayer(gpu: *Gpu, shape: Shape) Error!Slot {
        const index = for (gpu.arrays.items, 0..) |array, i| {
            if (std.meta.eql(array.shape, shape) and array.count < mostLayers(shape)) break i;
        } else made: {
            const index = std.math.cast(u16, gpu.arrays.items.len) orelse return error.OutOfMemory;
            try gpu.arrays.ensureUnusedCapacity(gpu.gpa, 1);
            const capacity = firstLayers(shape);
            gpu.arrays.appendAssumeCapacity(.{ .shape = shape, .texture = try gpu.arrayTexture(shape, capacity, sdlFormat(shape.format, gpu.linear)), .capacity = capacity, .count = 0 });
            break :made index;
        };
        const array = &gpu.arrays.items[index];
        const slot: Slot = .{ .array = @intCast(index), .layer = @intCast(array.count) };
        array.count += 1;
        return slot;
    }

    /// Takes back the texture `handle` of an image that is being freed (`srtexture.Holder`), as the
    /// driver's `texture_release` (`srd3d.dll`, `0x10003840`) frees a device texture: its pixels no
    /// longer go up, and its layer goes to the next texture of its shape from the next frame on
    /// (`freeReleased`). Without the memory to note the layer, the layer stays taken.
    fn release(ptr: *anyopaque, handle: usize) void {
        const gpu = from(ptr);
        if (gpu.closed) return;
        const slot: Slot = .ofHandle(handle);
        var index = gpu.uploads.items.len;
        while (index > 0) {
            index -= 1;
            if (gpu.uploads.items[index].slot == slot) _ = gpu.uploads.orderedRemove(index);
        }
        gpu.released.append(gpu.gpa, slot) catch {};
    }

    /// Hands the layers released last frame to the next textures of their shapes, as a frame
    /// begins. Without the memory to note a layer, it stays taken.
    fn freeReleased(gpu: *Gpu) void {
        for (gpu.released.items) |slot| gpu.arrays.items[slot.array].free.append(gpu.gpa, slot.layer) catch {};
        gpu.released.clearRetainingCapacity();
    }

    /// Whether it takes textures of `format`: every compressed one it takes (`compressed`), and 8-bit
    /// RGBA.
    pub fn takes(gpu: *const Gpu, format: srtexture.Level.Format) bool {
        return !format.compressed() or gpu.compressed.contains(format);
    }

    /// Whether it shades material maps: with `Settings.materials`, where each pixel is lit.
    fn shadesMaterials(gpu: *const Gpu) bool {
        return gpu.settings.materials and gpu.settings.pixel_lighting;
    }

    fn materials(ptr: *anyopaque) bool {
        return from(ptr).shadesMaterials();
    }

    /// Sends the draws that follow to the face `face` of the reflections' cube, or back to the
    /// frame. The reflections are drawn where materials are shaded in linear light, once a texture
    /// with a material map has gone up: in a frame of floats, as the scene is, so that what a
    /// material reflects is lit as the frame is.
    fn reflectionsFace(ptr: *anyopaque, face: ?u3) ?u32 {
        const gpu = from(ptr);
        gpu.face = null;
        const chosen = face orelse return null;
        if (!gpu.shadesMaterials() or !gpu.linear or !gpu.has_materials or gpu.reflections_failed) return null;
        if (gpu.reflections == null) {
            gpu.reflections = gpu.cubeTexture(reflection_side, reflection_levels, c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER) catch |err| {
                log.err("the reflections are left out: {s}", .{@errorName(err)});
                gpu.reflections_failed = true;
                return null;
            };
        }
        gpu.face = chosen;
        gpu.reflected = true;
        return reflection_side;
    }

    /// A cube texture of the scene's format, `side` pixels square, of `levels` mipmap levels.
    fn cubeTexture(gpu: *Gpu, side: u32, levels: u32, usage: c.SDL_GPUTextureUsageFlags) sdl.Error!*c.SDL_GPUTexture {
        var info = std.mem.zeroes(c.SDL_GPUTextureCreateInfo);
        info.type = c.SDL_GPU_TEXTURETYPE_CUBE;
        info.format = gpu.colour_format;
        info.usage = usage;
        info.width = side;
        info.height = side;
        info.layer_count_or_depth = cube_face_count;
        info.num_levels = levels;
        return c.SDL_CreateGPUTexture(gpu.handle, &info) orelse fail("SDL_CreateGPUTexture");
    }

    /// Draws the reflections' faces from their runs, and makes the cube's mipmaps, the blur a rough
    /// surface reflects.
    fn drawReflections(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer) Error!void {
        const cube = gpu.reflections orelse return;
        for (0..cube_face_count) |face| {
            var colour = colourTarget(cube, c.SDL_GPU_LOADOP_CLEAR);
            colour.layer_or_depth_plane = @intCast(face);
            colour.clear_color = .{ .r = 0, .g = 0, .b = 0, .a = 1 };
            const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return fail("SDL_BeginGPURenderPass");
            gpu.drawRuns(commands, pass, .{ reflection_side, reflection_side }, gpu.runs.items, .reflections, @intCast(face), null);
            c.SDL_EndGPURenderPass(pass);
        }
        c.SDL_GenerateMipmapsForGPUTexture(commands, cube);
    }

    fn arrayTexture(gpu: *Gpu, shape: Shape, layers: u32, format: c.SDL_GPUTextureFormat) sdl.Error!*c.SDL_GPUTexture {
        var info = std.mem.zeroes(c.SDL_GPUTextureCreateInfo);
        info.type = c.SDL_GPU_TEXTURETYPE_2D_ARRAY;
        info.format = format;
        info.usage = c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
        info.width = shape.width;
        info.height = shape.height;
        info.layer_count_or_depth = layers;
        info.num_levels = shape.levels;
        return c.SDL_CreateGPUTexture(gpu.handle, &info) orelse fail("SDL_CreateGPUTexture");
    }

    fn end(ptr: *anyopaque) void {
        const gpu = from(ptr);
        gpu.submit() catch |err| log.err("the frame is not shown: {s}", .{@errorName(err)});
    }

    /// The next frame's command buffer, with the window's texture it goes to: null while the window
    /// has none, as when it is minimised, and in a capture run.
    const Opened = struct {
        commands: *c.SDL_GPUCommandBuffer,
        texture: Error!?*c.SDL_GPUTexture = null,
        width: u32 = 0,
        height: u32 = 0,

        /// Clears the window's texture, if there is one, where there is no frame to show.
        fn clear(opened: Opened) void {
            const texture = opened.texture catch return orelse return;
            clearTexture(opened.commands, texture);
        }
    };

    /// Waits until the display can take another frame, which with vsync is what paces the frames.
    ///
    /// **Improvement:** the main loop waits here before it reads the controls, so a frame shows
    /// what they say as late as possible. The frame it then draws goes to the texture this took.
    pub fn waitForDisplay(gpu: *Gpu) void {
        if (gpu.failed) return;
        _ = gpu.open() catch |err| log.err("the next frame has no command buffer: {t}", .{err});
    }

    /// Opens the next frame, unless it is open. The window's vsync and colours change only here,
    /// while no texture of the window is taken.
    fn open(gpu: *Gpu) Error!Opened {
        if (gpu.opened) |opened| return opened;
        if (!gpu.capture_only) {
            gpu.updateOutput();
            gpu.updateVsync();
        }
        var opened: Opened = .{ .commands = c.SDL_AcquireGPUCommandBuffer(gpu.handle) orelse return fail("SDL_AcquireGPUCommandBuffer") };
        if (!gpu.capture_only) {
            var texture: ?*c.SDL_GPUTexture = null;
            opened.texture = if (c.SDL_WaitAndAcquireGPUSwapchainTexture(opened.commands, gpu.window, &texture, &opened.width, &opened.height))
                texture
            else
                fail("SDL_WaitAndAcquireGPUSwapchainTexture");
        }
        gpu.opened = opened;
        return opened;
    }

    /// Draws the recorded frame and shows it: the new textures and the frame's vertices go up, the
    /// runs are drawn in order, and the frame goes to the window (`render`).
    ///
    /// Once its command buffer is acquired, the frame goes to the GPU whatever fails as it is
    /// recorded: SDL forbids cancelling a command buffer once its swapchain texture is acquired, and
    /// the copies already recorded put up the textures placed this frame, which a cancelled frame
    /// would lose. Only once it has gone are those uploads done (`sent`); where even that fails,
    /// they wait for the next frame.
    fn submit(gpu: *Gpu) Error!void {
        if (gpu.failed) return;
        const opened = try gpu.open();
        const size = gpu.frameSize();
        try gpu.ensureTargets(size);
        const targets = gpu.targets.?;
        // Many large textures go up in parts first, so that the frame's own upload is small.
        gpu.uploadInParts() catch |err| log.warn("the textures that wait go up with the frame: {t}", .{err});
        gpu.sending = 0;
        const rendered = gpu.render(opened, size, targets);
        gpu.opened = null;
        if (!c.SDL_SubmitGPUCommandBuffer(opened.commands)) return fail("SDL_SubmitGPUCommandBuffer");
        gpu.sent();
        return rendered;
    }

    /// The bytes of textures that go up in one transfer buffer at most, but for a single texture
    /// larger than that. A mission's textures all wait at once as its loading ends, and one buffer
    /// for them all took as much memory again as the textures themselves.
    const upload_part = 256 * 1024 * 1024;

    /// The bytes `item` sends up: its levels and its maps'.
    fn uploadBytes(item: Upload) u64 {
        var bytes: u64 = 0;
        for ([_]?[]const srtexture.Level{item.levels} ++ item.maps.list()) |each| {
            for (each orelse &.{}) |level| bytes += level.texels.len;
        }
        return bytes;
    }

    /// While more than `upload_part` bytes of textures wait, sends them up a part at a time, each
    /// in a command buffer of its own, and waits for the GPU to finish with it, which frees its
    /// transfer buffer. What is left goes up with the frame.
    fn uploadInParts(gpu: *Gpu) Error!void {
        while (true) {
            var waiting: u64 = 0;
            for (gpu.uploads.items) |item| waiting += uploadBytes(item);
            if (waiting <= upload_part) return;
            const commands = c.SDL_AcquireGPUCommandBuffer(gpu.handle) orelse return fail("SDL_AcquireGPUCommandBuffer");
            gpu.sending = 0;
            const copied = copied: {
                const copy = c.SDL_BeginGPUCopyPass(commands) orelse break :copied fail("SDL_BeginGPUCopyPass");
                defer c.SDL_EndGPUCopyPass(copy);
                break :copied gpu.uploadTextures(copy, upload_part);
            };
            // The copies recorded go up whatever failed, as a frame's do (`submit`).
            if (!c.SDL_SubmitGPUCommandBuffer(commands)) return fail("SDL_SubmitGPUCommandBuffer");
            gpu.sent();
            try copied;
            _ = c.SDL_WaitForGPUIdle(gpu.handle);
        }
    }

    /// Records the frame. Capture runs finish the frame in a texture. Interactive runs present the
    /// finished frame to the window's texture, or clear that if presentation fails.
    fn render(gpu: *Gpu, opened: Opened, size: [2]u32, targets: Targets) Error!void {
        const commands = opened.commands;
        errdefer opened.clear();
        try gpu.encode(commands, size, targets);
        if (gpu.capture_only) {
            _ = try gpu.finishFrame(commands, targets);
            return;
        }
        const texture = try opened.texture orelse return;
        try gpu.present(commands, targets, texture, opened.width, opened.height);
    }

    /// As the frame has gone to the GPU: the uploads it copied up are done, and their images are
    /// told that the GPU holds their pixels (`Image.held`), so that their owners can let go of
    /// their own.
    fn sent(gpu: *Gpu) void {
        std.debug.assert(gpu.sending <= gpu.uploads.items.len);
        for (gpu.uploads.items[0..gpu.sending]) |item| if (item.image) |image| {
            image.held = true;
        };
        gpu.uploads.replaceRangeAssumeCapacity(0, gpu.sending, &.{});
        gpu.sending = 0;
    }

    /// Puts the finished frame on the screen, with the display drawn over it: through the gamma
    /// ramp, where the brightness is other than 1, as the display's ramp showed the game's whole
    /// screen.
    fn present(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, targets: Targets, swapchain: *c.SDL_GPUTexture, width: u32, height: u32) Error!void {
        const shown = try gpu.finishFrame(commands, targets);
        if ((gpu.brightness != 1 or gpu.output.composition != .sdr) and !gpu.gamma_failed) {
            const format = c.SDL_GetGPUSwapchainTextureFormat(gpu.handle, gpu.window);
            if (gpu.gammaPipeline(format)) |pipeline_| {
                return gpu.screenPass(commands, swapchain, pipeline_, shown, shown, .of(.gamma, .{ 0, 0 }, gpu.brightness, .{ @floatFromInt(@backingInt(gpu.output.composition)), gpu.output.whiteLevel(), 0, 0 }));
            } else |err| {
                log.err("the brightness is left out: {s}", .{@errorName(err)});
                gpu.gamma_failed = true;
            }
        }
        var blit = std.mem.zeroes(c.SDL_GPUBlitInfo);
        blit.source = .{ .texture = shown, .w = targets.width, .h = targets.height };
        blit.destination = .{ .texture = swapchain, .w = width, .h = height };
        blit.load_op = c.SDL_GPU_LOADOP_DONT_CARE;
        blit.filter = c.SDL_GPU_FILTER_LINEAR;
        c.SDL_BlitGPUTexture(commands, &blit);
    }

    /// Finishes the scene, draws the HUD between any before-HUD and after-HUD effects, and keeps
    /// the composed texture for presentation or capture.
    fn finishFrame(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, targets: Targets) Error!*c.SDL_GPUTexture {
        try gpu.finish(commands, targets);
        const finished = targets.finished();
        var shown = finished;
        if (gpu.effect_source) |source| {
            var buffer: [effects.max_passes]effects.Pass = undefined;
            const shown_passes = if (gpu.mod_effects) source.passes(source.context, &buffer) else &.{};
            gpu.post.set(shown_passes, seconds());
        }
        const screen = if (gpu.post.passes.items.len > 0) try gpu.effectScreen(targets) else null;
        if (screen) |drawn| shown = gpu.post.draw(commands, drawn, .before_hud, shown, finished, gpu.read_depth orelse gpu.no_behind);
        try gpu.drawOverlay(commands, targets, shown);
        try gpu.drawPanels(commands);
        if (screen) |drawn| shown = gpu.post.draw(commands, drawn, .after_hud, shown, finished, gpu.read_depth orelse gpu.no_behind);
        gpu.shown = shown;
        return shown;
    }

    /// What the mods' post effects draw with.
    fn effectScreen(gpu: *Gpu, targets: Targets) sdl.Error!effects.Screen {
        try gpu.screenShaders();
        return .{
            .handle = gpu.handle,
            .vertex_shader = gpu.screen_vertex_shader.?,
            .sampler = gpu.screen_sampler,
            .format = gpu.finish_format,
            .width = targets.width,
            .height = targets.height,
        };
    }

    /// Adds a mod's post effect from its shader, compiled for both kinds of device. It draws when
    /// a frame's passes name it (`effect_source`).
    pub fn addEffect(gpu: *Gpu, spirv_words: []const u32, metal: []const u8) Error!effects.Id {
        return gpu.post.add(gpu.handle, gpu.spirv, if (gpu.spirv) std.mem.sliceAsBytes(spirv_words) else metal, effects.usesDepth(spirv_words));
    }

    /// Removes a mod's post effect.
    pub fn removeEffect(gpu: *Gpu, id: effects.Id) void {
        gpu.post.remove(gpu.handle, id);
    }

    /// Makes `variant`, above 0, a variant of the device's fragment shader compiled for both kinds
    /// of device (`gpu/variants.zig`), in place of what it was. Its pipeline for a solid model in
    /// the world is made with it: the system compiles the variant as its first pipeline is made,
    /// which can take a quarter of a second, and would hold up the frame that first draws with it.
    /// The variant's other pipelines take little after that.
    pub fn setVariant(gpu: *Gpu, variant: u16, spirv_words: []const u32, metal: []const u8) Error!void {
        std.debug.assert(variant != 0);
        try gpu.mod_shaders.shaders.ensureUnusedCapacity(gpu.gpa, 1);
        const made = try shader(gpu.handle, gpu.spirv, c.SDL_GPU_SHADERSTAGE_FRAGMENT, if (gpu.spirv) std.mem.sliceAsBytes(spirv_words) else metal, fragment_samplers, fragment_uniforms);
        gpu.removeVariant(variant);
        gpu.mod_shaders.shaders.putAssumeCapacity(variant, made);
        _ = gpu.pipeline(gpu.withHeldBloom(.{ .topology = .triangles, .depth = srd3d.depth(.world, .off), .blend = null, .variant = variant })) catch {};
    }

    /// Removes `variant` and the pipelines that draw with it, including any made with
    /// OpenReliant's own shader while it had none. SDL frees them once the frames that use them are
    /// done.
    pub fn removeVariant(gpu: *Gpu, variant: u16) void {
        std.debug.assert(variant != 0);
        // One at a time, as removing an entry moves the others.
        while (true) {
            var it = gpu.pipelines.iterator();
            const entry = while (it.next()) |entry| {
                if (entry.key_ptr.variant == variant) break entry;
            } else break;
            c.SDL_ReleaseGPUGraphicsPipeline(gpu.handle, entry.value_ptr.*);
            gpu.pipelines.removeByPtr(entry.key_ptr);
        }
        const removed = gpu.mod_shaders.shaders.fetchRemove(variant) orelse return;
        c.SDL_ReleaseGPUShader(gpu.handle, removed.value);
    }

    /// Finishes the frame into `composed`, where it has one: its bright parts taken into a
    /// half-size target, blurred along each axis in turn and added back, where it blooms; and, for
    /// a frame of floats, what stands past white eased into it, and dithered.
    fn finish(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, targets: Targets) sdl.Error!void {
        const composed = targets.composed orelse return;
        const last = gpu.finish_pipeline orelse return;
        const frame_image = targets.frame();
        const finishing = [4]f32{ @floatFromInt(@intFromBool(gpu.linear)), @floatFromInt(@intFromBool(gpu.linear and gpu.settings.dither and gpu.output.composition == .sdr)), @floatFromInt(@intFromBool(gpu.holds_bloom)), 0 };
        const bloom = targets.bloom orelse
            return gpu.screenPass(commands, composed, last, frame_image, frame_image, gpu.lastPass(0, finishing));
        const blur = gpu.bloom_pipeline.?;
        const across = 1 / @as(f32, @floatFromInt(targets.bloom_width));
        const down = 1 / @as(f32, @floatFromInt(targets.bloom_height));
        const unfinished: [4]f32 = @splat(0);
        try gpu.screenPass(commands, bloom[0], blur, frame_image, frame_image, .of(.bright, .{ 0, 0 }, bloom_threshold, finishing));
        var first = bloom[0];
        var second = bloom[1];
        var shaded = finishing;
        if (gpu.read_depth) |depth| if (gpu.sunDrawn()) {
            // The sun's light, from the scene's depth: the pass keeps the bright parts, adds the
            // glare and the dust's glow to them, and writes as the alpha the share of the frame's
            // light that is left. The blur softens it with them, and the last pass dims the frame
            // by it.
            const share = gpu.sunShare();
            const aspect = @as(f32, @floatFromInt(targets.bloom_width)) / @as(f32, @floatFromInt(targets.bloom_height));
            var uniforms: ScreenUniforms = .of(.sun, gpu.sun.at, shaft_strength * share, .{ aspect, gpu.sun.dust, 0, glare_strength * share });
            uniforms.area = gpu.sun.viewport;
            try gpu.screenPass(commands, second, blur, first, depth, uniforms);
            std.mem.swap(*c.SDL_GPUTexture, &first, &second);
            shaded[3] = 1;
        };
        try gpu.screenPass(commands, second, blur, first, frame_image, .of(.blur, .{ across, 0 }, 0, unfinished));
        try gpu.screenPass(commands, first, blur, second, frame_image, .of(.blur, .{ 0, down }, 0, unfinished));
        try gpu.screenPass(commands, composed, last, first, frame_image, gpu.lastPass(bloom_strength, shaded));
    }

    /// The uniforms of the pass that finishes the frame, its highlights eased toward what the window
    /// shows.
    fn lastPass(gpu: *const Gpu, level: f32, finishing: [4]f32) ScreenUniforms {
        var uniforms: ScreenUniforms = .of(.finish, .{ 0, 0 }, level, finishing);
        uniforms.area[0] = gpu.output.peak();
        uniforms.area[1] = if (gpu.sun.ahead) gpu.sun.radius else 0;
        const size = gpu.frameSize();
        uniforms.area[2] = @as(f32, @floatFromInt(size[0])) / @as(f32, @floatFromInt(size[1]));
        uniforms.settings[1..3].* = gpu.sun.at;
        return uniforms;
    }

    /// The frame's copy pass, the shadows' passes and the frame's render pass.
    fn encode(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, size: [2]u32, targets: Targets) Error!void {
        const copy = c.SDL_BeginGPUCopyPass(commands) orelse return fail("SDL_BeginGPUCopyPass");
        const copied = gpu.upload(copy);
        c.SDL_EndGPUCopyPass(copy);
        try copied;
        try gpu.shadows.draw(commands);

        // Every pipeline the frame needs, before the passes.
        for (gpu.runs.items) |run| _ = try gpu.pipeline(run.key);
        if (gpu.reflected) try gpu.drawReflections(commands);
        const scene = gpu.runs.items[0 .. gpu.overlay_from orelse gpu.runs.items.len];
        gpu.behind = try gpu.drawBehind(commands, size, scene);

        var colour = colourTarget(targets.colour, c.SDL_GPU_LOADOP_CLEAR);
        // While the scene holds back bloom, its alpha starts with none held back (`HeldBloom`).
        colour.clear_color = .{ .r = 0, .g = 0, .b = 0, .a = if (gpu.holds_bloom) 0 else 1 };
        if (targets.resolved) |resolved| {
            colour.store_op = c.SDL_GPU_STOREOP_RESOLVE;
            colour.resolve_texture = resolved;
        }
        // Depth is reversed, nearer greater, and clears to 0, as the device's `begin` has it.
        var depth = std.mem.zeroes(c.SDL_GPUDepthStencilTargetInfo);
        depth.texture = targets.depth;
        depth.clear_depth = 0;
        depth.load_op = c.SDL_GPU_LOADOP_CLEAR;
        depth.store_op = c.SDL_GPU_STOREOP_DONT_CARE;
        depth.stencil_load_op = c.SDL_GPU_LOADOP_DONT_CARE;
        depth.stencil_store_op = c.SDL_GPU_STOREOP_DONT_CARE;
        {
            const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, &depth) orelse return fail("SDL_BeginGPURenderPass");
            defer c.SDL_EndGPURenderPass(pass);
            gpu.drawRuns(commands, pass, size, scene, .scene, null, null);
        }
        gpu.read_depth = if (gpu.readsDepth()) try gpu.drawDepth(commands, size, scene) else null;
    }

    /// Whether this frame's depth is read back: for the sun's light, or by a mod's post effect.
    fn readsDepth(gpu: *const Gpu) bool {
        return gpu.sunDrawn() or (gpu.mod_effects and gpu.post.readsDepth());
    }

    /// Draws the scene's depth again into a texture of one sample that can be read, and returns
    /// it: the runs of `scene` that write depth, but for the cockpit's, with a pipeline that
    /// shades nothing (`depthKey`). The scene's own depth can't be read while it has several
    /// samples a pixel, which SDL's GPU interface can't sample, so this is drawn whatever the
    /// anti-aliasing. A value is the square root of the near plane over the distance, nearer
    /// greater, and 0 where nothing was drawn.
    fn drawDepth(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, size: [2]u32, scene: []const Run) Error!*c.SDL_GPUTexture {
        for (scene) |run| {
            if (run.key.depth.writing and !run.cockpit) _ = try gpu.pipeline(depthKey(run.key));
        }
        const targets = &gpu.targets.?;
        const texture = targets.read_depth orelse made: {
            const usage = c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
            targets.read_depth = try gpu.target(size, gpu.depth_format, usage, c.SDL_GPU_SAMPLECOUNT_1);
            break :made targets.read_depth.?;
        };
        var depth = std.mem.zeroes(c.SDL_GPUDepthStencilTargetInfo);
        depth.texture = texture;
        depth.clear_depth = 0;
        depth.load_op = c.SDL_GPU_LOADOP_CLEAR;
        depth.store_op = c.SDL_GPU_STOREOP_STORE;
        depth.stencil_load_op = c.SDL_GPU_LOADOP_DONT_CARE;
        depth.stencil_store_op = c.SDL_GPU_STOREOP_DONT_CARE;
        const pass = c.SDL_BeginGPURenderPass(commands, null, 0, &depth) orelse return fail("SDL_BeginGPURenderPass");
        defer c.SDL_EndGPURenderPass(pass);
        const target_size = [4]f32{ @floatFromInt(size[0]), @floatFromInt(size[1]), 0, 0 };
        c.SDL_PushGPUVertexUniformData(commands, 0, &target_size, @sizeOf(@TypeOf(target_size)));
        const geometry = gpu.geometry orelse return texture;
        geometry.bind(pass);
        for (scene) |run| {
            if (run.face != null or !run.key.depth.writing or run.cockpit) continue;
            c.SDL_BindGPUGraphicsPipeline(pass, gpu.pipelines.get(depthKey(run.key)).?);
            c.SDL_DrawGPUIndexedPrimitives(pass, run.count, 1, run.first, 0, 0);
        }
        return texture;
    }

    /// Draws what lies behind the draws of the scene that add their light linearly
    /// (`Run.adds_linearly`), where the frame has any: the scene's runs before the first of them,
    /// as the scene draws them but of one sample, into `Targets.behind`, made the first time it is
    /// needed. Those runs are the background layer's, the sky's, which uses no depth. The draws
    /// that add linearly read it, and add their light to it in linear light, so that the blend
    /// adds the difference (`shaders/device.glsl`). Returns it, or null where no run adds
    /// linearly.
    ///
    /// **Improvement:** the original adds every effect to the encoded colour. That stays for the
    /// game's effects, which were made for it, but the light a mod's atmosphere adds, the sunlight
    /// its haze scatters, would come out several times too bright over the sun's glow.
    fn drawBehind(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, size: [2]u32, scene: []const Run) Error!?*c.SDL_GPUTexture {
        const first = for (scene, 0..) |run, at| {
            if (run.adds_linearly) break at;
        } else return null;
        const before = scene[0..first];
        for (before) |run| _ = try gpu.pipeline(behindKey(run.key));
        const targets = &gpu.targets.?;
        const texture = targets.behind orelse made: {
            const usage = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
            targets.behind = try gpu.target(size, gpu.colour_format, usage, c.SDL_GPU_SAMPLECOUNT_1);
            break :made targets.behind.?;
        };
        const colour = colourTarget(texture, c.SDL_GPU_LOADOP_CLEAR);
        const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return fail("SDL_BeginGPURenderPass");
        defer c.SDL_EndGPURenderPass(pass);
        gpu.drawRuns(commands, pass, size, before, .behind, null, null);
        return texture;
    }

    /// The device shader's `Frame` block (`shaders/device.glsl`): `settings`, then `reflection`.
    const FrameSettings = extern struct {
        /// 1 to draw in 16-bit colour, dithered; 1 to magnify textures with a Catmull-Rom filter;
        /// 1 to dither 32-bit colour too; 1 to light in linear light.
        sixteen_bit: f32,
        crisp: f32,
        dither: f32,
        linear: f32,
        /// The reflections' levels where they were drawn this frame, else 0, and the frame's size
        /// in pixels.
        reflection_levels: f32,
        height: f32,
        width: f32,
        /// 1 to keep the light past white that the window shows.
        past_white: f32,

        comptime {
            std.debug.assert(@sizeOf(FrameSettings) == 2 * 4 * @sizeOf(f32));
        }
    };

    /// Draws those of `runs` that go to `face`, a face of the reflections' cube or the frame for
    /// null, and to `panel`, a panel or the frame for null, in `pass`, into a target `size` pixels
    /// across and down: each with its pipeline and its texture array, the shadows' maps, the
    /// array's maps, the reflections and the panels beside it.
    fn drawRuns(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, pass: *c.SDL_GPURenderPass, size: [2]u32, runs: []const Run, into: Into, face: ?u3, panel: ?device.Panel) void {
        const target_size = [4]f32{ @floatFromInt(size[0]), @floatFromInt(size[1]), 0, 0 };
        c.SDL_PushGPUVertexUniformData(commands, 0, &target_size, @sizeOf(@TypeOf(target_size)));
        // A frame of floats is dithered once it is finished; the reflections, in floats too, never
        // are.
        const floats = gpu.linear and into != .finished;
        // The scene's pixels read the reflections drawn this frame: their levels, or 0 for none.
        // What lies behind is drawn as the scene is.
        const reflecting = (into == .scene or into == .behind) and gpu.reflected;
        const frame_settings: FrameSettings = .{
            .sixteen_bit = @floatFromInt(@intFromBool(!floats and gpu.settings.sixteen_bit)),
            .crisp = @floatFromInt(@intFromBool(gpu.settings.filter == .crisp)),
            .dither = @floatFromInt(@intFromBool(!floats and gpu.settings.dither)),
            .linear = @floatFromInt(@intFromBool(gpu.linear)),
            .reflection_levels = if (reflecting) reflection_levels else 0,
            .height = target_size[1],
            .width = target_size[0],
            .past_white = @floatFromInt(@intFromBool((into == .scene or into == .behind) and gpu.output.peak() > 1)),
        };
        c.SDL_PushGPUFragmentUniformData(commands, 0, &frame_settings, @sizeOf(@TypeOf(frame_settings)));
        c.SDL_PushGPUFragmentUniformData(commands, 1, &gpu.lighting, @sizeOf(Lighting));
        c.SDL_PushGPUFragmentUniformData(commands, 2, &gpu.shadows.uniforms, @sizeOf(shadow.Uniforms));
        var custom: variants.Uniforms = .{
            .surface = @splat(0),
            .lighting = gpu.mod_shaders.lighting,
            .time = .{ seconds(), 0, 0, 0 },
        };
        c.SDL_PushGPUFragmentUniformData(commands, variants.uniform_slot, &custom, @sizeOf(variants.Uniforms));
        const geometry = gpu.geometry orelse return;
        geometry.bind(pass);
        // The scene's textures wrap; the images drawn over the finished frame are held at their
        // edges.
        const sampler = switch (into) {
            .scene, .reflections, .behind, .depth => gpu.sampler,
            .finished => gpu.edge_sampler,
        };
        const around = if (reflecting) gpu.reflections orelse gpu.no_reflections else gpu.no_reflections;
        // Only the scene's runs read what lies behind them.
        const behind = if (into == .scene) gpu.behind orelse gpu.no_behind else gpu.no_behind;
        // The scene's surfaces show the panels as the last frame drew them (`drawPanels`).
        const panels = if (into == .scene) gpu.panels orelse gpu.no_maps else gpu.no_maps;
        for (runs) |run| {
            if (run.face != face or run.panel != panel) continue;
            // What lies behind is drawn with pipelines of its own.
            const key = if (into == .behind) behindKey(run.key) else run.key;
            c.SDL_BindGPUGraphicsPipeline(pass, gpu.pipelines.get(key).?);
            if (!std.meta.eql(custom.surface, run.parameters) or !std.meta.eql(custom.object, run.object) or custom.bloom[0] != run.bloom) {
                custom.surface = run.parameters;
                custom.object = run.object;
                custom.bloom[0] = run.bloom;
                c.SDL_PushGPUFragmentUniformData(commands, variants.uniform_slot, &custom, @sizeOf(variants.Uniforms));
            }
            const array = gpu.arrays.items[run.array orelse gpu.blank.array];
            const read = if (run.held) gpu.edge_sampler else sampler;
            const bindings = [fragment_samplers]c.SDL_GPUTextureSamplerBinding{
                .{ .texture = array.texture, .sampler = read },
                gpu.shadows.binding(),
                .{ .texture = array.maps.get(.normal) orelse gpu.no_maps, .sampler = read },
                .{ .texture = array.maps.get(.orm) orelse gpu.no_maps, .sampler = read },
                .{ .texture = around, .sampler = gpu.reflection_sampler },
                .{ .texture = array.maps.get(.emissive) orelse gpu.no_maps, .sampler = read },
                .{ .texture = behind, .sampler = gpu.screen_sampler },
                .{ .texture = panels, .sampler = gpu.screen_sampler },
            };
            c.SDL_BindGPUFragmentSamplers(pass, 0, &bindings, bindings.len);
            c.SDL_DrawGPUIndexedPrimitives(pass, run.count, 1, run.first, 0, 0);
        }
    }

    /// Draws what was recorded over the finished frame into `into`, after the bloom has been added
    /// to it, so that the display the game drew over its own frame is not bloomed with the scene.
    fn drawOverlay(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer, targets: Targets, into: *c.SDL_GPUTexture) sdl.Error!void {
        const first = gpu.overlay_from orelse return;
        const runs = gpu.runs.items[@min(first, gpu.runs.items.len)..];
        if (runs.len == 0) return;
        // Their pipelines were made with the scene's (`encode`).
        const colour = colourTarget(into, c.SDL_GPU_LOADOP_LOAD);
        const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return fail("SDL_BeginGPURenderPass");
        defer c.SDL_EndGPURenderPass(pass);
        gpu.drawRuns(commands, pass, .{ targets.width, targets.height }, runs, .finished, null, null);
    }

    /// Draws the runs over the finished frame that go into a panel (`Run.panel`) into their layer
    /// of `panels`, each cleared first, and clears a panel that held something and has nothing
    /// drawn into it now. The scene of the next frame shows them, a frame late: the panels are
    /// drawn with the display, after the scene.
    ///
    /// **Improvement:** OpenReliant's, so that a mod can show the game's own windows, such as the
    /// comms window and the radio's face, on a screen in the cockpit's model.
    fn drawPanels(gpu: *Gpu, commands: *c.SDL_GPUCommandBuffer) sdl.Error!void {
        const first = gpu.overlay_from orelse return;
        const runs = gpu.runs.items[@min(first, gpu.runs.items.len)..];
        var drawn: std.StaticBitSet(device.panel_count) = .empty;
        for (runs) |run| {
            if (run.panel) |panel| drawn.set(panel);
        }
        const touched = drawn.unionWith(gpu.panels_held);
        if (touched.count() == 0) return;
        const panels = gpu.panels orelse made: {
            var info = std.mem.zeroes(c.SDL_GPUTextureCreateInfo);
            info.type = c.SDL_GPU_TEXTURETYPE_2D_ARRAY;
            info.format = gpu.finish_format;
            info.usage = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
            info.width = device.panel_size;
            info.height = device.panel_size;
            info.layer_count_or_depth = device.panel_count;
            info.num_levels = 1;
            gpu.panels = c.SDL_CreateGPUTexture(gpu.handle, &info) orelse return fail("SDL_CreateGPUTexture");
            break :made gpu.panels.?;
        };
        var each = touched.iterator(.{});
        while (each.next()) |at| {
            const panel: device.Panel = @intCast(at);
            var colour = colourTarget(panels, c.SDL_GPU_LOADOP_CLEAR);
            colour.clear_color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
            colour.layer_or_depth_plane = panel;
            const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return fail("SDL_BeginGPURenderPass");
            defer c.SDL_EndGPURenderPass(pass);
            gpu.drawRuns(commands, pass, .{ device.panel_size, device.panel_size }, runs, .finished, null, panel);
        }
        gpu.panels_held = drawn;
    }

    /// Sends the frame's new textures, its vertices and indices, and the shadows' casters to the
    /// GPU.
    fn upload(gpu: *Gpu, copy: *c.SDL_GPUCopyPass) Error!void {
        try gpu.uploadTextures(copy, null);
        try Geometry.upload(&gpu.geometry, gpu.handle, copy, std.mem.sliceAsBytes(gpu.vertices.items), std.mem.sliceAsBytes(gpu.indices.items));
        try gpu.shadows.upload(gpu.handle, copy);
    }

    /// Puts the textures that wait (`uploads`) in their layers, every level, with their maps, first
    /// making larger any array that has run out of layers, and making the arrays of maps the first
    /// maps of an array need. Every texture it needs and the transfer buffer are made before
    /// anything changes, so that where one can't be, nothing changes, and the uploads wait for the
    /// next frame. They are done once the frame has gone to the GPU (`sent`).
    ///
    /// With `most`, only the first of them go up, as many as take that many bytes, and at least
    /// one: the rest wait (`uploadInParts`).
    fn uploadTextures(gpu: *Gpu, copy: *c.SDL_GPUCopyPass, most: ?u64) Error!void {
        if (gpu.uploads.items.len == 0) return;
        const going = going: {
            const limit = most orelse break :going gpu.uploads.items;
            var bytes: u64 = 0;
            for (gpu.uploads.items, 0..) |item, index| {
                bytes += uploadBytes(item);
                if (bytes > limit and index != 0) break :going gpu.uploads.items[0..index];
            }
            break :going gpu.uploads.items;
        };
        gpu.made.clearRetainingCapacity();
        errdefer {
            for (gpu.made.items) |made| c.SDL_ReleaseGPUTexture(gpu.handle, made.texture);
            gpu.made.clearRetainingCapacity();
        }
        for (gpu.arrays.items, 0..) |array, index| {
            if (array.count <= array.capacity) continue;
            const capacity = grownCapacity(array.shape, array.count);
            try gpu.make(index, null, capacity);
            for (array.maps.values, 0..) |map, kind| {
                if (map != null) try gpu.make(index, @fromBackingInt(@intCast(kind)), capacity);
            }
        }
        var sizing: Packing = .{};
        for (gpu.uploads.items) |item| {
            const array = gpu.arrays.items[item.slot.array];
            for (item.maps.list(), array.maps.values, 0..) |levels, map, kind| {
                const map_kind: MapKind = @fromBackingInt(@intCast(kind));
                if (levels == null or map != null or gpu.making(item.slot.array, map_kind)) continue;
                try gpu.make(item.slot.array, map_kind, if (array.count > array.capacity) grownCapacity(array.shape, array.count) else array.capacity);
            }
        }
        for (going) |item| {
            for ([_]?[]const srtexture.Level{item.levels} ++ item.maps.list()) |each| {
                for (each orelse &.{}) |level| _ = sizing.place(level.texels.len);
            }
        }
        const size = std.math.cast(u32, sizing.end) orelse return error.OutOfMemory;
        const transfer = c.SDL_CreateGPUTransferBuffer(gpu.handle, &.{ .usage = c.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, .size = size }) orelse return fail("SDL_CreateGPUTransferBuffer");
        defer c.SDL_ReleaseGPUTransferBuffer(gpu.handle, transfer);
        const mapped: [*]u8 = @ptrCast(c.SDL_MapGPUTransferBuffer(gpu.handle, transfer, false) orelse return fail("SDL_MapGPUTransferBuffer"));

        // Nothing fails from here on.
        for (gpu.made.items) |made| gpu.install(copy, made);
        gpu.made.clearRetainingCapacity();
        for (gpu.arrays.items) |*array| {
            if (array.count > array.capacity) array.capacity = grownCapacity(array.shape, array.count);
        }
        var filling: Packing = .{};
        for (going) |item| {
            const array = gpu.arrays.items[item.slot.array];
            uploadLevels(copy, transfer, mapped, &filling, array.texture, item.slot.layer, item.levels);
            for (item.maps.list(), array.maps.values) |map, texture| {
                if (map) |levels| if (texture) |into| uploadLevels(copy, transfer, mapped, &filling, into, item.slot.layer, levels);
            }
        }
        c.SDL_UnmapGPUTransferBuffer(gpu.handle, transfer);
        gpu.sending = going.len;
    }

    /// Makes a texture `layers` layers long for the array at `index`, its own or a map of `kind`'s,
    /// which takes the array's place once nothing can fail (`install`).
    fn make(gpu: *Gpu, index: usize, kind: ?MapKind, layers: u32) Error!void {
        try gpu.made.ensureUnusedCapacity(gpu.gpa, 1);
        const shape = gpu.arrays.items[index].shape;
        const format = if (kind) |map| mapFormat(map, shape.format, gpu.linear) else sdlFormat(shape.format, gpu.linear);
        gpu.made.appendAssumeCapacity(.{ .array = @intCast(index), .map = kind, .texture = try gpu.arrayTexture(shape, layers, format) });
    }

    /// Whether a texture for the map of `kind` of the array at `index` has been made this frame.
    fn making(gpu: *const Gpu, index: u16, kind: MapKind) bool {
        for (gpu.made.items) |made| {
            if (made.array == index and made.map == kind) return true;
        }
        return false;
    }

    /// Puts `made` in its array's place: a larger texture takes the layers of the one it replaces
    /// (`outgrow`).
    fn install(gpu: *Gpu, copy: *c.SDL_GPUCopyPass, made: Made) void {
        const array = &gpu.arrays.items[made.array];
        if (made.map) |kind| {
            if (array.maps.get(kind)) |smaller| gpu.outgrow(copy, array.*, smaller, made.texture);
            array.maps.set(kind, made.texture);
        } else {
            gpu.outgrow(copy, array.*, array.texture, made.texture);
            array.texture = made.texture;
        }
    }

    /// Copies every layer of `smaller`, a texture of `array` as long as its capacity, at every
    /// level, into the same layers of `larger`, and lets `smaller` go.
    fn outgrow(gpu: *Gpu, copy: *c.SDL_GPUCopyPass, array: Array, smaller: *c.SDL_GPUTexture, larger: *c.SDL_GPUTexture) void {
        for (0..array.capacity) |layer| {
            for (0..array.shape.levels) |level| {
                c.SDL_CopyGPUTextureToTexture(
                    copy,
                    &.{ .texture = smaller, .mip_level = @intCast(level), .layer = @intCast(layer) },
                    &.{ .texture = larger, .mip_level = @intCast(level), .layer = @intCast(layer) },
                    @max(array.shape.width >> @intCast(level), 1),
                    @max(array.shape.height >> @intCast(level), 1),
                    1,
                    false,
                );
            }
        }
        c.SDL_ReleaseGPUTexture(gpu.handle, smaller);
    }

    /// The frame's colour and depth targets for `size`, made again when it changes.
    fn ensureTargets(gpu: *Gpu, size: [2]u32) sdl.Error!void {
        if (gpu.targets) |targets| {
            if (targets.width == size[0] and targets.height == size[1]) return;
            gpu.releaseTargets();
        }
        const one = c.SDL_GPU_SAMPLECOUNT_1;
        const many = gpu.samples != one;
        const finished = c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET | c.SDL_GPU_TEXTUREUSAGE_SAMPLER;
        const colour = try gpu.target(size, gpu.colour_format, if (many) c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET else finished, gpu.samples);
        errdefer c.SDL_ReleaseGPUTexture(gpu.handle, colour);
        const resolved = if (many) try gpu.target(size, gpu.colour_format, finished, one) else null;
        errdefer if (resolved) |r| c.SDL_ReleaseGPUTexture(gpu.handle, r);
        const depth = try gpu.target(size, gpu.depth_format, c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET, gpu.samples);
        errdefer c.SDL_ReleaseGPUTexture(gpu.handle, depth);
        const half = [2]u32{ @max(size[0] / 2, 1), @max(size[1] / 2, 1) };
        var bloom: ?[2]*c.SDL_GPUTexture = null;
        errdefer if (bloom) |made| for (made) |texture| c.SDL_ReleaseGPUTexture(gpu.handle, texture);
        if (gpu.bloom_pipeline != null) {
            const first = try gpu.target(half, gpu.colour_format, finished, one);
            errdefer c.SDL_ReleaseGPUTexture(gpu.handle, first);
            bloom = .{ first, try gpu.target(half, gpu.colour_format, finished, one) };
        }
        const composed = if (gpu.finish_pipeline != null) try gpu.target(size, gpu.finish_format, finished, one) else null;
        gpu.targets = .{
            .width = size[0],
            .height = size[1],
            .colour = colour,
            .resolved = resolved,
            .depth = depth,
            .bloom = bloom,
            .bloom_width = half[0],
            .bloom_height = half[1],
            .composed = composed,
        };
    }

    fn target(gpu: *Gpu, size: [2]u32, format: c.SDL_GPUTextureFormat, usage: c.SDL_GPUTextureUsageFlags, samples: c.SDL_GPUSampleCount) sdl.Error!*c.SDL_GPUTexture {
        var info = std.mem.zeroes(c.SDL_GPUTextureCreateInfo);
        info.type = c.SDL_GPU_TEXTURETYPE_2D;
        info.format = format;
        info.usage = usage;
        info.width = size[0];
        info.height = size[1];
        info.layer_count_or_depth = 1;
        info.num_levels = 1;
        info.sample_count = samples;
        return c.SDL_CreateGPUTexture(gpu.handle, &info) orelse fail("SDL_CreateGPUTexture");
    }

    fn releaseTargets(gpu: *Gpu) void {
        const targets = gpu.targets orelse return;
        c.SDL_ReleaseGPUTexture(gpu.handle, targets.colour);
        if (targets.resolved) |r| c.SDL_ReleaseGPUTexture(gpu.handle, r);
        c.SDL_ReleaseGPUTexture(gpu.handle, targets.depth);
        if (targets.bloom) |bloom| for (bloom) |texture| c.SDL_ReleaseGPUTexture(gpu.handle, texture);
        if (targets.composed) |texture| c.SDL_ReleaseGPUTexture(gpu.handle, texture);
        if (targets.behind) |texture| c.SDL_ReleaseGPUTexture(gpu.handle, texture);
        if (targets.read_depth) |texture| c.SDL_ReleaseGPUTexture(gpu.handle, texture);
        gpu.targets = null;
        gpu.shown = null;
    }

    /// The pipeline for a topology and render states, made the first time it is needed: depth
    /// tested greater or equal, as the driver's reversed depth has it, and written as the state
    /// says; blended by the driver's factors, or not at all. A mod's variant that the GPU refuses
    /// to draw with is left out, and the pipeline uses OpenReliant's own shader.
    fn pipeline(gpu: *Gpu, key: PipelineKey) Error!*c.SDL_GPUGraphicsPipeline {
        if (gpu.pipelines.get(key)) |found| return found;
        try gpu.pipelines.ensureUnusedCapacity(gpu.gpa, 1);
        const attributes = [_]c.SDL_GPUVertexAttribute{
            .{ .location = 0, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT4, .offset = @offsetOf(Vertex, "position") },
            .{ .location = 1, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_UBYTE4_NORM, .offset = @offsetOf(Vertex, "diffuse") },
            .{ .location = 2, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, .offset = @offsetOf(Vertex, "uv") },
            .{ .location = 3, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_INT, .offset = @offsetOf(Vertex, "layer") },
            .{ .location = 4, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(Vertex, "view") },
            .{ .location = 5, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(Vertex, "normal") },
            .{ .location = 6, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_UINT, .offset = @offsetOf(Vertex, "light_mask") },
            .{ .location = 7, .buffer_slot = 0, .format = c.SDL_GPU_VERTEXELEMENTFORMAT_UINT, .offset = @offsetOf(Vertex, "shading") },
        };
        const buffer: c.SDL_GPUVertexBufferDescription = .{ .slot = 0, .pitch = @sizeOf(Vertex), .input_rate = c.SDL_GPU_VERTEXINPUTRATE_VERTEX };
        var colour = std.mem.zeroes(c.SDL_GPUColorTargetDescription);
        // What is drawn over the finished frame goes into its format.
        colour.format = switch (key.into) {
            .scene, .reflections, .behind, .depth => gpu.colour_format,
            .finished => gpu.finish_format,
        };
        // The original's back buffer kept no alpha, and blending reads only the source's: alpha
        // stays as cleared, but where the draw keeps the light that mustn't bloom there
        // (`HeldBloom`). One that adds it has multiplied its colour by its alpha itself.
        colour.blend_state.enable_color_write_mask = true;
        colour.blend_state.color_write_mask = c.SDL_GPU_COLORCOMPONENT_R | c.SDL_GPU_COLORCOMPONENT_G | c.SDL_GPU_COLORCOMPONENT_B;
        if (key.held_bloom != .left) colour.blend_state.color_write_mask |= c.SDL_GPU_COLORCOMPONENT_A;
        if (key.blend) |factors| {
            const added = key.held_bloom == .added;
            colour.blend_state.enable_blend = true;
            colour.blend_state.src_color_blendfactor = if (added) c.SDL_GPU_BLENDFACTOR_ONE else blendFactor(factors.source);
            colour.blend_state.dst_color_blendfactor = blendFactor(factors.destination);
            colour.blend_state.color_blend_op = c.SDL_GPU_BLENDOP_ADD;
            colour.blend_state.src_alpha_blendfactor = if (added) c.SDL_GPU_BLENDFACTOR_ONE else blendFactor(factors.source);
            colour.blend_state.dst_alpha_blendfactor = blendFactor(factors.destination);
            colour.blend_state.alpha_blend_op = c.SDL_GPU_BLENDOP_ADD;
        }
        var info = std.mem.zeroes(c.SDL_GPUGraphicsPipelineCreateInfo);
        // The depth that is read back has stages of its own, which shade nothing.
        info.vertex_shader = if (key.into == .depth) gpu.depth_vertex_shader else gpu.vertex_shader;
        info.fragment_shader = if (key.into == .depth)
            gpu.depth_fragment_shader
        else if (key.variant == 0) gpu.fragment_shader else gpu.mod_shaders.shaders.get(key.variant) orelse gpu.fragment_shader;
        info.vertex_input_state = .{ .vertex_buffer_descriptions = &buffer, .num_vertex_buffers = 1, .vertex_attributes = &attributes, .num_vertex_attributes = attributes.len };
        info.primitive_type = switch (key.topology) {
            .points => c.SDL_GPU_PRIMITIVETYPE_POINTLIST,
            .lines => c.SDL_GPU_PRIMITIVETYPE_LINELIST,
            .triangles => c.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
        };
        info.rasterizer_state.fill_mode = c.SDL_GPU_FILLMODE_FILL;
        info.rasterizer_state.cull_mode = c.SDL_GPU_CULLMODE_NONE;
        // Direct3D 7 clipped transformed vertices to the screen but not in depth.
        info.rasterizer_state.enable_depth_clip = false;
        info.multisample_state.sample_count = if (key.into == .scene) gpu.samples else c.SDL_GPU_SAMPLECOUNT_1;
        info.depth_stencil_state.enable_depth_test = key.depth.testing;
        info.depth_stencil_state.enable_depth_write = key.depth.writing;
        info.depth_stencil_state.compare_op = c.SDL_GPU_COMPAREOP_GREATER_OR_EQUAL;
        info.target_info = .{
            .color_target_descriptions = &colour,
            // The depth that is read back has no colour to go with it.
            .num_color_targets = if (key.into == .depth) 0 else 1,
            .depth_stencil_format = gpu.depth_format,
            // What is drawn over the finished frame, or into the reflections, has no depth buffer
            // to go with it.
            .has_depth_stencil_target = key.into == .scene or key.into == .depth,
        };
        const made = c.SDL_CreateGPUGraphicsPipeline(gpu.handle, &info) orelse own: {
            // The GPU can refuse a mod's variant even though it compiled. The variant is then left
            // out, like one that doesn't compile, and its draws look as if it had none: these draw
            // with OpenReliant's own shader, and later ones no longer pick it (`Variants.pick`).
            const refused = gpu.mod_shaders.shaders.fetchRemove(key.variant) orelse return fail("SDL_CreateGPUGraphicsPipeline");
            log.warn("a mod's surface or lighting function is left out: the GPU can't draw with it: {s}", .{c.SDL_GetError()});
            c.SDL_ReleaseGPUShader(gpu.handle, refused.value);
            info.fragment_shader = gpu.fragment_shader;
            break :own c.SDL_CreateGPUGraphicsPipeline(gpu.handle, &info) orelse return fail("SDL_CreateGPUGraphicsPipeline");
        };
        gpu.pipelines.putAssumeCapacity(key, made);
        return made;
    }

    /// A frame read back: rows of red, green, blue and alpha from the top, `size` pixels across
    /// and down.
    pub const Capture = struct { rgba: []u8, size: [2]u32 };

    /// The last frame drawn: what a screenshot saves, with 8 bits per channel.
    ///
    /// **Improvement:** an HDR frame holds highlights past white. The screenshot eases them toward
    /// white, with the curve and the dither that finish a frame for an SDR window, rather than
    /// clipping them.
    pub fn capture(gpu: *Gpu, gpa: Allocator) Error!Capture {
        const targets = gpu.targets orelse {
            log.err("no frame drawn to capture", .{});
            return error.Sdl;
        };
        const size = [2]u32{ targets.width, targets.height };
        const bytes = std.math.cast(u32, @as(u64, size[0]) * size[1] * 4) orelse return error.OutOfMemory;
        const rgba = try gpa.alloc(u8, bytes);
        errdefer gpa.free(rgba);
        // Through a texture of 8-bit channels, whatever the frame's format.
        const plain = try gpu.target(size, c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM, c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET, c.SDL_GPU_SAMPLECOUNT_1);
        defer c.SDL_ReleaseGPUTexture(gpu.handle, plain);
        const transfer = c.SDL_CreateGPUTransferBuffer(gpu.handle, &.{ .usage = c.SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD, .size = bytes }) orelse return fail("SDL_CreateGPUTransferBuffer");
        defer c.SDL_ReleaseGPUTransferBuffer(gpu.handle, transfer);

        const shown = gpu.shown orelse targets.finished();
        const eased = if (gpu.output.composition == .sdr) null else try gpu.screenshotPipeline();
        const commands = c.SDL_AcquireGPUCommandBuffer(gpu.handle) orelse return fail("SDL_AcquireGPUCommandBuffer");
        if (eased) |pipeline_| {
            const dither: f32 = @floatFromInt(@intFromBool(gpu.settings.dither));
            gpu.screenPass(commands, plain, pipeline_, shown, shown, .of(.screenshot, .{ 0, 0 }, 0, .{ 0, dither, 0, 0 })) catch |err| {
                _ = c.SDL_CancelGPUCommandBuffer(commands);
                return err;
            };
        } else {
            var blit = std.mem.zeroes(c.SDL_GPUBlitInfo);
            blit.source = .{ .texture = shown, .w = size[0], .h = size[1] };
            blit.destination = .{ .texture = plain, .w = size[0], .h = size[1] };
            blit.load_op = c.SDL_GPU_LOADOP_DONT_CARE;
            blit.filter = c.SDL_GPU_FILTER_NEAREST;
            c.SDL_BlitGPUTexture(commands, &blit);
        }
        const copy = c.SDL_BeginGPUCopyPass(commands) orelse {
            _ = c.SDL_CancelGPUCommandBuffer(commands);
            return fail("SDL_BeginGPUCopyPass");
        };
        c.SDL_DownloadFromGPUTexture(
            copy,
            &.{ .texture = plain, .w = size[0], .h = size[1], .d = 1 },
            &.{ .transfer_buffer = transfer, .offset = 0, .pixels_per_row = size[0], .rows_per_layer = size[1] },
        );
        c.SDL_EndGPUCopyPass(copy);
        const fence = c.SDL_SubmitGPUCommandBufferAndAcquireFence(commands) orelse return fail("SDL_SubmitGPUCommandBufferAndAcquireFence");
        defer c.SDL_ReleaseGPUFence(gpu.handle, fence);
        if (!c.SDL_WaitForGPUFences(gpu.handle, true, &fence, 1)) return fail("SDL_WaitForGPUFences");
        const mapped: [*]const u8 = @ptrCast(c.SDL_MapGPUTransferBuffer(gpu.handle, transfer, false) orelse return fail("SDL_MapGPUTransferBuffer"));
        @memcpy(rgba, mapped[0..bytes]);
        c.SDL_UnmapGPUTransferBuffer(gpu.handle, transfer);
        return .{ .rgba = rgba, .size = size };
    }
};

fn topology(primitive: device.Primitive) Topology {
    return switch (primitive) {
        .points => .points,
        .lines => .lines,
        .triangles, .strip, .fan => .triangles,
    };
}

/// Appends a draw's primitives to `list` as a list of their topology, its vertices numbered from
/// `base`: strips and fans as the triangles they make. Direct3D culled nothing, so a strip's
/// alternating winding is kept as it comes.
fn appendList(gpa: Allocator, list: *std.ArrayList(u32), primitive: device.Primitive, base: u32, vertex_count: usize, indices: ?[]const u16) Allocator.Error!void {
    const count = if (indices) |i| i.len else vertex_count;
    const at = struct {
        fn index(from: u32, picked: ?[]const u16, n: usize) u32 {
            return from + if (picked) |p| p[n] else @as(u32, @intCast(n));
        }
    };
    switch (primitive) {
        .points, .lines, .triangles => {
            try list.ensureUnusedCapacity(gpa, count);
            for (0..count) |n| list.appendAssumeCapacity(at.index(base, indices, n));
        },
        .strip, .fan => if (count >= 3) {
            try list.ensureUnusedCapacity(gpa, (count - 2) * 3);
            for (2..count) |n| {
                const corners: [3]usize = if (primitive == .strip) .{ n - 2, n - 1, n } else .{ 0, n - 1, n };
                for (corners) |m| list.appendAssumeCapacity(at.index(base, indices, m));
            }
        },
    }
}

/// Whether a frame of `format` has an alpha, which can keep the light that mustn't bloom.
fn hasAlpha(format: c.SDL_GPUTextureFormat) bool {
    return format == c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT or format == c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM;
}

/// Runs `next` on from `last` when both draw with the same pipeline and array: a run with no
/// texture joins any.
fn join(last: *Run, next: Run) bool {
    if (!std.meta.eql(last.key, next.key) or last.held != next.held or last.face != next.face or last.adds_linearly != next.adds_linearly) return false;
    if (last.cockpit != next.cockpit or last.panel != next.panel) return false;
    if (!std.meta.eql(last.parameters, next.parameters) or !std.meta.eql(last.object, next.object) or last.bloom != next.bloom) return false;
    if (last.array != null and next.array != null and last.array.? != next.array.?) return false;
    if (last.first + last.count != next.first) return false;
    last.count += next.count;
    if (last.array == null) last.array = next.array;
    return true;
}

fn blendFactor(factor: srd3d.BlendFactor) c.SDL_GPUBlendFactor {
    return switch (factor) {
        .zero => c.SDL_GPU_BLENDFACTOR_ZERO,
        .one => c.SDL_GPU_BLENDFACTOR_ONE,
        .source_alpha => c.SDL_GPU_BLENDFACTOR_SRC_ALPHA,
        .inverse_source_alpha => c.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
    };
}

/// The seconds since SDL started, which the mods' shaders get as the time. Worked out in `f64`, as
/// the milliseconds outgrow an `f32`'s precision within hours.
fn seconds() f32 {
    return @floatCast(@as(f64, @floatFromInt(c.SDL_GetTicks())) / std.time.ms_per_s);
}

/// A render pass's colour target of `texture`: cleared to black first, kept as it is, or left for
/// the pass to draw over whole, as `load` says, and kept once the pass ends.
fn colourTarget(texture: *c.SDL_GPUTexture, load: c.SDL_GPULoadOp) c.SDL_GPUColorTargetInfo {
    var colour = std.mem.zeroes(c.SDL_GPUColorTargetInfo);
    colour.texture = texture;
    colour.load_op = load;
    colour.store_op = c.SDL_GPU_STOREOP_STORE;
    return colour;
}

/// Draws the screen-wide triangle into `into` with `pipeline`, reading `source` and `frame_image`
/// with `sampler` and pushing `uniforms` to the fragment stage. Used by the screen's passes and by
/// the mods' post effects (`gpu/effects.zig`).
/// The most textures a screen pass reads: a mod's post effect's (`effects.zig`).
const most_screen_textures = 3;

pub fn drawScreenPass(
    commands: *c.SDL_GPUCommandBuffer,
    into: *c.SDL_GPUTexture,
    pipeline: *c.SDL_GPUGraphicsPipeline,
    sampler: *c.SDL_GPUSampler,
    textures: []const *c.SDL_GPUTexture,
    uniforms: []const u8,
) sdl.Error!void {
    const colour = colourTarget(into, c.SDL_GPU_LOADOP_DONT_CARE);
    const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return fail("SDL_BeginGPURenderPass");
    defer c.SDL_EndGPURenderPass(pass);
    c.SDL_BindGPUGraphicsPipeline(pass, pipeline);
    var bindings: [most_screen_textures]c.SDL_GPUTextureSamplerBinding = undefined;
    for (textures, bindings[0..textures.len]) |texture, *binding| binding.* = .{ .texture = texture, .sampler = sampler };
    c.SDL_BindGPUFragmentSamplers(pass, 0, &bindings, @intCast(textures.len));
    c.SDL_PushGPUFragmentUniformData(commands, 0, uniforms.ptr, @intCast(uniforms.len));
    c.SDL_DrawGPUPrimitives(pass, 3, 1, 0, 0);
}

/// Makes a pipeline that draws the screen-wide triangle of `vertex` with `fragment` into a target
/// of `format`. Used by the screen's passes and by the mods' post effects (`gpu/effects.zig`).
pub fn screenPassPipeline(handle: *c.SDL_GPUDevice, vertex: *c.SDL_GPUShader, fragment: *c.SDL_GPUShader, format: c.SDL_GPUTextureFormat) sdl.Error!*c.SDL_GPUGraphicsPipeline {
    var colour = std.mem.zeroes(c.SDL_GPUColorTargetDescription);
    colour.format = format;
    var info = std.mem.zeroes(c.SDL_GPUGraphicsPipelineCreateInfo);
    info.vertex_shader = vertex;
    info.fragment_shader = fragment;
    info.primitive_type = c.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST;
    info.rasterizer_state.fill_mode = c.SDL_GPU_FILLMODE_FILL;
    info.rasterizer_state.cull_mode = c.SDL_GPU_CULLMODE_NONE;
    info.multisample_state.sample_count = c.SDL_GPU_SAMPLECOUNT_1;
    info.target_info = .{ .color_target_descriptions = &colour, .num_color_targets = 1 };
    return c.SDL_CreateGPUGraphicsPipeline(handle, &info) orelse fail("SDL_CreateGPUGraphicsPipeline");
}

pub fn shader(handle: *c.SDL_GPUDevice, spirv: bool, stage: c.SDL_GPUShaderStage, code: []const u8, samplers: u32, uniforms: u32) sdl.Error!*c.SDL_GPUShader {
    var info = std.mem.zeroes(c.SDL_GPUShaderCreateInfo);
    info.code_size = code.len;
    info.code = code.ptr;
    info.entrypoint = if (spirv) "main" else "main0";
    info.format = if (spirv) c.SDL_GPU_SHADERFORMAT_SPIRV else c.SDL_GPU_SHADERFORMAT_MSL;
    info.stage = stage;
    info.num_samplers = samplers;
    info.num_uniform_buffers = uniforms;
    return c.SDL_CreateGPUShader(handle, &info) orelse fail("SDL_CreateGPUShader");
}

/// Clears `texture` to black in a pass of its own: a swapchain texture the frame couldn't be put
/// on, which must still go to the window.
fn clearTexture(commands: *c.SDL_GPUCommandBuffer, texture: *c.SDL_GPUTexture) void {
    var colour = colourTarget(texture, c.SDL_GPU_LOADOP_CLEAR);
    colour.clear_color = .{ .r = 0, .g = 0, .b = 0, .a = 1 };
    const pass = c.SDL_BeginGPURenderPass(commands, &colour, 1, null) orelse return;
    c.SDL_EndGPURenderPass(pass);
}

/// Where the levels a frame sends up go in its transfer buffer: one after another, each from a
/// multiple of `alignment`. Vulkan takes a texture's data only from a multiple of its block size,
/// and SDL realigns uploads only on Direct3D 12, so a BC7 texture placed right after an RGBA mip
/// chain that ends in a 1x1 level would start 4 bytes off. `uploadTextures` sizes the buffer with
/// one and fills it with another, so that both lay the levels out alike.
const Packing = struct {
    /// Where the last level placed ends.
    end: usize = 0,

    /// The largest block of any format: BC3's, BC5's and BC7's.
    const alignment = 16;

    comptime {
        for (std.enums.values(srtexture.Level.Format)) |format| std.debug.assert(alignment % format.blockBytes() == 0);
    }

    /// Where a level of `len` bytes goes, after the levels placed before it.
    fn place(packing: *Packing, len: usize) usize {
        const at = std.mem.alignForward(usize, packing.end, alignment);
        packing.end = at + len;
        return at;
    }
};

test Packing {
    var packing: Packing = .{};
    // An RGBA texture of 4 by 4 and its levels: 64, 16 and 4 bytes, each from a multiple of 16.
    try std.testing.expectEqual(0, packing.place(64));
    try std.testing.expectEqual(64, packing.place(16));
    try std.testing.expectEqual(80, packing.place(4));
    // A BC7 texture after it starts at the next multiple of 16, not at 84.
    try std.testing.expectEqual(96, packing.place(16));
    try std.testing.expectEqual(112, packing.end);
}

/// Copies `levels`, a texture's every level, through `transfer`, mapped at `mapped`, where
/// `packing` places them, into layer `layer` of `texture`.
fn uploadLevels(copy: *c.SDL_GPUCopyPass, transfer: *c.SDL_GPUTransferBuffer, mapped: [*]u8, packing: *Packing, texture: *c.SDL_GPUTexture, layer: u16, levels: []const srtexture.Level) void {
    for (levels, 0..) |level, index| {
        // An image whose pixels were let go of isn't queued (`Gpu.slotOf`).
        std.debug.assert(level.holdsPixels());
        const at = packing.place(level.texels.len);
        @memcpy(mapped[at..][0..level.texels.len], level.texels);
        // A compressed level's rows are whole blocks, though the level may be smaller than one.
        const across: u32 = if (level.format.compressed()) @intCast(srtexture.Level.blocks(level.width) * srtexture.Level.block_side) else level.width;
        const down: u32 = if (level.format.compressed()) @intCast(srtexture.Level.blocks(level.height) * srtexture.Level.block_side) else level.height;
        c.SDL_UploadToGPUTexture(
            copy,
            &.{ .transfer_buffer = transfer, .offset = @intCast(at), .pixels_per_row = across, .rows_per_layer = down },
            &.{ .texture = texture, .mip_level = @intCast(index), .layer = layer, .w = level.width, .h = level.height, .d = 1 },
            false,
        );
    }
}

/// A white texel, which runs with no texture bind. Nothing writes to it.
var blank_texel: [4]u8 = @splat(0xFF);
const blank_levels = [1]srtexture.Level{.{ .width = 1, .height = 1, .texels = &blank_texel }};

test Shading {
    // The shadows in the low byte and the magnification in the next two bits, as the shader reads
    // them.
    var image: srtexture.Image = .{ .levels = &.{}, .magnify = .smooth };
    const smooth: u32 = @bitCast(Shading.of(.{ .texture = &image, .depth = undefined, .blend = null, .receives = .cockpit }, false));
    try std.testing.expectEqual(0x102, smooth);
    image.magnify = .edge_adaptive;
    const upscaled: u32 = @bitCast(Shading.of(.{ .texture = &image, .depth = undefined, .blend = null, .receives = .nothing }, false));
    try std.testing.expectEqual(0x200, upscaled);
    const plain: u32 = @bitCast(Shading.of(.{ .texture = null, .depth = undefined, .blend = null, .receives = .world }, false));
    try std.testing.expectEqual(0x001, plain);
    // A planet's soft terminator in the bit after.
    const planet: u32 = @bitCast(Shading.of(.{ .texture = null, .depth = undefined, .blend = null, .receives = .world, .soft_terminator = true }, false));
    try std.testing.expectEqual(0x401, planet);
    // A hologram in the bit after the two-channel normals.
    const hologram: u32 = @bitCast(Shading.of(.{ .texture = null, .depth = undefined, .blend = null, .receives = .nothing, .hologram = true }, false));
    try std.testing.expectEqual(0x4000, hologram);
    // A texture's normal map and material map in the two bits after, where materials are shaded.
    var texel: [4]u8 = @splat(0);
    var level = [1]srtexture.Level{.{ .width = 1, .height = 1, .texels = &texel }};
    var material: srtexture.Image = .{ .levels = &level, .maps = .{ .normal = &level, .orm = &level } };
    const state: device.State = .{ .texture = &material, .depth = undefined, .blend = null, .receives = .world };
    try std.testing.expectEqual(0x1801, @as(u32, @bitCast(Shading.of(state, true))));
    try std.testing.expectEqual(0x001, @as(u32, @bitCast(Shading.of(state, false))));
    material.maps.normal = null;
    try std.testing.expectEqual(0x1001, @as(u32, @bitCast(Shading.of(state, true))));
    // Its emissive map in the bit after the hologram.
    material.maps = .{ .emissive = &level };
    try std.testing.expectEqual(0x8001, @as(u32, @bitCast(Shading.of(state, true))));
    try std.testing.expectEqual(0x001, @as(u32, @bitCast(Shading.of(state, false))));
    // Not on a hologram.
    var shown = state;
    shown.hologram = true;
    try std.testing.expectEqual(0x4001, @as(u32, @bitCast(Shading.of(shown, true))));
    // A surface a mod's function makes see-through in the bit after the emissive map.
    shown.hologram = false;
    shown.see_through = true;
    try std.testing.expectEqual(0x10001, @as(u32, @bitCast(Shading.of(shown, false))));
    // How it keeps the light that mustn't bloom in the two bits after, and whether it multiplies
    // its colour by its alpha itself in the one after those.
    var held: Shading = .of(state, false);
    held.held_bloom = .added;
    held.premultiplies = true;
    try std.testing.expectEqual(0xC0001, @as(u32, @bitCast(held)));
    held.held_bloom = .replaced;
    held.premultiplies = false;
    try std.testing.expectEqual(0x20001, @as(u32, @bitCast(held)));
    // Whether it adds its light to what lies behind in linear light in the bit after.
    var added: Shading = .of(state, false);
    added.adds_linearly = true;
    try std.testing.expectEqual(0x100001, @as(u32, @bitCast(added)));
    // Whether it is a glow of the world's in the bit after that.
    var effect: Shading = .of(state, false);
    effect.effect = true;
    try std.testing.expectEqual(0x200001, @as(u32, @bitCast(effect)));
}

test "glows of the world" {
    const shot: device.State = .{ .texture = null, .depth = srd3d.depth(.world, .add), .blend = srd3d.factors(.add) };
    try std.testing.expect(Shading.isEffect(shot, .fan, false));
    try std.testing.expect(!Shading.isEffect(shot, .fan, true));
    // The stars, but not the sun and the flares, what doesn't add, or the cockpit's glass.
    var other = shot;
    other.depth = srd3d.depth(.background, .add);
    try std.testing.expect(Shading.isEffect(other, .points, false));
    try std.testing.expect(!Shading.isEffect(other, .fan, false));
    other = shot;
    other.blend = null;
    try std.testing.expect(!Shading.isEffect(other, .fan, false));
    other = shot;
    other.receives = .cockpit;
    try std.testing.expect(!Shading.isEffect(other, .fan, false));
}

test depthKey {
    // The depth that is read back keeps a run's topology and depth test, and nothing of how it is
    // shaded, so that runs that differ only in that share a pipeline.
    const run: PipelineKey = .{ .topology = .triangles, .depth = .{ .testing = true, .writing = true }, .blend = srd3d.factors(.add), .variant = 3, .held_bloom = .added };
    const key = depthKey(run);
    try std.testing.expectEqual(Into.depth, key.into);
    try std.testing.expectEqual(run.topology, key.topology);
    try std.testing.expectEqual(run.depth, key.depth);
    try std.testing.expectEqual(null, key.blend);
    try std.testing.expectEqual(0, key.variant);
    try std.testing.expectEqual(HeldBloom.left, key.held_bloom);
    const plain: PipelineKey = .{ .topology = .triangles, .depth = run.depth, .blend = null };
    try std.testing.expectEqual(key, depthKey(plain));
}

test "the device's shader reads each field of the shading where Shading puts it" {
    // Each field but the unused bits is a mask in the shader, named `shade` and the field's words,
    // as `shadeSoftTerminator` for `soft_terminator`.
    const source = programs.Name.device.source();
    const fields = @typeInfo(Shading).@"struct";
    inline for (fields.field_names, fields.field_types) |field, Field| {
        if (comptime std.mem.eql(u8, field, "_unused")) continue;
        const name = comptime name: {
            var camel: []const u8 = "shade";
            var words = std.mem.splitScalar(u8, field, '_');
            while (words.next()) |word| camel = camel ++ .{std.ascii.toUpper(word[0])} ++ word[1..];
            break :name camel;
        };
        const declared = "const uint " ++ name ++ " = 0x";
        const at = std.mem.find(u8, source, declared) orelse {
            std.debug.print("device.glsl doesn't name {s}\n", .{name});
            return error.TestUnexpectedResult;
        };
        const digits = source[at + declared.len ..];
        const mask = try std.fmt.parseInt(u32, digits[0 .. std.mem.findScalar(u8, digits, 'u') orelse digits.len], 16);
        const bits: u32 = (1 << @bitSizeOf(Field)) - 1;
        try std.testing.expectEqual(bits << @bitOffsetOf(Shading, field), mask);
    }
}

test HeldBloom {
    // A solid draw into the scene replaces the light held back, and a mod's surface function added
    // over it adds to it.
    try std.testing.expectEqual(.replaced, HeldBloom.of(.scene, null, 0));
    try std.testing.expectEqual(.replaced, HeldBloom.of(.scene, null, 5));
    try std.testing.expectEqual(.added, HeldBloom.of(.scene, srd3d.factors(.add_alpha), 5));
    try std.testing.expectEqual(.added, HeldBloom.of(.scene, srd3d.factors(.add), 5));
    // OpenReliant's own glows hold nothing back, and what blends by its alpha needs its alpha.
    try std.testing.expectEqual(.left, HeldBloom.of(.scene, srd3d.factors(.add), 0));
    try std.testing.expectEqual(.left, HeldBloom.of(.scene, srd3d.factors(.alpha), 5));
    // What lies behind keeps it as the scene does. Nothing blooms past the scene.
    try std.testing.expectEqual(.replaced, HeldBloom.of(.behind, null, 0));
    try std.testing.expectEqual(.added, HeldBloom.of(.behind, srd3d.factors(.add_alpha), 5));
    try std.testing.expectEqual(.left, HeldBloom.of(.finished, null, 5));
    try std.testing.expectEqual(.left, HeldBloom.of(.reflections, null, 0));
}

test behindKey {
    // A world run's states into what lies behind, which has no depth buffer.
    const world: PipelineKey = .{ .topology = .triangles, .depth = srd3d.depth(.world, .add_alpha), .blend = srd3d.factors(.add_alpha), .variant = 3, .held_bloom = .added };
    const behind = behindKey(world);
    try std.testing.expectEqual(Into.behind, behind.into);
    try std.testing.expectEqual(srd3d.Depth{ .testing = false, .writing = false }, behind.depth);
    try std.testing.expectEqual(world.blend, behind.blend);
    try std.testing.expectEqual(world.variant, behind.variant);
    try std.testing.expectEqual(world.held_bloom, behind.held_bloom);
}

test hasAlpha {
    try std.testing.expect(hasAlpha(c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT));
    try std.testing.expect(hasAlpha(c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM));
    try std.testing.expect(!hasAlpha(c.SDL_GPU_TEXTUREFORMAT_R11G11B10_UFLOAT));
    try std.testing.expect(!hasAlpha(c.SDL_GPU_TEXTUREFORMAT_B5G6R5_UNORM));
}

test appendList {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(u32) = .empty;
    defer list.deinit(gpa);
    // A strip of five and a fan of four as triangles, numbered on from their bases.
    try appendList(gpa, &list, .strip, 10, 5, null);
    try std.testing.expectEqualSlices(u32, &.{ 10, 11, 12, 11, 12, 13, 12, 13, 14 }, list.items);
    list.clearRetainingCapacity();
    try appendList(gpa, &list, .fan, 0, 4, null);
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 0, 2, 3 }, list.items);
    // Picked by indices, and nothing from a strip too short to make a triangle.
    list.clearRetainingCapacity();
    try appendList(gpa, &list, .triangles, 4, 3, &.{ 2, 0, 1 });
    try appendList(gpa, &list, .strip, 0, 2, null);
    try std.testing.expectEqualSlices(u32, &.{ 6, 4, 5 }, list.items);
}

test "Gpu.ScreenUniforms.of" {
    // The pass as the shader's `int(frame.settings.x)` reads it, then the texel and the level.
    const across = Gpu.ScreenUniforms.of(.blur, .{ 0.25, 0 }, 0, @splat(0));
    try std.testing.expectEqual([4]f32{ 1, 0.25, 0, 0 }, across.settings);
    const last = Gpu.ScreenUniforms.of(.finish, .{ 0, 0 }, 0.5, .{ 1, 1, 0, 0 });
    try std.testing.expectEqual([4]f32{ 2, 0, 0, 0.5 }, last.settings);
    try std.testing.expectEqual([4]f32{ 1, 1, 0, 0 }, last.finish);
    try std.testing.expectEqual(0, Gpu.ScreenUniforms.of(.bright, .{ 0, 0 }, 1, @splat(0)).settings[0]);
    // The shader takes 5 for a screenshot of an HDR frame.
    try std.testing.expectEqual(5, Gpu.ScreenUniforms.of(.screenshot, .{ 0, 0 }, 0, @splat(0)).settings[0]);
}

test join {
    const flat: PipelineKey = .{ .topology = .triangles, .depth = .{ .testing = true, .writing = true }, .blend = null };
    const added: PipelineKey = .{ .topology = .triangles, .depth = .{ .testing = true, .writing = false }, .blend = srd3d.factors(.add) };
    var last: Run = .{ .key = flat, .array = null, .first = 0, .count = 3 };
    // An untextured run takes on the next one's array; the same array joins, another does not.
    try std.testing.expect(join(&last, .{ .key = flat, .array = 2, .first = 3, .count = 6 }));
    try std.testing.expectEqual(9, last.count);
    try std.testing.expectEqual(2, last.array.?);
    try std.testing.expect(join(&last, .{ .key = flat, .array = null, .first = 9, .count = 3 }));
    try std.testing.expect(!join(&last, .{ .key = flat, .array = 1, .first = 12, .count = 3 }));
    // Other render states do not join, nor another face of the reflections, nor a run that adds
    // its light linearly.
    try std.testing.expect(!join(&last, .{ .key = added, .array = 2, .first = 12, .count = 3 }));
    try std.testing.expect(!join(&last, .{ .key = flat, .face = 4, .array = 2, .first = 12, .count = 3 }));
    try std.testing.expect(!join(&last, .{ .key = flat, .adds_linearly = true, .array = 2, .first = 12, .count = 3 }));
    try std.testing.expectEqual(12, last.count);
}

test prepared {
    // The scene's ten sets of states in three topologies, and the five that test no depth again
    // over the finished frame, into the reflections and into what lies behind.
    try std.testing.expectEqual(75, prepared.len);
    for (prepared, 0..) |key, index| {
        // The finished frame, the reflections and what lies behind have no depth to test.
        try std.testing.expect(key.into == .scene or !key.depth.testing);
        for (prepared[index + 1 ..]) |other| try std.testing.expect(!std.meta.eql(key, other));
    }
    // Among them, a blended effect's in the world, the display's over the finished frame, a solid
    // model's in the reflections, and the sun's glow's into what lies behind.
    const effect: PipelineKey = .{ .topology = .triangles, .depth = srd3d.depth(.world, .premultiplied), .blend = srd3d.factors(.premultiplied) };
    const display: PipelineKey = .{ .topology = .triangles, .depth = srd3d.depth(.overlay, .alpha), .blend = srd3d.factors(.alpha), .into = .finished };
    const reflected: PipelineKey = .{ .topology = .triangles, .depth = srd3d.depth(.background, .off), .blend = null, .into = .reflections };
    const glow: PipelineKey = .{ .topology = .triangles, .depth = srd3d.depth(.background, .add_alpha), .blend = srd3d.factors(.add_alpha), .into = .behind };
    for ([_]PipelineKey{ effect, display, reflected, glow }) |wanted| {
        const found = for (prepared) |key| {
            if (std.meta.eql(key, wanted)) break true;
        } else false;
        try std.testing.expect(found);
    }
}

test "Lighting.take" {
    var lighting: Lighting = .{};
    const list = [_]device.Light{
        .{ .mask = 0x08, .kind = .{ .directional = .{ .toward = .{ 0, 0, -0.5 }, .colour = .{ 1, 0.9, 0.8 } } } },
        .{ .mask = 0x01, .kind = .{ .point = .{ .position = .{ 3, 4, 50 }, .reach = 200, .colour = .{ 0.25, 0.25, 0.5 }, .intensity = 2 } } },
    };
    try std.testing.expectEqual(2, lighting.take(&list, false));
    try std.testing.expectEqual(2, lighting.count[0]);
    try std.testing.expectEqual(Lighting.Light{ .colour = .{ 1, 0.9, 0.8, 0 }, .vector = .{ 0, 0, -0.5, 0 }, .mask = 0x08, .kind = .directional }, lighting.lights[0]);
    try std.testing.expectEqual(Lighting.Light{ .colour = .{ 0.5, 0.5, 1, 0 }, .vector = .{ 3, 4, 50, 200 }, .mask = 0x01, .kind = .point }, lighting.lights[1]);
    // Past the shader's room it takes the first, and the driver lights the vertices with the rest.
    const many: [max_lights + 1]device.Light = @splat(list[0]);
    try std.testing.expectEqual(max_lights, lighting.take(&many, false));
    try std.testing.expectEqual(max_lights, lighting.count[0]);
}

test {
    std.testing.refAllDecls(@This());
}

test "Lighting.take in linear light" {
    var lighting: Lighting = .{};
    const list = [_]device.Light{
        .{ .mask = 0x01, .kind = .{ .directional = .{ .toward = .{ 0, 0, -1 }, .colour = .{ 1, 0.5, 0 } } }, .shadowed = true },
        .{ .mask = 0x02, .kind = .{ .point = .{ .position = @splat(0), .reach = 10, .colour = .{ 0.5, 0.5, 0.5 }, .intensity = 2 } } },
    };
    try std.testing.expectEqual(2, lighting.take(&list, true));
    // Each colour decoded, and a point light's intensity applied after: the light, not the
    // encoding, doubled.
    try std.testing.expectApproxEqAbs(srgb.decoded(0.5), lighting.lights[0].colour[1], 1e-6);
    try std.testing.expectApproxEqAbs(2 * srgb.decoded(0.5), lighting.lights[1].colour[0], 1e-6);
    try std.testing.expectEqual(1, lighting.lights[0].shadowed);
}

test "a texture handed back goes to the next texture of its shape, from the next frame on" {
    const gpa = std.testing.allocator;
    var gpu: Gpu = undefined;
    gpu.gpa = gpa;
    gpu.arrays = .empty;
    gpu.uploads = .empty;
    gpu.released = .empty;
    gpu.closed = false;
    defer {
        for (gpu.arrays.items) |*array| array.free.deinit(gpa);
        gpu.arrays.deinit(gpa);
        gpu.uploads.deinit(gpa);
        gpu.released.deinit(gpa);
    }
    const shape: Shape = .{ .width = 1, .height = 1, .levels = 1 };
    try gpu.arrays.append(gpa, .{ .shape = shape, .texture = undefined, .capacity = 4, .count = 2 });
    var levels = blank_levels;
    var image: srtexture.Image = .{ .levels = &levels };
    const slot: Slot = .{ .array = 0, .layer = 1 };
    image.texture = .{ .handle = slot.asHandle(), .holder = gpu.holder() };
    try gpu.uploads.append(gpa, .{ .levels = &levels, .slot = slot, .image = &image });
    try gpu.uploads.append(gpa, .{ .levels = &levels, .slot = .{ .array = 0, .layer = 0 } });

    // Handed back, its pixels no longer go up, and the frame may still draw from its layer.
    image.releaseTexture();
    try std.testing.expectEqual(1, gpu.uploads.items.len);
    try std.testing.expectEqual(null, Slot.of(image));
    try std.testing.expectEqual(null, gpu.reused(shape));
    // As the next frame begins, the layer goes to the next texture of the shape, once.
    gpu.freeReleased();
    try std.testing.expectEqual(null, gpu.reused(.{ .width = 2, .height = 2, .levels = 1 }));
    try std.testing.expectEqual(slot, gpu.reused(shape).?);
    try std.testing.expectEqual(null, gpu.reused(shape));
    // After `deinit`, a texture handed back is ignored.
    image.texture = .{ .handle = slot.asHandle(), .holder = gpu.holder() };
    gpu.closed = true;
    image.releaseTexture();
    try std.testing.expectEqual(0, gpu.released.items.len);
}

test "uploads are done, and their images held, only once their frame has gone to the GPU" {
    const gpa = std.testing.allocator;
    var gpu: Gpu = undefined;
    gpu.gpa = gpa;
    gpu.uploads = .empty;
    gpu.sending = 0;
    defer gpu.uploads.deinit(gpa);
    var levels = blank_levels;
    var first: srtexture.Image = .{ .levels = &levels };
    var second: srtexture.Image = .{ .levels = &levels };
    try gpu.queue(.{ .levels = &levels, .slot = .{ .array = 0, .layer = 0 }, .image = &first });
    try gpu.queue(.{ .levels = &levels, .slot = .{ .array = 0, .layer = 1 }, .image = &second });

    // A frame whose copies weren't recorded leaves every upload waiting, and no image held.
    gpu.sent();
    try std.testing.expectEqual(2, gpu.uploads.items.len);
    try std.testing.expect(!first.held and !second.held);
    // A frame that copied the first up: once it has gone, the first is held and done, and the
    // second still waits.
    gpu.sending = 1;
    gpu.sent();
    try std.testing.expect(first.held and !second.held);
    try std.testing.expectEqual(1, gpu.uploads.items.len);
    try std.testing.expectEqual(&second, gpu.uploads.items[0].image.?);
    try std.testing.expectEqual(0, gpu.sending);

    // A texture that changes again while its upload waits waits once, as it stands now.
    var changed = blank_levels;
    try gpu.queue(.{ .levels = &changed, .slot = .{ .array = 0, .layer = 1 }, .image = &second });
    try std.testing.expectEqual(1, gpu.uploads.items.len);
    try std.testing.expectEqual(@as([*]const srtexture.Level, &changed), gpu.uploads.items[0].levels.ptr);
}

test "an image whose pixels were let go of isn't sent up again" {
    const gpa = std.testing.allocator;
    var gpu: Gpu = undefined;
    gpu.gpa = gpa;
    gpu.uploads = .empty;
    gpu.warned_released = false;
    defer gpu.uploads.deinit(gpa);
    // An image the GPU took, whose pixels were then let go of, marked changed: it keeps its
    // texture, and nothing goes up.
    var released = [1]srtexture.Level{.{ .width = 4, .height = 4, .texels = &.{} }};
    var image: srtexture.Image = .{ .levels = &released, .changed = true };
    const slot: Slot = .{ .array = 0, .layer = 2 };
    image.texture = .{ .handle = slot.asHandle(), .holder = gpu.holder() };
    try std.testing.expectEqual(slot, (try gpu.slotOf(&image)).?);
    try std.testing.expectEqual(0, gpu.uploads.items.len);
    try std.testing.expect(!image.changed and gpu.warned_released);
    // With its texture handed back, it draws without one.
    image.texture = null;
    try std.testing.expectEqual(null, try gpu.slotOf(&image));
    try std.testing.expectEqual(0, gpu.uploads.items.len);
}

test grownCapacity {
    const small: Shape = .{ .width = 256, .height = 256, .levels = 9 };
    try std.testing.expectEqual(32, grownCapacity(small, 17));
    try std.testing.expectEqual(16, grownCapacity(small, 16));
    try std.testing.expectEqual(max_layers, grownCapacity(small, max_layers));
    // A large texture's array stops at what `array_bytes` hold.
    const large: Shape = .{ .width = 4096, .height = 4096, .levels = 13, .format = .bc7 };
    try std.testing.expectEqual(8, grownCapacity(large, 5));
    try std.testing.expectEqual(16, grownCapacity(large, 16));
}

test Slot {
    var levels = blank_levels;
    const image: srtexture.Image = .{ .levels = &levels };
    // An image never drawn lies nowhere.
    try std.testing.expectEqual(null, Slot.of(image));
    // A slot comes back from its handle, the first layer of the first array too.
    for ([_]Slot{ .{ .array = 0, .layer = 0 }, .{ .array = 3, .layer = 200 } }) |slot| {
        try std.testing.expectEqual(slot, Slot.ofHandle(slot.asHandle()));
    }
}
