//! sltool: command-line front end to the `openreliant` format library.

const std = @import("std");
const Io = std.Io;

const files = @import("openreliant").engine.files;
const png = @import("openreliant").png;
const version = @import("version");

// The commands' files are `pub`, so that the test block at the end runs their tests.
pub const bsg = @import("bsg.zig");
pub const cd = @import("cd.zig");
pub const dreamcast = @import("dreamcast.zig");
pub const dte = @import("dte.zig");
pub const fat = @import("fat.zig");
pub const fm8 = @import("fm8.zig");
pub const fm8_encode = @import("fm8_encode.zig");
pub const fnt = @import("fnt.zig");
pub const hog = @import("hog.zig");
pub const library = @import("library.zig");
pub const save = @import("save.zig");
pub const shp = @import("shp.zig");
pub const speech = @import("speech.zig");
pub const speech_encode = @import("speech_encode.zig");
pub const spr = @import("spr.zig");
pub const stats = @import("stats.zig");
pub const tcache = @import("tcache.zig");
pub const text = @import("text.zig");
pub const tim = @import("tim.zig");
pub const trek = @import("trek.zig");

/// What every subcommand needs to do its work.
pub const Context = struct {
    io: Io,
    arena: std.mem.Allocator,
    stdout: *Io.Writer,

    /// The bytes of the file at `path`, in the arena.
    pub fn readInput(ctx: Context, path: []const u8) ![]u8 {
        return Io.Dir.cwd().readFileAlloc(ctx.io, path, ctx.arena, .limited(files.max_file_size));
    }

    /// The directory at `path`, made where it is missing, open to write files into.
    pub fn outputDir(ctx: Context, path: []const u8) !Io.Dir {
        try Io.Dir.cwd().createDirPath(ctx.io, path);
        return Io.Dir.cwd().openDir(ctx.io, path, .{});
    }

    /// Writes `pixels`, `width` by `height` 8-bit RGBA, as the PNG file `path` in `dir`.
    pub fn writePng(ctx: Context, dir: Io.Dir, path: []const u8, width: u32, height: u32, pixels: []const u8) !void {
        const file = try dir.createFile(ctx.io, path, .{});
        defer file.close(ctx.io);
        var buffer: [32 * 1024]u8 = undefined;
        var writer = file.writer(ctx.io, &buffer);
        try png.writeRgba(ctx.arena, &writer.interface, width, height, pixels);
        try writer.interface.flush();
    }
};

/// A number of things, as `{f}` writes it: `1 part`, `2 parts`.
pub fn count(n: usize, comptime noun: []const u8) Count {
    return countAs(n, noun, noun ++ "s");
}

/// `count` for a noun whose plural doesn't just add an `s`, such as `vertex` and `vertices`.
pub fn countAs(n: usize, comptime one: []const u8, comptime many: []const u8) Count {
    return .{ .n = n, .one = one, .many = many };
}

pub const Count = struct {
    n: usize,
    one: []const u8,
    many: []const u8,

    pub fn format(counted: Count, writer: *Io.Writer) Io.Writer.Error!void {
        try writer.print("{d} {s}", .{ counted.n, if (counted.n == 1) counted.one else counted.many });
    }
};

/// Names for files written into one folder, so that a later file never overwrites an earlier one
/// of the same name: a repeated name gets a `~N` suffix before its extension, such as
/// `dest~2.SHP`. Names are compared without regard to case, as some filesystems compare them.
pub const UniqueNames = struct {
    taken: std.StringHashMapUnmanaged(void) = .empty,
    /// How many names got a suffix.
    renamed: usize = 0,

    /// `name`, or `name` with a suffix if an earlier file took it.
    pub fn of(names: *UniqueNames, arena: std.mem.Allocator, name: []const u8) ![]const u8 {
        var unique = name;
        var attempt: usize = 2;
        while (try names.taken.fetchPut(arena, try std.ascii.allocLowerString(arena, unique), {}) != null) : (attempt += 1) {
            const dot = std.mem.findScalarLast(u8, name, '.') orelse name.len;
            unique = try arena.print("{s}~{d}{s}", .{ name[0..dot], attempt, name[dot..] });
            if (attempt == 2) names.renamed += 1;
        }
        return unique;
    }

    /// Says how many files got a suffix, if any did.
    pub fn report(names: UniqueNames, ctx: Context, comptime noun: []const u8) !void {
        if (names.renamed == 0) return;
        try ctx.stdout.print("{f} shared a name with an earlier one and got a ~N suffix\n", .{count(names.renamed, noun)});
    }
};

/// The verb of a group's command, the first of `args`, and the operands after it. `Group` is a
/// group's command type, a union with a field for each verb.
pub fn verbOf(comptime Group: type, args: []const [:0]const u8) error{Usage}!struct { std.meta.Tag(Group), []const [:0]const u8 } {
    if (args.len == 0) return error.Usage;
    const verb = std.meta.stringToEnum(std.meta.Tag(Group), args[0]) orelse return error.Usage;
    return .{ verb, args[1..] };
}

