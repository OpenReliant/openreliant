//! `sltool text ...`: write a game's text as text files, for translators
//! ([Text files](../../../docs/formats/textfile.md)).

const std = @import("std");
const Io = std.Io;

const openreliant = @import("openreliant");
const dte = openreliant.dte;
const hog = openreliant.hog;
const pe = openreliant.pe;
const textfile = openreliant.textfile;
const files = openreliant.engine.files;
const game = openreliant.engine.game;

const sltool = @import("main.zig");
const Context = sltool.Context;

pub const Command = union(enum) {
    /// Writes `strings.txt`, `itac.txt` and `subtitles.txt` into `out_dir`.
    @"export": struct { game: []const u8, out_dir: []const u8 },

    pub const usage =
        \\  text export <game dir> <dir>    write the game's strings and the names of its speech lines as text files, to translate
        \\
    ;

    pub fn parse(args: []const [:0]const u8) error{Usage}!Command {
        const verb, const operands = try sltool.verbOf(Command, args);
        return switch (verb) {
            inline else => |tag| sltool.positional(Command, tag, operands),
        };
    }

    pub fn run(command: Command, ctx: Context) !void {
        switch (command) {
            .@"export" => |operands| {
                var directory = try Io.Dir.cwd().openDir(ctx.io, operands.game, .{});
                defer directory.close(ctx.io);
                var out = try ctx.outputDir(operands.out_dir);
                defer out.close(ctx.io);
                try exportText(ctx, directory, out, operands.out_dir);
            },
        }
    }
};

/// The files the export writes.
pub const strings_file = "strings.txt";
pub const itac_file = "itac.txt";
pub const subtitles_file = "subtitles.txt";

/// What the head of each file tells the translator.
const strings_head = [_][]const u8{
    "The game's strings: a string's id, =, and its text.",
    "Change the text after the =, and keep the id. \\n stands for a line break.",
    "A text in double quotes keeps the spaces at its ends.",
    "A line you delete or leave without a text stays as the game has it.",
};
const named_head = [_][]const u8{
    "OpenReliant's own text: a text's name, =, and the English it shows.",
    "Change the text after the =, and keep the name.",
};
const subtitles_head = [_][]const u8{
    "The game's speech lines: a line's name, =, and what is said in it.",
    "Write the text after the =. A line without a text shows no subtitle.",
    "| splits a long line into parts that show one after the other.",
};

fn exportText(ctx: Context, directory: Io.Dir, out: Io.Dir, out_name: []const u8) !void {
    inline for (.{ game.language.file_name, game.itac.strings_name }, .{ strings_file, itac_file }) |module, file| {
        const names = game.language.names(module);
        const bytes = for (names) |name| {
            if (try files.readFile(ctx.io, ctx.arena, directory, name, .limited(files.max_file_size))) |read| break read;
        } else {
            try ctx.stdout.print("the game folder has no {s}\n", .{module});
            return error.Reported;
        };
        var writer: Io.Writer.Allocating = .init(ctx.arena);
        const written = try writeStrings(ctx.arena, &writer.writer, try .parse(bytes));
        const own = comptime std.mem.eql(u8, file, strings_file);
        if (own) try writeNamed(&writer.writer);
        try files.writeFile(ctx.io, out, file, writer.written());
        try ctx.stdout.print("wrote {f} of {s} to {s}/{s}\n", .{ sltool.count(written, "string"), module, out_name, file });
        if (own) try ctx.stdout.print("wrote {f} of OpenReliant's own to {s}/{s}\n", .{ sltool.count(named_text.len, "text"), out_name, file });
    }

    var archive_name: [files.max_path]u8 = undefined;
    const archive_path = files.find(ctx.io, directory, game.radio.speech_archive, &archive_name) orelse {
        try ctx.stdout.print("the game folder has no {s}\n", .{game.radio.speech_archive});
        return error.Reported;
    };
    var speech: hog.Archive = try .open(ctx.arena, ctx.io, directory, archive_path);
    defer speech.close(ctx.arena);
    const missions = try readMissions(ctx, directory);
    var writer: Io.Writer.Allocating = .init(ctx.arena);
    const written = try writeLines(ctx.arena, &writer.writer, speech, missions);
    try files.writeFile(ctx.io, out, subtitles_file, writer.written());
    try ctx.stdout.print("wrote the names of {f} to {s}/{s}\n", .{ sltool.count(written, "speech line"), out_name, subtitles_file });
}

