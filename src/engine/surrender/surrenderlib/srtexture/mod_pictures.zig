//! OpenReliant's: the pictures that mods give in place of the texture cache's images
//! (`Table.files`), with their material maps, made into images ready for the device
//! ([#503](https://github.com/OpenReliant/openreliant/issues/503)).
//!
//! - A picture or a map is read from the first file of its name the mods give: `<name>.ktx2`,
//!   `<name>.dds` or `<name>.png` (`containers`). A map is `<name>_normal`, `<name>_orm`, the
//!   occlusion, roughness and metallic maps alone, packed into one as glTF packs them, or
//!   `<name>_emissive`.
//! - The loadout's green and red copies of a picture keep its normal and material maps, but not
//!   its emissive map, whose own colours would show through the copy's.
//! - Its files are read one after another, then decoded and mipmapped each on a thread of its own.
//!   A model's pictures are decoded together, as many at once as there are cores
//!   (`srtexture.Table.prefetch`, [#692](https://github.com/OpenReliant/openreliant/issues/692)):
//!   loading runs in stages for it (`start`, `Loading.decode`, `Loading.finish`).
//!   A 16-bit PNG normal map is read and mipmapped at 16 bits
//!   ([#688](https://github.com/OpenReliant/openreliant/issues/688)).
//! - A normal map keeps its x and y alone: in BC5 where the picture is compressed, at 16 bits
//!   otherwise. The length of its mean moves into the material map's alpha.
//! - For a device that takes compressed textures (`Compressor`), the picture is compressed:
//!   colours, material maps and emissive maps in BC7, normal maps in BC5, a 16-bit one from its
//!   16 bits. What it compressed is kept between runs, keyed by the files and the texture detail,
//!   so that a picture is compressed once.
//! - A picture compressed already, in a DDS or KTX2 file, draws as it is where the device takes its
//!   format, and is left out otherwise, as is a map whose format doesn't go with its picture's. A
//!   KTX2 file's levels supercompressed with Zstandard are inflated as the file is read.
//!
//! **Improvement:** the original reads the cache's images alone.

const std = @import("std");
const Allocator = std.mem.Allocator;
const XxHash3 = std.hash.XxHash3;

const png = @import("../../../../formats/png.zig");
const dds = @import("../../../../formats/dds.zig");
const ktx2 = @import("../../../../formats/ktx2.zig");
const texels = @import("../../../../formats/texels.zig");
const srtexture = @import("../srtexture.zig");
const Thread = @import("../../../thread.zig").Thread;
const Level = srtexture.Level;
const Image = srtexture.Image;
const MapFile = srtexture.MapFile;
const Compressor = srtexture.Compressor;
const Content = srtexture.Content;
const Copy = srtexture.Copy;

const log = std.log.scoped(.textures);

/// The kinds of file a picture can come in, in the order they are looked for.
pub const Container = enum {
    ktx2,
    dds,
    png,

    pub fn extension(container: Container) []const u8 {
        return switch (container) {
            .ktx2 => ktx2.extension,
            .dds => dds.extension,
            .png => png.extension,
        };
    }

    /// The kind of file with its levels as they are that it is; null for a PNG file, which holds
    /// one picture to decode.
    fn levelFile(container: Container) ?LevelFile {
        return switch (container) {
            inline .ktx2, .dds => |tag| @field(LevelFile, @tagName(tag)),
            .png => null,
        };
    }
};

/// A file that holds a picture's levels as they are, compressed or not.
const LevelFile = enum {
    ktx2,
    dds,

    /// The picture `bytes` hold, its levels kept in `buffer`.
    fn read(kind: LevelFile, bytes: []const u8, buffer: *[texels.max_levels][]const u8) (dds.Error || ktx2.Error)!texels.Contained {
        return switch (kind) {
            .ktx2 => ktx2.read(bytes, buffer),
            .dds => dds.read(bytes, buffer),
        };
    }
};

pub const containers = std.enums.values(Container);

/// What changes the key of what the compressor keeps: change it when what `load` makes of the
/// same files changes.
const kept_version: u32 = 4;

/// A file of a picture, read: its kind, its name and its bytes, owned.
const File = struct {
    container: Container,
    name: []u8,
    bytes: []u8,

    fn deinit(file: File, gpa: Allocator) void {
        gpa.free(file.name);
        gpa.free(file.bytes);
    }
};

/// The files of a picture: its own, and each of its maps'.
const Read = struct {
    picture: ?File = null,
    maps: std.EnumArray(MapFile, ?File) = .initFill(null),

    fn deinit(read: *Read, gpa: Allocator) void {
        if (read.picture) |file| file.deinit(gpa);
        for (std.enums.values(MapFile)) |map| if (read.maps.get(map)) |file| file.deinit(gpa);
    }

    /// Reads the files `files` give the picture `name` and its maps.
    fn fill(read: *Read, gpa: Allocator, files: srtexture.Files, name: []const u8) Allocator.Error!void {
        read.picture = try first(gpa, files, name, "") orelse return;
        for (std.enums.values(MapFile)) |map| read.maps.set(map, try first(gpa, files, name, map.suffix()));
    }

    /// The key of what these files make at the longest side `longest`, or of their `copy`.
    fn key(read: *const Read, longest: u32, copy: ?Copy) Compressor.Key {
        var hash: XxHash3 = .init(0);
        hash.update(std.mem.asBytes(&kept_version));
        hash.update(std.mem.asBytes(&longest));
        if (copy) |made| hash.update(&[_]u8{made.letter()});
        const files = [_]?File{read.picture} ++ read.maps.values;
        for (files, 0..) |found, role| {
            const file = found orelse continue;
            hash.update(std.mem.asBytes(&@as(u32, @intCast(role))));
            hash.update(std.mem.asBytes(&@backingInt(file.container)));
            hash.update(std.mem.asBytes(&@as(u64, file.bytes.len)));
            hash.update(file.bytes);
        }
        return hash.final();
    }
};