/// The command `verb` makes of `operands`: one for each of its fields, which are all strings, in
/// their order.
pub fn positional(comptime Group: type, comptime verb: std.meta.Tag(Group), operands: []const [:0]const u8) error{Usage}!Group {
    const Operands = @FieldType(Group, @tagName(verb));
    const names = @typeInfo(Operands).@"struct".field_names;
    if (operands.len != names.len) return error.Usage;
    var command: Operands = undefined;
    inline for (names, 0..) |name, i| @field(command, name) = operands[i];
    return @unionInit(Group, @tagName(verb), command);
}

const Command = union(enum) {
    bsg: bsg.Command,
    cd: cd.Command,
    dreamcast: dreamcast.Command,
    dte: dte.Command,
    fat: fat.Command,
    fm8: fm8.Command,
    fnt: fnt.Command,
    hog: hog.Command,
    save: save.Command,
    shp: shp.Command,
    speech: speech.Command,
    spr: spr.Command,
    stats: stats.Command,
    tcache: tcache.Command,
    text: text.Command,
    tim: tim.Command,
    trek: trek.Command,
    help,
    @"--version",

    /// What `--version` shows, as `openreliant --version` shows its own.
    const version_line = "sltool " ++ version.string ++ "\n";

    const usage = "sltool " ++ version.string ++ " reads and writes StarLancer's files, and reads files from other games on the same engine and from its predecessor, Privateer 2.\n\n" ++
        \\usage: sltool <command> ...
        \\
        \\commands:
        \\
    ++ bsg.Command.usage ++ cd.Command.usage ++ dreamcast.Command.usage ++ dte.Command.usage ++ fat.Command.usage ++ fm8.Command.usage ++ fnt.Command.usage ++ hog.Command.usage ++ save.Command.usage ++ shp.Command.usage ++ speech.Command.usage ++ spr.Command.usage ++ stats.Command.usage ++ tcache.Command.usage ++ text.Command.usage ++ tim.Command.usage ++ trek.Command.usage ++
        \\  help                            show this text
        \\  --version                       show the version
        \\
    ;

    fn parse(args: []const [:0]const u8) error{Usage}!Command {
        const group, const rest = try verbOf(Command, args);
        return switch (group) {
            .help => .help,
            .@"--version" => .@"--version",
            inline else => |tag| @unionInit(Command, @tagName(tag), try .parse(rest)),
        };
    }

    fn run(command: Command, ctx: Context) !void {
        switch (command) {
            .help => try ctx.stdout.writeAll(usage),
            .@"--version" => try ctx.stdout.writeAll(version_line),
            inline else => |group| try group.run(ctx),
        }
    }
};

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    // Streaming, not positional: stdout may be a file that other processes also append to.
    var stdout_buffer: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .initStreaming(.stdout(), init.io, &stdout_buffer);

    const command = Command.parse(args[1..]) catch {
        std.debug.print("{s}", .{Command.usage});
        return 2;
    };
    run(command, init.io, arena, &stdout) catch |err| switch (err) {
        // The reader went away, as `sltool ... | head` does: stop quietly, not with a trace.
        error.WriteFailed => {
            const cause = stdout.err orelse return err;
            return if (cause == error.BrokenPipe) 0 else err;
        },
        // The command has printed what went wrong, such as an error in a mission's source.
        error.Reported => return 1,
        else => return err,
    };
    return 0;
}

fn run(command: Command, io: Io, arena: std.mem.Allocator, stdout: *Io.File.Writer) !void {
    // Keep the command's explanation on failure without replacing its error with a flush error.
    errdefer stdout.interface.flush() catch {};
    try command.run(.{ .io = io, .arena = arena, .stdout = &stdout.interface });
    try stdout.interface.flush();
}

test "a failing check flushes its buffered explanation" {
    const format = @import("openreliant").dte;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sections: format.write.Sections = @splat(.{});
    const image = try format.write.write(arena, &sections, .{});
    // An unused directory slot differs from the writer's template. The check reports it.
    image[32 * @sizeOf(format.DirectoryEntry)] = 1;
    try tmp.dir.writeFile(io, .{ .sub_path = "input.dte", .data = image });
    const input = try arena.print(".zig-cache/tmp/{s}/input.dte", .{tmp.sub_path});
    const output = try tmp.dir.createFile(io, "output.txt", .{});
    defer output.close(io);
    var buffer: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .initStreaming(output, io, &buffer);
    try std.testing.expectError(error.Differs, run(.{ .dte = .{ .check = .{ .mission = input } } }, io, arena, &stdout));
    const printed = try tmp.dir.readFileAlloc(io, "output.txt", arena, .limited(buffer.len));
    try std.testing.expectEqualStrings("rooms: rewriting the file with its sections' rooms changes its bytes\n", printed);

    // A failed flush must not hide the command error. On success, it must be reported.
    const read_only = try tmp.dir.openFile(io, "input.dte", .{});
    defer read_only.close(io);
    var failed_stdout: Io.File.Writer = .initStreaming(read_only, io, &buffer);
    try std.testing.expectError(error.Differs, run(.{ .dte = .{ .check = .{ .mission = input } } }, io, arena, &failed_stdout));
    try std.testing.expect(failed_stdout.err != null);
    var successful_stdout: Io.File.Writer = .initStreaming(read_only, io, &buffer);
    try std.testing.expectError(error.WriteFailed, run(.@"--version", io, arena, &successful_stdout));
}