/// Writes the strings of `module` as entries, from id 1 up to the first one it lacks or holds
/// empty, which is where the game stops reading them (`language.Language.load`). Returns how
/// many it wrote.
///
/// The text comes straight from the module's UTF-16, so every letter is kept whatever the code
/// page the game would read it in.
fn writeStrings(arena: std.mem.Allocator, writer: *Io.Writer, module: pe.Image) !usize {
    for (strings_head) |line| try textfile.writeComment(writer, line);
    try writer.writeByte('\n');
    var id: u16 = 1;
    while (module.string(id)) |units| : (id += 1) {
        if (units.len == 0) break;
        const aligned = try arena.alloc(u16, units.len);
        @memcpy(aligned, units);
        var key: [std.fmt.count("{d}", .{std.math.maxInt(u16)})]u8 = undefined;
        try textfile.writeEntry(writer, std.fmt.bufPrint(&key, "{d}", .{id}) catch unreachable, try std.unicode.wtf16LeToWtf8Alloc(arena, aligned));
        if (id == std.math.maxInt(u16)) return id;
    }
    return id - 1;
}

/// OpenReliant's own text on the menus, which a translation replaces by name.
const named_text = game.interface.menus.named_text;

/// Writes OpenReliant's own text as entries, each name with its English, after the game's
/// strings.
fn writeNamed(writer: *Io.Writer) !void {
    try writer.writeByte('\n');
    for (named_head) |line| try textfile.writeComment(writer, line);
    try writer.writeByte('\n');
    for (named_text) |each| try textfile.writeEntry(writer, each.name, each.english);
}

/// A mission's number and its file.
const MissionFile = struct {
    number: u16,
    image: []const u8,

    fn before(_: void, a: MissionFile, b: MissionFile) bool {
        return a.number < b.number;
    }
};

/// The game's missions, in order: the files of its `missions` folder, then those of
/// `resource.hog` that the folder doesn't have. A game folder without either gives none.
fn readMissions(ctx: Context, directory: Io.Dir) ![]MissionFile {
    var missions: std.ArrayList(MissionFile) = .empty;
    var seen: std.AutoHashMapUnmanaged(u16, void) = .empty;

    var folder_name: [files.max_path]u8 = undefined;
    if (files.find(ctx.io, directory, "missions", &folder_name)) |name| {
        var folder = try directory.openDir(ctx.io, name, .{ .iterate = true });
        defer folder.close(ctx.io);
        var entries = folder.iterate();
        while (try entries.next(ctx.io)) |entry| {
            const number = game.winmain.missionNumber(entry.name) orelse continue;
            if ((try seen.fetchPut(ctx.arena, number, {})) != null) continue;
            try missions.append(ctx.arena, .{
                .number = number,
                .image = try folder.readFileAlloc(ctx.io, entry.name, ctx.arena, .limited(files.max_file_size)),
            });
        }
    }

    var resource_name: [files.max_path]u8 = undefined;
    if (files.find(ctx.io, directory, game.bigfile.resource_name, &resource_name)) |name| {
        var resources: hog.Archive = try .open(ctx.arena, ctx.io, directory, name);
        defer resources.close(ctx.arena);
        for (resources.entries) |entry| {
            const number = game.winmain.missionNumber(entry.name) orelse continue;
            if ((try seen.fetchPut(ctx.arena, number, {})) != null) continue;
            try missions.append(ctx.arena, .{ .number = number, .image = try game.bigfile.readMember(resources, ctx.arena, entry) });
        }
    }

    std.mem.sort(MissionFile, missions.items, {}, MissionFile.before);
    return missions.items;
}