/// The first file the files give as `name` and `suffix`, in the order of `containers`.
fn first(gpa: Allocator, files: srtexture.Files, name: []const u8, suffix: []const u8) Allocator.Error!?File {
    for (containers) |container| {
        const file_name = try gpa.print("{s}{s}{s}", .{ name, suffix, container.extension() });
        const bytes = files.read(gpa, file_name) catch |err| {
            gpa.free(file_name);
            return err;
        } orelse {
            gpa.free(file_name);
            continue;
        };
        const usable = inflatedKtx2(gpa, container, file_name, bytes) catch |err| {
            gpa.free(file_name);
            return err;
        };
        return .{ .container = container, .name = file_name, .bytes = usable };
    }
    return null;
}

/// `bytes`, the file `name` of `container`, with a KTX2 file's Zstandard supercompression taken out
/// (`ktx2.inflated`), the file it was let go. A file that can't be inflated stays as it is, for
/// reading it to say why.
fn inflatedKtx2(gpa: Allocator, container: Container, name: []const u8, bytes: []u8) Allocator.Error![]u8 {
    if (container != .ktx2) return bytes;
    const made = ktx2.inflated(gpa, bytes) catch |err| switch (err) {
        error.OutOfMemory => |e| {
            gpa.free(bytes);
            return e;
        },
        error.NotAKtx2, error.Corrupt, error.Unsupported => {
            log.warn("{s} can't be inflated: {s}", .{ name, @errorName(err) });
            return bytes;
        },
    } orelse return bytes;
    gpa.free(bytes);
    return made;
}

/// The picture the files give for the texture `name`, with its maps, ready for the device; null
/// where they give none, or it can't be used, which the log says. `longest` is the longest side
/// it keeps; `compressor` compresses it, where the device takes compressed textures. With `copy`,
/// it is that copy of the picture (`copies`), kept by the compressor under the copy's own name.
pub fn load(gpa: Allocator, files: srtexture.Files, name: []const u8, longest: u32, compressor: ?Compressor, copy: ?Copy) Allocator.Error!?Image {
    return loadWithin(gpa, files, name, longest, compressor, copy, null);
}

/// `load`, the picture taking `room` bytes at most where it can (`sideFor`); null for any size.
pub fn loadWithin(gpa: Allocator, files: srtexture.Files, name: []const u8, longest: u32, compressor: ?Compressor, copy: ?Copy, room: ?u64) Allocator.Error!?Image {
    var started = try start(gpa, files, name, longest, compressor, copy, room);
    switch (started) {
        .none => return null,
        .kept => |kept| return kept,
        .loading => |*loading| {
            defer loading.deinit();
            loading.decode();
            return loading.finish();
        },
    }
}

/// The longest side a picture keeps where the memory for the mods' pictures is spent: the
/// original's limit at its HIGH texture detail (`xtrabits.TextureDetail.medium`).
pub const scarce_side = 256;

/// About how many bytes a picture of `size` takes with its mipmaps, drawn with its longest side
/// `side` at most, in `planes` planes: the picture and each of its maps. Compressed, a plane
/// takes a byte a pixel, in BC7 as in BC5; uncompressed, four.
pub fn cost(size: [2]u32, planes: u32, compressed: bool, side: u32) u64 {
    const longer = @max(size[0], size[1], 1);
    const kept = @min(side, longer);
    const width = @max(@as(u64, size[0]) * kept / longer, 1);
    const height = @max(@as(u64, size[1]) * kept / longer, 1);
    const per_pixel: u64 = if (compressed) 1 else 4;
    // A picture's mipmaps add a third to its finest level.
    return width * height * per_pixel * planes * 4 / 3;
}

/// The longest side a picture of `size` in `planes` planes keeps, `longest` at most, so as to
/// take `room` bytes at most: halved until it fits, down to `scarce_side`. A picture that loses
/// its finest level takes a quarter of the memory.
pub fn sideFor(size: [2]u32, planes: u32, compressed: bool, longest: u32, room: u64) u32 {
    var side = @min(longest, @max(size[0], size[1]));
    while (side > scarce_side and cost(size, planes, compressed, side) > room) side = @max(side / 2, scarce_side);
    return side;
}

test sideFor {
    const size: [2]u32 = .{ 4096, 4096 };
    // A 4096 by 4096 picture with two maps, compressed, takes about 67 MB.
    try std.testing.expectEqual(67_108_864, cost(size, 3, true, 4096));
    try std.testing.expectEqual(268_435_456, cost(size, 3, false, 4096));
    // With room for it, it keeps every pixel, or the texture detail's limit.
    try std.testing.expectEqual(4096, sideFor(size, 3, true, 8192, 100_000_000));
    try std.testing.expectEqual(1024, sideFor(size, 3, true, 1024, 100_000_000));
    // Short of room, it loses levels until it fits, each a quarter of the last.
    try std.testing.expectEqual(2048, sideFor(size, 3, true, 8192, 60_000_000));
    try std.testing.expectEqual(1024, sideFor(size, 3, true, 8192, 5_000_000));
    // With none, it keeps what the original's HIGH did, never less.
    try std.testing.expectEqual(scarce_side, sideFor(size, 3, true, 8192, 0));
    try std.testing.expectEqual(128, sideFor(.{ 128, 64 }, 1, false, 8192, 0));
    // A picture that isn't square is sized by its longer side.
    try std.testing.expectEqual(4096, sideFor(.{ 8192, 4096 }, 1, true, 8192, 12_000_000));
}

/// How a picture's loading starts (`start`).
pub const Started = union(enum) {
    /// The files give no picture of the name.
    none,
    /// The compressor kept it from an earlier run.
    kept: Image,
    /// Its files are read, to be decoded and finished.
    loading: Loading,
};