test "an error in a mission's source is reported with its place" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "broken.mission.luau", .data = "on(nobody, \"destroyed\")\n" });
    const source = try arena.print(".zig-cache/tmp/{s}/broken.mission.luau", .{tmp.sub_path});
    const mission = try arena.print(".zig-cache/tmp/{s}/broken.dte", .{tmp.sub_path});
    const output = try tmp.dir.createFile(io, "output.txt", .{});
    defer output.close(io);
    var buffer: [4096]u8 = undefined;
    var stdout: Io.File.Writer = .initStreaming(output, io, &buffer);
    // `main` exits with 1 for `Reported`, without a trace: the message says what is wrong.
    try std.testing.expectError(error.Reported, run(.{ .dte = .{ .build = .{ .source = source, .mission = mission } } }, io, arena, &stdout));
    const printed = try tmp.dir.readFileAlloc(io, "output.txt", arena, .limited(buffer.len));
    try std.testing.expectEqualStrings(try arena.print("{s}:1:4: `nobody` is not declared\n", .{source}), printed);
}

test Command {
    try std.testing.expectEqual(Command.help, try Command.parse(&.{"help"}));
    // The version, alone and at the top of the usage, the build's as openreliant's is.
    try std.testing.expectEqual(Command.@"--version", try Command.parse(&.{"--version"}));
    try std.testing.expectEqualStrings("sltool " ++ version.string ++ "\n", Command.version_line);
    try std.testing.expect(std.mem.startsWith(u8, Command.usage, "sltool " ++ version.string ++ " reads"));
    try std.testing.expectError(error.Usage, Command.parse(&.{}));
    try std.testing.expectError(error.Usage, Command.parse(&.{"bogus"}));
    try std.testing.expectError(error.Usage, Command.parse(&.{ "cd", "extract", "disc.bin" }));

    const extract = try Command.parse(&.{ "cd", "extract", "disc.bin", "out" });
    try std.testing.expectEqualStrings("disc.bin", extract.cd.extract.image);
    try std.testing.expectEqualStrings("out", extract.cd.extract.out_dir);
}

test UniqueNames {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var names: UniqueNames = .{};
    try std.testing.expectEqualStrings("dest.SHP", try names.of(arena.allocator(), "dest.SHP"));
    try std.testing.expectEqualStrings("DEST~2.shp", try names.of(arena.allocator(), "DEST.shp"));
    try std.testing.expectEqualStrings("README", try names.of(arena.allocator(), "README"));
    try std.testing.expectEqualStrings("README~2", try names.of(arena.allocator(), "README"));
    try std.testing.expectEqual(2, names.renamed);
}

test count {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("1 part, 2 faces, 3 vertices", try std.mem.print(&buffer, "{f}, {f}, {f}", .{ count(1, "part"), count(2, "face"), countAs(3, "vertex", "vertices") }));
}

test positional {
    const Sample = union(enum) {
        one: struct { a: []const u8 },
        two: struct { a: []const u8, b: []const u8 },
    };
    const verb, const operands = try verbOf(Sample, &.{ "two", "x", "y" });
    try std.testing.expectEqual(.two, verb);
    try std.testing.expectEqualStrings("y", (try positional(Sample, .two, operands)).two.b);
    // One operand too many, and a verb the command lacks.
    try std.testing.expectError(error.Usage, positional(Sample, .one, operands));
    try std.testing.expectError(error.Usage, verbOf(Sample, &.{"three"}));
    try std.testing.expectError(error.Usage, verbOf(Sample, &.{}));
}

test Context {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    var out: Io.Writer.Allocating = .init(arena);
    const ctx: Context = .{ .io = std.testing.io, .arena = arena, .stdout = &out.writer };
    const base = try arena.print(".zig-cache/tmp/{s}", .{tmp.sub_path});
    var made = try ctx.outputDir(try arena.print("{s}/a/b", .{base}));
    defer made.close(ctx.io);
    try made.writeFile(ctx.io, .{ .sub_path = "f.txt", .data = "hello" });
    try std.testing.expectEqualStrings("hello", try ctx.readInput(try arena.print("{s}/a/b/f.txt", .{base})));
}

test {
    std.testing.refAllDecls(@This());
}