/// Writes the name of every member of `speech` as an entry without a text, and returns how many
/// there are. The lines a mission's script names come first, under the mission, in the order of
/// its parts; a line several missions say is listed under the first. The rest follow in the
/// order of their names: the lines the game says by itself, such as the wingmen's answers.
fn writeLines(arena: std.mem.Allocator, writer: *Io.Writer, speech: hog.Archive, missions: []const MissionFile) !usize {
    for (subtitles_head) |line| try textfile.writeComment(writer, line);
    const listed = try arena.alloc(bool, speech.entries.len);
    @memset(listed, false);

    for (missions) |file| {
        // A file that isn't a mission, or one cut short, has no lines to list.
        const names = scriptLines(arena, file.image, speech, listed) catch continue;
        if (names.len == 0) continue;
        try writer.writeByte('\n');
        try textfile.writeComment(writer, try std.fmt.allocPrint(arena, "Mission {d}", .{file.number}));
        for (names) |name| try textfile.writeEntry(writer, name, "");
    }

    var rest: std.ArrayList([]const u8) = .empty;
    for (speech.entries, listed) |entry, taken| {
        if (!taken) try rest.append(arena, entry.name);
    }
    if (rest.items.len > 0) {
        std.mem.sort([]const u8, rest.items, {}, hog.nameOrder);
        try writer.writeByte('\n');
        try textfile.writeComment(writer, "Lines that no mission's script names");
        for (rest.items) |name| try textfile.writeEntry(writer, name, "");
    }
    return speech.entries.len;
}

/// The members of `speech` that the script of the mission `image` names and `listed` doesn't
/// have yet, in the order of the script's parts, marking each in `listed`. A script names a
/// speech file with a string it pushes, which the game looks up as `bigfile.memberName` has it.
fn scriptLines(arena: std.mem.Allocator, image: []const u8, speech: hog.Archive, listed: []bool) ![]const []const u8 {
    const mission: dte.Mission = try .parse(image);
    const code = try mission.script();
    var names: std.ArrayList([]const u8) = .empty;
    for (try mission.parts()) |part| {
        if (part.isEmpty()) continue;
        const listing = try dte.disassemble(arena, code, part.start()) orelse continue;
        for (listing.instructions) |instruction| {
            const pushed = switch (instruction.flow) {
                .inline_data => |bytes| std.mem.sliceTo(bytes, 0),
                else => continue,
            };
            var buffer: [game.bigfile.member_name_room]u8 = undefined;
            const member = game.bigfile.memberName(&buffer, pushed);
            const index = for (speech.entries, 0..) |entry, at| {
                if (std.ascii.eqlIgnoreCase(entry.name, member)) break at;
            } else continue;
            if (listed[index]) continue;
            listed[index] = true;
            try names.append(arena, speech.entries[index].name);
        }
    }
    return names.items;
}

test Command {
    const parsed = try Command.parse(&.{ "export", "game", "out" });
    try std.testing.expectEqualStrings("game", parsed.@"export".game);
    try std.testing.expectEqualStrings("out", parsed.@"export".out_dir);
    try std.testing.expectError(error.Usage, Command.parse(&.{ "export", "game" }));
}

test writeStrings {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // String 4 is missing, so the game never reads string 5 either.
    const strings = [_]?[]const u8{ null, "COCKPIT", " ", "one\ntwo", null, "NEVER READ" };
    const rsrc = try pe.testing.stringResources(arena, 0x3000, &strings);
    const bytes = try pe.testing.buildWith(arena, 0x10000000, &.{
        .{ .name = ".rsrc", .rva = 0x3000, .data = rsrc },
    }, &.{.{ .index = .resource, .rva = 0x3000, .size = @intCast(rsrc.len) }});

    var writer: Io.Writer.Allocating = .init(arena);
    try std.testing.expectEqual(3, try writeStrings(arena, &writer.writer, try .parse(bytes)));
    var entries: textfile.Entries = .of(writer.written());
    var buffer: [16]u8 = undefined;
    for ([_][]const u8{ "COCKPIT", " ", "one\ntwo" }, 1..) |text, id| {
        const entry = (try entries.next()).?;
        try std.testing.expectEqual(id, try std.fmt.parseInt(u16, entry.key, 10));
        try std.testing.expectEqualStrings(text, entry.text(&buffer));
    }
    try std.testing.expectEqual(null, try entries.next());
}