/// Starts loading the picture `name` as `load` loads it: reads its files, and takes it from the
/// compressor where it kept it. What's left, decoding the files, can then run on a thread of its
/// own (`Loading.decode`), beside other pictures', as `srtexture.Table.prefetch` runs it.
///
/// With `room`, the picture keeps fewer of its finest levels where it would take more bytes than
/// that (`sideFor`), which the log says.
pub fn start(gpa: Allocator, files: srtexture.Files, name: []const u8, longest: u32, compressor: ?Compressor, copy: ?Copy, room: ?u64) Allocator.Error!Started {
    var loading: Loading = .{ .gpa = gpa, .longest = longest, .compressor = compressor, .copy = copy };
    errdefer loading.deinit();
    try loading.read.fill(gpa, files, name);
    if (loading.read.picture == null) {
        loading.deinit();
        return .none;
    }
    // The side it is drawn at where memory is short, which is less than it would keep otherwise.
    var smaller: ?u32 = null;
    if (sizeOf(loading.read.picture.?)) |size| {
        var planes: u32 = 1;
        for (loading.read.maps.values) |map| planes += @intFromBool(map != null);
        const compressed = compressor != null;
        if (room) |bytes| {
            const fitted = sideFor(size, planes, compressed, longest, bytes);
            // A picture that fits loads as it always did, under the key it always had, so that
            // what the compressor kept of it before still serves.
            if (fitted < @min(longest, @max(size[0], size[1]))) {
                log.info("{s} keeps {d} of its {d} pixels: the computer has no more memory free for it", .{ name, fitted, @max(size[0], size[1]) });
                loading.longest = fitted;
                smaller = fitted;
            }
        }
        loading.estimate = cost(size, planes, compressed, loading.longest);
    }
    loading.key = loading.read.key(loading.longest, copy);
    loading.kept_name = try keptName(gpa, name, copy, smaller);
    if (compressor) |held| if (try held.load(gpa, loading.kept_name, &loading.key)) |kept| {
        loading.deinit();
        return .{ .kept = kept };
    };
    return .{ .loading = loading };
}

/// The name the compressor keeps a picture under: its own, after its copy's letter, and for one
/// drawn smaller for lack of memory, with that side. Each size then has a file of its own, so
/// that a picture drawn full size in one run and smaller in the next is compressed once at each
/// size, rather than again every time the size changes.
fn keptName(gpa: Allocator, name: []const u8, copy: ?Copy, smaller: ?u32) Allocator.Error![]u8 {
    var buffer: [16]u8 = undefined;
    const side = if (smaller) |pixels| std.fmt.bufPrint(&buffer, "@{d}", .{pixels}) catch unreachable else "";
    return if (copy) |made| gpa.print("{c}{s}{s}", .{ made.letter(), name, side }) else gpa.print("{s}{s}", .{ name, side });
}

test keptName {
    const gpa = std.testing.allocator;
    const plain = try keptName(gpa, "hull", null, null);
    defer gpa.free(plain);
    try std.testing.expectEqualStrings("hull", plain);
    const green = try keptName(gpa, "hull", .green, null);
    defer gpa.free(green);
    try std.testing.expectEqualStrings("ghull", green);
    const half = try keptName(gpa, "hull", .green, 2048);
    defer gpa.free(half);
    try std.testing.expectEqualStrings("ghull@2048", half);
}

/// A picture whose files are read (`start`): `decode` decodes them, on any thread, and `finish`
/// makes the image ready for the device, on the thread that started it.
pub const Loading = struct {
    gpa: Allocator,
    longest: u32,
    compressor: ?Compressor,
    copy: ?Copy,
    read: Read = .{},
    /// The key and the name the compressor keeps it under.
    key: Compressor.Key = 0,
    kept_name: []u8 = &.{},
    /// What `decode` made: the image, null where the files can't be read, or the error.
    decoded: Allocator.Error!?Image = null,
    /// About how many bytes the picture will take, with its maps (`cost`).
    estimate: u64 = 0,

    pub fn deinit(loading: *Loading) void {
        const gpa = loading.gpa;
        loading.read.deinit(gpa);
        gpa.free(loading.kept_name);
        if (loading.decoded) |found| {
            if (found) |image| image.deinit(gpa);
        } else |_| {}
        loading.decoded = null;
    }

    /// Decodes the picture's files (`decodeAll`), which touches nothing but the loading itself.
    pub fn decode(loading: *Loading) void {
        loading.decoded = decodeAll(loading.gpa, &loading.read, loading.longest);
    }

    /// The decoded picture made ready for the device: made its `copy`, made to fit the device and
    /// kept by the compressor (`conform`). Null where it can't be used, which the log says.
    pub fn finish(loading: *Loading) Allocator.Error!?Image {
        const gpa = loading.gpa;
        var made = try loading.decoded orelse return null;
        loading.decoded = null;
        errdefer made.deinit(gpa);
        if (loading.copy) |wanted| {
            if (made.levels[0].format != .rgba8) {
                log.info("no {t} copy of {s} is made: it is compressed already", .{ wanted, loading.read.picture.?.name });
                made.deinit(gpa);
                return null;
            }
            wanted.tint(made.levels);
            if (made.maps.emissive) |levels| freeLevels(gpa, levels);
            made.maps.emissive = null;
        }
        const compressed = try conform(gpa, &made, &loading.read, loading.compressor) orelse {
            made.deinit(gpa);
            return null;
        };
        if (compressed) if (loading.compressor) |held| held.store(loading.kept_name, &loading.key, made);
        return made;
    }
};

/// The picture's files decoded, each on a thread of its own: the picture and its maps, a map of
/// another size than the picture's left out, which the log says.
fn decodeAll(gpa: Allocator, read: *const Read, longest: u32) Allocator.Error!?Image {
    const size = sizeOf(read.picture.?);
    var tasks = [_]Task{
        .{ .read = read, .role = .picture, .longest = longest, .gpa = gpa },
        .{ .read = read, .role = .normal, .longest = longest, .gpa = gpa },
        .{ .read = read, .role = .orm, .longest = longest, .gpa = gpa, .size = size },
        .{ .read = read, .role = .emissive, .longest = longest, .gpa = gpa },
    };
    var threads: [tasks.len]?Thread = @splat(null);
    for (tasks[1..], threads[1..]) |*task, *thread| {
        if (!task.wanted()) continue;
        thread.* = Thread.spawn(.{}, Task.run, .{task}) catch blk: {
            task.run();
            break :blk null;
        };
    }
    tasks[0].run();
    for (threads) |thread| if (thread) |started| started.join();
    var failed = false;
    for (tasks) |task| failed = failed or task.failed;
    const picture = tasks[0].made;
    var made: Image = .{ .levels = picture orelse &.{} };
    made.maps = .{ .normal = tasks[1].made, .orm = tasks[2].made, .emissive = tasks[3].made };
    if (failed or picture == null) {
        made.deinit(gpa);
        return if (failed) error.OutOfMemory else null;
    }
    errdefer made.deinit(gpa);
    // Each map has as many levels as the picture, of the same sizes, as the device draws them
    // into the picture's levels. A map of another size, or with fewer levels, is left out; one
    // with more keeps the picture's.
    inline for (@typeInfo(Image.Maps).@"struct".field_names) |name| {
        if (@field(made.maps, name)) |levels| fit: {
            const map = @field(MapFile, name);
            const file = read.picture.?.name;
            if (levels[0].width != made.width() or levels[0].height != made.height()) {
                log.warn("the {s} of {s} is left out: it is {d}x{d} and its picture {d}x{d}", .{ map.label(), file, levels[0].width, levels[0].height, made.width(), made.height() });
            } else if (levels.len < made.levels.len) {
                log.warn("the {s} of {s} is left out: it has {d} mipmap levels and its picture {d}", .{ map.label(), file, levels.len, made.levels.len });
            } else {
                if (levels.len > made.levels.len) @field(made.maps, name) = try firstLevels(gpa, levels, made.levels.len);
                break :fit;
            }
            freeLevels(gpa, levels);
            @field(made.maps, name) = null;
        }
    }
    return made;
}

/// The first `count` of `levels`, in a slice of their own; the rest, and `levels`' own slice, are
/// let go of. Where it fails, `levels` stays as it was.
fn firstLevels(gpa: Allocator, levels: []Level, count: usize) Allocator.Error![]Level {
    const kept = try gpa.dupe(Level, levels[0..count]);
    for (levels[count..]) |level| gpa.free(level.texels);
    gpa.free(levels);
    return kept;
}

/// What a file of the picture is decoded as, on a thread of its own.
const Task = struct {
    read: *const Read,
    role: enum { picture, normal, orm, emissive },
    longest: u32,
    gpa: Allocator,
    /// The picture's own size, which a map packed from parts must have.
    size: ?[2]u32 = null,
    made: ?[]Level = null,
    failed: bool = false,

    /// Whether the picture has a file for it.
    fn wanted(task: *const Task) bool {
        return switch (task.role) {
            .picture => task.read.picture != null,
            .normal => task.read.maps.get(.normal) != null,
            .orm => for ([_]MapFile{ .orm, .occlusion, .roughness, .metallic }) |map| {
                if (task.read.maps.get(map) != null) break true;
            } else false,
            .emissive => task.read.maps.get(.emissive) != null,
        };
    }

    fn run(task: *Task) void {
        if (!task.wanted()) return;
        task.made = task.decode() catch {
            task.failed = true;
            return;
        };
    }

    fn decode(task: *Task) Allocator.Error!?[]Level {
        const read = task.read;
        return switch (task.role) {
            .picture => decodeFile(task.gpa, read.picture.?, .colour, task.longest),
            .normal => decodeFile(task.gpa, read.maps.get(.normal).?, .normal, task.longest),
            .orm => if (read.maps.get(.orm)) |file| decodeFile(task.gpa, file, .data, task.longest) else packedMap(task.gpa, read, task.size, task.longest),
            .emissive => decodeFile(task.gpa, read.maps.get(.emissive).?, .colour, task.longest),
        };
    }
};

/// `file`'s levels: a compressed file's or one with its levels as they are, its finest given up
/// while longer than `longest`; otherwise decoded and mipmapped for `content`, a 16-bit PNG normal
/// map at 16 bits. Null where it can't be read, which the log says.
fn decodeFile(gpa: Allocator, file: File, content: Content, longest: u32) Allocator.Error!?[]Level {
    if (file.container.levelFile()) |kind| {
        var buffer: [texels.max_levels][]const u8 = undefined;
        const contained = contain(file, kind, &buffer) orelse return null;
        if (contained.format.compressed() or contained.levels.len > 1) return try copied(gpa, contained, longest);
    } else if (content == .normal and png.wide(file.bytes) catch false) {
        const picture = png.readWide(gpa, file.bytes) catch |err| switch (err) {
            error.OutOfMemory => |e| return e,
            error.NotAPng, error.Corrupt, error.Unsupported, error.BadSize => {
                log.warn("{s} is left out: {s}", .{ file.name, @errorName(err) });
                return null;
            },
        };
        return try srtexture.mipmapsWide(gpa, picture, content, longest);
    }
    const picture = try pictureOf(gpa, file) orelse return null;
    return try srtexture.mipmaps(gpa, picture, content, longest);
}

/// The picture `file`, a file of `kind`, holds; null where it can't be read, which the log says.
fn contain(file: File, kind: LevelFile, buffer: *[texels.max_levels][]const u8) ?texels.Contained {
    return kind.read(file.bytes, buffer) catch |err| {
        log.warn("{s} is left out: {s}", .{ file.name, @errorName(err) });
        return null;
    };
}

/// `contained`'s levels, copied, its finest given up while longer than `longest`, all but the
/// coarsest at most.
fn copied(gpa: Allocator, contained: texels.Contained, longest: u32) Allocator.Error![]Level {
    var from: usize = 0;
    while (from + 1 < contained.levels.len and @max(contained.sizeOf(from)[0], contained.sizeOf(from)[1]) > longest) from += 1;
    const levels = try gpa.alloc(Level, contained.levels.len - from);
    var made: usize = 0;
    errdefer {
        for (levels[0..made]) |level| gpa.free(level.texels);
        gpa.free(levels);
    }
    for (levels, contained.levels[from..], from..) |*level, data, index| {
        const size = contained.sizeOf(index);
        level.* = .{ .width = size[0], .height = size[1], .format = contained.format, .texels = try gpa.dupe(u8, data) };
        made += 1;
    }
    return levels;
}