test writeNamed {
    var writer: Io.Writer.Allocating = .init(std.testing.allocator);
    defer writer.deinit();
    try writeNamed(&writer.writer);
    try std.testing.expect(std.mem.find(u8, writer.written(), "\nsettings.video.shadows = SHADOWS\n") != null);
    try std.testing.expect(std.mem.find(u8, writer.written(), "\nui.restart_to_apply = RESTART TO APPLY\n") != null);
}

test writeLines {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try hog.testing.write(arena, std.testing.io, tmp.dir, "msspeech.hog", &.{
        .{ .name = "ms_zeta_002", .data = "z" },
        .{ .name = "ms_dice22_001", .data = "d" },
        .{ .name = "ms_alpha_001", .data = "a" },
    });
    var speech: hog.Archive = try .open(arena, std.testing.io, tmp.dir, "msspeech.hog");
    defer speech.close(arena);

    // Without missions, every line is listed by its name, with no text.
    var writer: Io.Writer.Allocating = .init(arena);
    try std.testing.expectEqual(3, try writeLines(arena, &writer.writer, speech, &.{.{ .number = 1, .image = "not a mission" }}));
    const head = "# " ++ subtitles_head[0] ++ "\n# " ++ subtitles_head[1] ++ "\n# " ++ subtitles_head[2] ++ "\n";
    try std.testing.expectEqualStrings(head ++
        \\
        \\# Lines that no mission's script names
        \\ms_alpha_001 =
        \\ms_dice22_001 =
        \\ms_zeta_002 =
        \\
    , writer.written());
    // A file of names alone holds no entries, so a mod that ships it untouched changes nothing.
    var entries: textfile.Entries = .of(writer.written());
    try std.testing.expectEqual(null, try entries.next());
}

test "the lines a mission's script names come first, under the mission" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try hog.testing.write(arena, std.testing.io, tmp.dir, "msspeech.hog", &.{
        .{ .name = "ms_alpha_001", .data = "a" },
        .{ .name = "MS_DICE22_001", .data = "d" },
    });
    var speech: hog.Archive = try .open(arena, std.testing.io, tmp.dir, "msspeech.hog");
    defer speech.close(arena);

    // One part: it pushes a speech file's name twice, in the script's spelling, and the name of a
    // file that is no speech line, then returns.
    const push_string = [_]u8{@backingInt(dte.Opcode.push_string)};
    const line = "ms_dice22_001.ut\x00".*;
    const music = "battle.wav\x00".*;
    const code = push_string ++ [_]u8{line.len + 1} ++ line ++
        push_string ++ [_]u8{music.len + 1} ++ music ++
        push_string ++ [_]u8{line.len + 1} ++ line ++
        [_]u8{@backingInt(dte.Opcode.@"return")};
    const block = std.mem.toBytes(std.mem.nativeToLittle(u16, dte.BlockReader.header_len + code.len)) ++ code;
    // The directory counts the script in halfwords.
    const padding: [block.len % 2]u8 = @splat(0);
    const script = block ++ padding;
    var part: dte.Part = .blank;
    part.offset = 0;
    part.length = script.len / 2;
    var sections: dte.write.Sections = @splat(.{});
    dte.write.set(&sections, .script, script.len / 2, &script);
    dte.write.set(&sections, .parts, 1, std.mem.asBytes(&part));
    const image = try dte.write.write(arena, &sections, .{});

    var writer: Io.Writer.Allocating = .init(arena);
    try std.testing.expectEqual(2, try writeLines(arena, &writer.writer, speech, &.{.{ .number = 7, .image = image }}));
    try std.testing.expect(std.mem.endsWith(u8, writer.written(),
        \\
        \\# Mission 7
        \\MS_DICE22_001 =
        \\
        \\# Lines that no mission's script names
        \\ms_alpha_001 =
        \\
    ));
}