/// The size of the picture `file` holds, from its header; null where it can't be read.
fn sizeOf(file: File) ?[2]u32 {
    const kind = file.container.levelFile() orelse return png.size(file.bytes) catch null;
    var buffer: [texels.max_levels][]const u8 = undefined;
    const contained = kind.read(file.bytes, &buffer) catch return null;
    return .{ contained.width, contained.height };
}

/// The 8-bit RGBA picture `file` holds; null where it can't be read, or is compressed, which the
/// log says.
fn pictureOf(gpa: Allocator, file: File) Allocator.Error!?png.Picture {
    const kind = file.container.levelFile() orelse return png.read(gpa, file.bytes) catch |err| switch (err) {
        error.OutOfMemory => |e| return e,
        error.NotAPng, error.Corrupt, error.Unsupported, error.BadSize => {
            log.warn("{s} is left out: {s}", .{ file.name, @errorName(err) });
            return null;
        },
    };
    var buffer: [texels.max_levels][]const u8 = undefined;
    const contained = contain(file, kind, &buffer) orelse return null;
    if (contained.format.compressed()) {
        log.warn("{s} is left out: a map packed from parts takes them uncompressed", .{file.name});
        return null;
    }
    return .{ .width = contained.width, .height = contained.height, .rgba = try gpa.dupe(u8, contained.levels[0]) };
}

/// Occlusion, roughness and metallic packed into one material map, as glTF packs them, from their
/// maps alone, each the red of its own (grey) map, or where it has none no occlusion, rough, or
/// not metallic. Null where none of the three can be read; a part of another size than the
/// picture's, `picture_size`, or the first part's, is left out, which the log says.
fn packedMap(gpa: Allocator, read: *const Read, picture_size: ?[2]u32, longest: u32) Allocator.Error!?[]Level {
    const parts = [_]MapFile{ .occlusion, .roughness, .metallic };
    const fallbacks = [parts.len]u8{ std.math.maxInt(u8), std.math.maxInt(u8), 0 };
    var pictures: [parts.len]?png.Picture = @splat(null);
    defer for (pictures) |found| if (found) |part| part.deinit(gpa);
    var size: ?[2]u32 = picture_size;
    var any = false;
    for (&pictures, parts) |*found, part| {
        const file = read.maps.get(part) orelse continue;
        const picture = try pictureOf(gpa, file) orelse continue;
        const own = [2]u32{ picture.width, picture.height };
        if (size) |wanted| if (!std.meta.eql(wanted, own)) {
            log.warn("{s} is left out: it is {d}x{d} and its picture {d}x{d}", .{ file.name, own[0], own[1], wanted[0], wanted[1] });
            picture.deinit(gpa);
            continue;
        };
        size = own;
        found.* = picture;
        any = true;
    }
    if (!any) return null;
    const whole = size.?;
    const count = @as(usize, whole[0]) * whole[1];
    const rgba = try gpa.alloc(u8, count * 4);
    for (0..count) |at| {
        for (pictures, fallbacks, 0..) |found, fallback, channel| {
            rgba[at * 4 + channel] = if (found) |part| part.rgba[at * 4] else fallback;
        }
        rgba[at * 4 + 3] = std.math.maxInt(u8);
    }
    return try srtexture.mipmaps(gpa, .{ .width = whole[0], .height = whole[1], .rgba = rgba }, .data, longest);
}

/// Makes `made` fit the device: compresses it where `compressor` takes compressed textures, and
/// leaves out what it can't draw. Returns whether anything was compressed, or null where the
/// picture itself can't be drawn, which the log says.
fn conform(gpa: Allocator, made: *Image, read: *const Read, compressor: ?Compressor) Allocator.Error!?bool {
    const name = read.picture.?.name;
    const format = made.levels[0].format;
    const compressing = if (compressor) |held| held.compresses() else false;
    if (format.compressed() and !(if (compressor) |held| held.takes.contains(format) else false)) {
        log.warn("{s} is left out: it is compressed in {t}, which the device doesn't take", .{ name, format });
        return null;
    }
    // What the maps must be: compressed beside a compressed picture, and otherwise as they are, but
    // for a normal map, which keeps two channels of 16 bits.
    const compressed = format.compressed() or compressing;
    const normal_format: Level.Format = if (compressed) Compressor.Kind.normals.format() else .rg16;
    const orm_format: Level.Format = if (compressed) Compressor.Kind.data.format() else .rgba8;
    const emissive_format: Level.Format = if (compressed) Compressor.Kind.colour.format() else .rgba8;
    leaveOut(gpa, &made.maps.normal, normal_format, compressing, name, .normal);
    leaveOut(gpa, &made.maps.orm, orm_format, compressing, name, .orm);
    leaveOut(gpa, &made.maps.emissive, emissive_format, compressing, name, .emissive);
    // The length of the normals' mean goes to the material map's alpha, as BC5 and RG16 keep two
    // channels. Both have the picture's levels (`decodeAll`).
    if (made.maps.normal) |normals| if (made.maps.orm) |orm| if (orm[0].format == .rgba8) {
        for (normals, orm) |normal, values| {
            const wide = srtexture.RgbaLevel.of(normal) orelse continue;
            for (0..@as(usize, wide.width) * wide.height) |at| values.texels[at * 4 + 3] = srtexture.sample8(srtexture.samplesAt(wide, at)[3]);
        }
    };
    if (!compressing) {
        if (made.maps.normal) |*levels| if (levels.*[0].format.rgba() != null) try twoChannels(gpa, levels);
        return false;
    }
    const held = compressor.?;
    var any = false;
    any = try compressLevels(gpa, held, &made.levels, .colour) or any;
    if (made.maps.normal) |*levels| any = try compressLevels(gpa, held, levels, .normals) or any;
    if (made.maps.orm) |*levels| any = try compressLevels(gpa, held, levels, .data) or any;
    if (made.maps.emissive) |*levels| any = try compressLevels(gpa, held, levels, .colour) or any;
    return any;
}

/// Leaves out the map `levels` where it isn't of `wanted`, and can't be made into it: a map in
/// 8-bit or 16-bit RGBA can be compressed while `compressing`, and made into an uncompressed
/// format.
fn leaveOut(gpa: Allocator, levels: *?[]Level, wanted: Level.Format, compressing: bool, name: []const u8, map: MapFile) void {
    const found = levels.* orelse return;
    const format = found[0].format;
    const makes = format.rgba() != null and (compressing or !wanted.compressed());
    if (format == wanted or makes) return;
    log.warn("the {s} of {s} is left out: it is in {t}, and goes with a picture in {t}", .{ map.label(), name, format, wanted });
    freeLevels(gpa, found);
    levels.* = null;
}

/// Compresses `levels` as `kind`, where they are uncompressed. Returns whether it did.
fn compressLevels(gpa: Allocator, compressor: Compressor, levels: *[]Level, kind: Compressor.Kind) Allocator.Error!bool {
    if (levels.*[0].format.compressed()) return false;
    const made = try gpa.alloc(Level, levels.len);
    var done: usize = 0;
    errdefer {
        for (made[0..done]) |level| gpa.free(level.texels);
        gpa.free(made);
    }
    for (levels.*, made) |level, *into| {
        into.* = try compressor.compress(gpa, level, kind);
        done += 1;
    }
    freeLevels(gpa, levels.*);
    levels.* = made;
    return true;
}

/// Makes the normal map `levels` its x and y alone at 16 bits (`rg16`), for a GPU that draws it
/// uncompressed. A level in another format than 8-bit or 16-bit RGBA stays as it is.
fn twoChannels(gpa: Allocator, levels: *[]Level) Allocator.Error!void {
    const made = try gpa.alloc(Level, levels.len);
    var done: usize = 0;
    errdefer {
        for (made[0..done]) |level| gpa.free(level.texels);
        gpa.free(made);
    }
    for (levels.*, made) |level, *into| {
        const wide = srtexture.RgbaLevel.of(level) orelse {
            into.* = .{ .width = level.width, .height = level.height, .format = level.format, .texels = try gpa.dupe(u8, level.texels) };
            done += 1;
            continue;
        };
        const out = try gpa.alloc(u8, Level.Format.rg16.size(level.width, level.height));
        for (0..@as(usize, level.width) * level.height) |at| {
            const samples = srtexture.samplesAt(wide, at);
            std.mem.writeInt(u16, out[at * 4 ..][0..2], samples[0], .native);
            std.mem.writeInt(u16, out[at * 4 + 2 ..][0..2], samples[1], .native);
        }
        into.* = .{ .width = level.width, .height = level.height, .format = .rg16, .texels = out };
        done += 1;
    }
    freeLevels(gpa, levels.*);
    levels.* = made;
}

const freeLevels = srtexture.freeLevels;

/// A PNG file `side` pixels square, every pixel `rgba`, for the tests.
fn testPng(gpa: Allocator, side: u32, rgba: [4]u8) ![]u8 {
    const pixels = try gpa.alloc(u8, @as(usize, side) * side * 4);
    defer gpa.free(pixels);
    for (0..@as(usize, side) * side) |at| pixels[at * 4 ..][0..4].* = rgba;
    var written: std.Io.Writer.Allocating = .init(gpa);
    defer written.deinit();
    try png.writeRgba(gpa, &written.writer, side, side, pixels);
    return gpa.dupe(u8, written.written());
}

/// A compressor for the tests: it "compresses" a level into blocks of its first byte, notes the
/// alpha of the first material map's first pixel and the format of the first normal map as it
/// takes them, and keeps one picture, which it gives back for the same name and key alone.
const TestCompressor = struct {
    takes: std.EnumSet(Level.Format) = .initMany(&.{ .bc5, .bc7 }),
    compressed: usize = 0,
    material_alpha: ?u8 = null,
    /// The format of the first normal map it takes.
    normals_format: ?Level.Format = null,
    kept: ?Image = null,
    kept_name: [16]u8 = undefined,
    kept_name_len: usize = 0,
    kept_key: Compressor.Key = 0,
    loads: usize = 0,

    fn compressor(held: *TestCompressor) Compressor {
        return .{ .context = held, .vtable = &.{ .compress = compress, .load = loadKept, .store = store }, .takes = held.takes };
    }

    fn from(context: *anyopaque) *TestCompressor {
        return @ptrCast(@alignCast(context));
    }

    fn compress(context: *anyopaque, gpa: Allocator, level: Level, kind: Compressor.Kind) Allocator.Error!Level {
        const held = from(context);
        held.compressed += 1;
        if (kind == .data and held.material_alpha == null) held.material_alpha = level.texels[3];
        if (kind == .normals and held.normals_format == null) held.normals_format = level.format;
        const format = kind.format();
        const out = try gpa.alloc(u8, format.size(level.width, level.height));
        @memset(out, level.texels[0]);
        return .{ .width = level.width, .height = level.height, .format = format, .texels = out };
    }

    fn loadKept(context: *anyopaque, gpa: Allocator, name: []const u8, key: *const Compressor.Key) Allocator.Error!?Image {
        const held = from(context);
        held.loads += 1;
        const kept = held.kept orelse return null;
        if (!std.mem.eql(u8, name, held.kept_name[0..held.kept_name_len]) or key.* != held.kept_key) return null;
        var maps: [Image.Maps.count]?[]Level = @splat(null);
        for (kept.maps.list(), &maps) |kept_map, *map| map.* = if (kept_map) |levels| try copy(gpa, levels) else null;
        return .{ .levels = try copy(gpa, kept.levels), .maps = .fromList(maps) };
    }

    fn store(context: *anyopaque, name: []const u8, key: *const Compressor.Key, image: Image) void {
        const held = from(context);
        if (held.kept) |kept| kept.deinit(std.testing.allocator);
        @memcpy(held.kept_name[0..name.len], name);
        held.kept_name_len = name.len;
        held.kept_key = key.*;
        var maps: [Image.Maps.count]?[]Level = @splat(null);
        for (image.maps.list(), &maps) |given, *map| map.* = if (given) |levels| copy(std.testing.allocator, levels) catch null else null;
        held.kept = .{ .levels = copy(std.testing.allocator, image.levels) catch return, .maps = .fromList(maps) };
    }

    fn copy(gpa: Allocator, levels: []const Level) Allocator.Error![]Level {
        const made = try gpa.alloc(Level, levels.len);
        for (made, levels) |*into, level| into.* = .{ .width = level.width, .height = level.height, .format = level.format, .texels = try gpa.dupe(u8, level.texels) };
        return made;
    }

    fn deinit(held: *TestCompressor) void {
        if (held.kept) |kept| kept.deinit(std.testing.allocator);
    }
};

test "a picture and its maps are compressed for the device, and kept for the next run" {
    const gpa = std.testing.allocator;
    const picture = try testPng(gpa, 4, .{ 200, 100, 50, 255 });
    defer gpa.free(picture);
    const normal = try testPng(gpa, 4, .{ 128, 128, 255, 255 });
    defer gpa.free(normal);
    const roughness = try testPng(gpa, 4, .{ 64, 64, 64, 255 });
    defer gpa.free(roughness);
    const emissive = try testPng(gpa, 4, .{ 255, 160, 0, 255 });
    defer gpa.free(emissive);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.png", .bytes = picture },
        .{ .name = "hull_normal.png", .bytes = normal },
        .{ .name = "hull_roughness.png", .bytes = roughness },
        .{ .name = "hull_emissive.png", .bytes = emissive },
    } };
    var compressor: TestCompressor = .{};
    defer compressor.deinit();
    const made = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(Level.Format.bc7, made.levels[0].format);
    try std.testing.expectEqual(Level.Format.bc5, made.maps.normal.?[0].format);
    try std.testing.expectEqual(Level.Format.bc7, made.maps.orm.?[0].format);
    try std.testing.expectEqual(Level.Format.bc7, made.maps.emissive.?[0].format);
    // Three levels of each of the four, the normals' mean length in the material map's alpha:
    // 255 at the finest level, where each normal stands for itself.
    try std.testing.expectEqual(12, compressor.compressed);
    try std.testing.expectEqual(255, compressor.material_alpha.?);
    // The next run reads what was kept, and compresses nothing.
    const again = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), null)).?;
    defer again.deinit(gpa);
    try std.testing.expectEqual(12, compressor.compressed);
    try std.testing.expectEqualSlices(u8, made.maps.emissive.?[0].texels, again.maps.emissive.?[0].texels);
    try std.testing.expectEqual(2, compressor.loads);
    try std.testing.expectEqualSlices(u8, made.levels[0].texels, again.levels[0].texels);
}

test "a copy of a picture is tinted, and kept apart from the picture" {
    const gpa = std.testing.allocator;
    const picture = try testPng(gpa, 4, .{ 200, 100, 50, 255 });
    defer gpa.free(picture);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.png", .bytes = picture },
        .{ .name = "hull_emissive.png", .bytes = picture },
    } };
    var compressor: TestCompressor = .{};
    defer compressor.deinit();
    const plain = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), null)).?;
    defer plain.deinit(gpa);
    try std.testing.expect(plain.maps.emissive != null);
    // The test compressor keeps the first byte, the red: a picture of one colour is at the top of
    // its range, so its green copy has the little red of full green.
    const green = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), .green)).?;
    defer green.deinit(gpa);
    try std.testing.expectEqual(200, plain.levels[0].texels[0]);
    try std.testing.expectEqual(23, green.levels[0].texels[0]);
    // The copy has no emissive map, whose own colours would show through it.
    try std.testing.expectEqual(null, green.maps.emissive);
    // It is kept under its own name, and read back from there.
    try std.testing.expectEqualStrings("ghull", compressor.kept_name[0..compressor.kept_name_len]);
    const again = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), .green)).?;
    defer again.deinit(gpa);
    try std.testing.expectEqual(9, compressor.compressed);
}

test "a 16-bit normal map keeps its precision, compressed or not" {
    const gpa = std.testing.allocator;
    const picture = try testPng(gpa, 4, .{ 200, 100, 50, 255 });
    defer gpa.free(picture);
    // A normal leaning a hair along x, finer than 8 bits tell apart from straight out.
    const lean: u16 = 0x8040;
    var samples: [4 * 4 * 3]u16 = undefined;
    for (0..4 * 4) |at| samples[at * 3 ..][0..3].* = .{ lean, 0x8000, 0xFFFF };
    const normal = try png.testing.rgb16(gpa, 4, 4, &samples);
    defer gpa.free(normal);
    const roughness = try testPng(gpa, 4, .{ 64, 64, 64, 255 });
    defer gpa.free(roughness);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.png", .bytes = picture },
        .{ .name = "hull_normal.png", .bytes = normal },
        .{ .name = "hull_roughness.png", .bytes = roughness },
    } };
    // Uncompressed, its x and y stay at 16 bits, and the normals' mean length goes to the material
    // map's alpha: 255 at the finest level.
    const plain = (try load(gpa, pictures.files(), "hull", srtexture.max_side, null, null)).?;
    defer plain.deinit(gpa);
    const finest = plain.maps.normal.?[0];
    try std.testing.expectEqual(Level.Format.rg16, finest.format);
    try std.testing.expectEqual(lean, std.mem.readInt(u16, finest.texels[0..2], .native));
    try std.testing.expectEqual(255, plain.maps.orm.?[0].texels[3]);
    // Compressed, it goes to BC5 from its 16-bit samples.
    var compressor: TestCompressor = .{};
    defer compressor.deinit();
    const made = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(Level.Format.bc5, made.maps.normal.?[0].format);
    try std.testing.expectEqual(Level.Format.rgba16, compressor.normals_format.?);
}

test LevelFile {
    try std.testing.expectEqual(null, Container.png.levelFile());
    try std.testing.expectEqual(.dds, Container.dds.levelFile().?);
    try std.testing.expectEqual(.ktx2, Container.ktx2.levelFile().?);
}

test twoChannels {
    const gpa = std.testing.allocator;
    // A 16-bit RGBA level becomes its x and y; a level in another format stays as it is.
    const wide = try gpa.alloc(u8, Level.Format.rgba16.size(1, 1));
    for ([_]u16{ 1, 2, 3, 4 }, 0..) |sample, channel| std.mem.writeInt(u16, wide[channel * 2 ..][0..2], sample, .native);
    const blocks = try gpa.alloc(u8, Level.Format.bc5.size(1, 1));
    @memset(blocks, 7);
    var levels = try gpa.dupe(Level, &.{ .{ .width = 1, .height = 1, .format = .rgba16, .texels = wide }, .{ .width = 1, .height = 1, .format = .bc5, .texels = blocks } });
    try twoChannels(gpa, &levels);
    defer freeLevels(gpa, levels);
    try std.testing.expectEqual(Level.Format.rg16, levels[0].format);
    try std.testing.expectEqual(1, std.mem.readInt(u16, levels[0].texels[0..2], .native));
    try std.testing.expectEqual(2, std.mem.readInt(u16, levels[0].texels[2..4], .native));
    try std.testing.expectEqual(Level.Format.bc5, levels[1].format);
    try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(7)), levels[1].texels);
}

test "a DDS picture draws as it is where the device takes its format, and not otherwise" {
    const gpa = std.testing.allocator;
    var data: [16 + 16 + 16]u8 = @splat(9);
    const file = try dds.testing.file(gpa, "DX10", 98, 4, 4, 3, &data);
    defer gpa.free(file);
    const normal = try testPng(gpa, 4, .{ 128, 128, 255, 255 });
    defer gpa.free(normal);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.dds", .bytes = file },
        .{ .name = "hull.png", .bytes = normal },
        .{ .name = "hull_normal.png", .bytes = normal },
    } };
    // The DDS file comes before the PNG; its levels are kept as they are, and the normal map is
    // compressed to go with them.
    var compressor: TestCompressor = .{};
    defer compressor.deinit();
    const made = (try load(gpa, pictures.files(), "hull", srtexture.max_side, compressor.compressor(), null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(Level.Format.bc7, made.levels[0].format);
    try std.testing.expectEqualSlices(u8, data[0..16], made.levels[0].texels);
    try std.testing.expectEqual(Level.Format.bc5, made.maps.normal.?[0].format);
    // Without a device that takes BC7, the picture is left out.
    try std.testing.expectEqual(null, try load(gpa, pictures.files(), "hull", srtexture.max_side, null, null));
}

test "a map has as many levels as its picture, or is left out" {
    const gpa = std.testing.allocator;
    // A PNG picture and normal map, 4x4 and mipmapped to three levels, and a material map in a DDS
    // file of two uncompressed levels.
    const picture = try testPng(gpa, 4, .{ 200, 100, 50, 255 });
    defer gpa.free(picture);
    const normal = try testPng(gpa, 4, .{ 128, 128, 255, 255 });
    defer gpa.free(normal);
    var pixels: [4 * 4 * 4 + 2 * 2 * 4]u8 = @splat(100);
    const two_levels = try dds.testing.file(gpa, "DX10", 28, 4, 4, 2, &pixels);
    defer gpa.free(two_levels);
    const with_png: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.png", .bytes = picture },
        .{ .name = "hull_normal.png", .bytes = normal },
        .{ .name = "hull_orm.dds", .bytes = two_levels },
    } };
    // The material map has fewer levels than the picture, so it is left out.
    const made = (try load(gpa, with_png.files(), "hull", srtexture.max_side, null, null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(3, made.levels.len);
    try std.testing.expectEqual(3, made.maps.normal.?.len);
    try std.testing.expectEqual(null, made.maps.orm);

    // Beside a picture of two levels, the normal map keeps its first two.
    const with_dds: srtexture.testing.Pictures = .{ .held = &.{
        .{ .name = "hull.dds", .bytes = two_levels },
        .{ .name = "hull_normal.png", .bytes = normal },
        .{ .name = "hull_orm.dds", .bytes = two_levels },
    } };
    const kept = (try load(gpa, with_dds.files(), "hull", srtexture.max_side, null, null)).?;
    defer kept.deinit(gpa);
    try std.testing.expectEqual(2, kept.levels.len);
    for ([_][]Level{ kept.maps.normal.?, kept.maps.orm.? }) |levels| {
        try std.testing.expectEqual(2, levels.len);
        try std.testing.expectEqual(2, levels[1].width);
    }
}

test "a KTX2 picture of one level is mipmapped, and its finest levels go past the longest side" {
    const gpa = std.testing.allocator;
    var pixels: [8 * 8 * 4]u8 = @splat(200);
    const file = try ktx2.testing.file(gpa, 37, 8, 8, &.{&pixels});
    defer gpa.free(file);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{.{ .name = "hull.ktx2", .bytes = file }} };
    const made = (try load(gpa, pictures.files(), "hull", 4, null, null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(4, made.width());
    try std.testing.expectEqual(3, made.levels.len);
    try std.testing.expectEqual(Level.Format.rgba8, made.levels[0].format);
}

test "a KTX2 picture supercompressed with Zstandard is inflated as it is read" {
    const gpa = std.testing.allocator;
    var pixels: [4 * 4 * 4]u8 = @splat(90);
    const file = try ktx2.testing.zstandardFile(gpa, 37, 4, 4, &.{&pixels});
    defer gpa.free(file);
    const pictures: srtexture.testing.Pictures = .{ .held = &.{.{ .name = "hull.ktx2", .bytes = file }} };
    const made = (try load(gpa, pictures.files(), "hull", 4, null, null)).?;
    defer made.deinit(gpa);
    try std.testing.expectEqual(4, made.width());
    try std.testing.expectEqual(Level.Format.rgba8, made.levels[0].format);
    try std.testing.expectEqual(90, made.levels[0].texels[0]);
}
