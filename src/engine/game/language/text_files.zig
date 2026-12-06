//! The text the mods give in text files ([Text files](../../../../docs/formats/textfile.md)),
//! which is laid over the game's strings, so that a translation is a mod of text files alone. A
//! mod names its files in its manifest's `[Text]` section (`mods.Text`).
//!
//! **Improvement:** the original has its text in `LANGUAGE.DLL` and `ITACLANG.DLL` alone.

const std = @import("std");
const Allocator = std.mem.Allocator;

const textfile = @import("../../../formats/textfile.zig");
const ui = @import("../../ui.zig");
const bigfile = @import("../bigfile.zig");
const mods = @import("../bigfile/mods.zig");
const language = @import("../language.zig");

const log = std.log.scoped(.mods);

/// A mod's text file, read.
pub const File = struct {
    mod: *const mods.Mod,
    kind: mods.Text,
    /// Its name in the mod, as the manifest gives it.
    name: []const u8,
    /// Its bytes, which are UTF-8.
    bytes: []const u8,
};

/// The text files of the mods that are on, in load order.
pub const Files = struct {
    list: []const File = &.{},

    /// Reads every text file the mods of `loaded` name, into `arena`. A file a mod names and
    /// doesn't have, or one that isn't UTF-8, is left out, and the log says so.
    pub fn read(arena: Allocator, loaded: []const mods.Mod) Allocator.Error!Files {
        var list: std.ArrayList(File) = .empty;
        for (loaded) |*mod| for (std.enums.values(mods.Text)) |kind| {
            const name = mod.textFile(kind) orelse continue;
            const bytes = mod.readFile(arena, name) catch |err| switch (err) {
                error.OutOfMemory => |oom| return oom,
                else => {
                    log.warn("{s}: can't read the text file {s}: {t}", .{ mod.name, name, err });
                    continue;
                },
            } orelse {
                log.warn("{s}: {s} names the text file {s}, which the mod doesn't have", .{ mod.name, mods.manifest_name, name });
                continue;
            };
            if (!std.unicode.utf8ValidateSlice(bytes)) {
                log.warn("{s}: the text file {s} isn't UTF-8, so its text is left out", .{ mod.name, name });
                continue;
            }
            try list.append(arena, .{ .mod = mod, .kind = kind, .name = name, .bytes = bytes });
        };
        return .{ .list = list.items };
    }

    /// The code page the files' text needs (`language.Page.ofText`), which the game's page is
    /// raised to (`language.Page.with`): the Western one where there are no files.
    pub fn page(files: Files) language.Page {
        var needed: language.Page = .western;
        for (files.list) |file| {
            var entries: textfile.Entries = .of(file.bytes);
            // A line that isn't an entry is passed over here, and reported as the file is applied.
            while (true) {
                const entry = entries.next() catch continue orelse break;
                needed = needed.with(.ofText(entry.raw));
            }
        }
        return needed;
    }

    /// Lays the text of the files of `kind` over `strings`, the game's strings of that kind in
    /// the page `in`, where string id 1 is at index 0. Each entry replaces the string of its id,
    /// and a later mod's entry replaces an earlier mod's. The new strings are made in `arena`.
    ///
    /// An entry that can't be used is passed over, and the log names its mod, file and line: a
    /// line that isn't an entry, a key that isn't the id of one of the game's strings, and a text
    /// with a letter the page lacks, which is still used, with a question mark for the letter. An
    /// entry of the game's strings whose key is a name is OpenReliant's own text (`named`).
    pub fn apply(files: Files, arena: Allocator, kind: mods.Text, in: language.Page, strings: [][]const u8) Allocator.Error!void {
        for (files.list) |file| {
            if (file.kind != kind) continue;
            var replaced: usize = 0;
            var entries: textfile.Entries = .of(file.bytes);
            while (true) {
                const entry = entries.next() catch |err| {
                    log.warn("{s}: {s}:{d}: {s}", .{ file.mod.name, file.name, entries.line, switch (err) {
                        error.NoSeparator => "expected an id, =, and a text",
                        error.NoKey => "expected an id before the =",
                    } });
                    continue;
                } orelse break;
                if (kind == .strings and ui.text.validName(entry.key)) continue;
                const id = std.fmt.parseInt(usize, entry.key, 10) catch 0;
                if (id == 0 or id > strings.len) {
                    log.warn("{s}: {s}:{d}: the game has no string {s}", .{ file.mod.name, file.name, entry.line, entry.key });
                    continue;
                }
                const text = try entry.textAlloc(arena);
                const encoded = encode(in, text);
                if (encoded.lost > 0) log.warn("{s}: {s}:{d}: the {t} code page lacks {d} of the text's letters, which show as ?", .{ file.mod.name, file.name, entry.line, in, encoded.lost });
                if (encoded.cut) log.warn("{s}: {s}:{d}: the text is cut to the {d} characters the game reads of a string", .{ file.mod.name, file.name, entry.line, language.max_length });
                strings[id - 1] = encoded.text;
                replaced += 1;
            }
            log.info("{s}: {s} gives {d} of {s}", .{ file.mod.name, file.name, replaced, switch (kind) {
                .strings => "the game's strings",
                .itac => "the ITAC's strings",
                .subtitles => "the speech lines",
            } });
        }
    }

    /// The text the files of the game's strings give for OpenReliant's own text, in the page `in`,
    /// made in `arena`: the entries whose key is one of the names in `known` (`ui.text.Named`). A
    /// later mod's entry replaces an earlier mod's. The log names an entry whose name OpenReliant
    /// has no text for.
    pub fn named(files: Files, arena: Allocator, in: language.Page, known: []const ui.text.Named) Allocator.Error![]const language.Language.Named {
        var given: std.ArrayList(language.Language.Named) = .empty;
        for (files.list) |file| {
            if (file.kind != .strings) continue;
            var replaced: usize = 0;
            var entries: textfile.Entries = .of(file.bytes);
            // A line that isn't an entry is passed over here, and reported as the file's strings
            // are applied.
            entries: while (true) {
                const entry = entries.next() catch continue orelse break;
                if (!ui.text.validName(entry.key)) continue;
                const name = for (known) |each| {
                    if (std.mem.eql(u8, each.name, entry.key)) break each.name;
                } else {
                    log.warn("{s}: {s}:{d}: OpenReliant has no text named {s}", .{ file.mod.name, file.name, entry.line, entry.key });
                    continue;
                };
                const text = try entry.textAlloc(arena);
                if (text.len == 0) continue;
                const encoded = encode(in, text);
                if (encoded.lost > 0) log.warn("{s}: {s}:{d}: the {t} code page lacks {d} of the text's letters, which show as ?", .{ file.mod.name, file.name, entry.line, in, encoded.lost });
                replaced += 1;
                for (given.items) |*before| if (std.mem.eql(u8, before.name, name)) {
                    before.text = encoded.text;
                    continue :entries;
                };
                try given.append(arena, .{ .name = name, .text = encoded.text });
            }
            if (replaced > 0) log.info("{s}: {s} gives {d} of OpenReliant's own texts", .{ file.mod.name, file.name, replaced });
        }
        return given.items;
    }

    /// The text of the speech lines the files give (`mods.Text.subtitles`), in the page `in`, made
    /// in `arena`. A later mod's line replaces an earlier mod's. A line that isn't an entry is
    /// passed over, and so is a text with a letter the page lacks, as `apply` does both.
    ///
    /// An entry whose name holds `Subtitles.cue_mark` is a cue of a movie's instead
    /// (`Subtitles.movies`): the movie's file name, the mark, and when its text shows.
    pub fn subtitles(files: Files, arena: Allocator, in: language.Page) Allocator.Error!Subtitles {
        var made: Subtitles = .none;
        var cues: std.StringHashMapUnmanaged(std.ArrayList(Subtitles.Cue)) = .empty;
        for (files.list) |file| {
            if (file.kind != .subtitles) continue;
            var given: usize = 0;
            var entries: textfile.Entries = .of(file.bytes);
            while (true) {
                const entry = entries.next() catch {
                    log.warn("{s}: {s}:{d}: expected a line's name, =, and a text", .{ file.mod.name, file.name, entries.line });
                    continue;
                } orelse break;
                const encoded = encode(in, try entry.textAlloc(arena));
                if (encoded.lost > 0) log.warn("{s}: {s}:{d}: the {t} code page lacks {d} of the text's letters, which show as ?", .{ file.mod.name, file.name, entry.line, in, encoded.lost });
                const key = try std.ascii.allocLowerString(arena, entry.key);
                if (std.mem.findScalar(u8, key, Subtitles.cue_mark)) |mark| {
                    const span = Subtitles.Span.parse(key[mark + 1 ..]) orelse {
                        log.warn("{s}: {s}:{d}: expected a time in seconds after the {c}, such as 4.5 or 4.5-7", .{ file.mod.name, file.name, entry.line, Subtitles.cue_mark });
                        continue;
                    };
                    const listed = try cues.getOrPut(arena, key[0..mark]);
                    if (!listed.found_existing) listed.value_ptr.* = .empty;
                    // A later mod's cue at the same time replaces an earlier mod's.
                    for (listed.value_ptr.items) |*cue| {
                        if (cue.span.from == span.from) {
                            cue.* = .{ .span = span, .text = encoded.text };
                            break;
                        }
                    } else try listed.value_ptr.append(arena, .{ .span = span, .text = encoded.text });
                } else {
                    try made.lines.put(arena, key, encoded.text);
                }
                given += 1;
            }
            log.info("{s}: {s} gives the text of {d} speech lines and movie cues", .{ file.mod.name, file.name, given });
        }
        var listed = cues.iterator();
        while (listed.next()) |movie| {
            std.mem.sortUnstable(Subtitles.Cue, movie.value_ptr.items, {}, Subtitles.Cue.before);
            try made.movies.put(arena, movie.key_ptr.*, movie.value_ptr.items);
        }
        return made;
    }
};

/// What the mods' text files say is said in the speech lines (`mods.Text.subtitles`), which the
/// display shows while a line plays (`radio.Radio.subtitle`). The driver sets it as the game
/// starts, like the game's page (`language.page`), so that every radio finds it.
///
/// **Improvement:** the original shows no text for what is said.
pub var subtitles: Subtitles = .none;

/// The text of the speech lines, by a line's name.
pub const Subtitles = struct {
    /// Each line's text in the game's page, by the name of its member of the speech archive in
    /// lower case.
    lines: std.StringHashMapUnmanaged([]const u8) = .empty,
    /// The cues of the movies, each movie's in the order they show, by the movie's file name in
    /// lower case, such as `new_m01.bik`. A mod gives one as an entry named after the movie, then
    /// `cue_mark`, then its `Span`: `new_m01.bik@4.78-7.12 = From now on...`.
    movies: std.StringHashMapUnmanaged([]const Cue) = .empty,

    pub const none: Subtitles = .{};

    /// What parts a movie's name from the time of its cue, in an entry's name.
    pub const cue_mark = '@';

    /// When a movie's cue shows, in milliseconds from the movie's first frame: from `from`, up to
    /// `to`, or up to the next cue where it gives no end.
    pub const Span = struct {
        from: u32,
        to: ?u32 = null,

        /// The span `text` writes in seconds, such as `4.78` or `4.78-7.12`; null for one that
        /// isn't, or that ends before it starts.
        pub fn parse(text: []const u8) ?Span {
            const dash = std.mem.findScalar(u8, text, '-');
            const from = milliseconds(text[0 .. dash orelse text.len]) orelse return null;
            const to = if (dash) |at| milliseconds(text[at + 1 ..]) orelse return null else null;
            if (to) |end| if (end < from) return null;
            return .{ .from = from, .to = to };
        }

        fn milliseconds(text: []const u8) ?u32 {
            const seconds = std.fmt.parseFloat(f64, std.mem.trim(u8, text, " \t")) catch return null;
            if (!(seconds >= 0 and seconds < 1e6)) return null;
            return @intFromFloat(@round(seconds * 1000));
        }
    };

    /// A movie's cue: what shows, when.
    pub const Cue = struct {
        span: Span,
        text: []const u8,

        fn before(_: void, a: Cue, b: Cue) bool {
            return a.span.from < b.span.from;
        }
    };

    /// The text the movie `name`, such as `new_m01.bik`, shows `at` milliseconds from its first
    /// frame: its last cue that has started and not ended; null where none shows, or no mod gives
    /// the movie cues. A path before the name doesn't count, nor its case.
    pub fn cue(held: Subtitles, name: []const u8, at: u64) ?[]const u8 {
        if (held.movies.count() == 0) return null;
        const file = if (std.mem.findScalarLast(u8, name, '\\')) |slash| name[slash + 1 ..] else name;
        var lowered: [bigfile.member_name_room]u8 = undefined;
        if (file.len > lowered.len) return null;
        const cues = held.movies.get(std.ascii.lowerString(&lowered, file)) orelse return null;
        var shown: ?[]const u8 = null;
        for (cues, 0..) |each, index| {
            if (each.span.from > at) break;
            const to: u64 = each.span.to orelse if (index + 1 < cues.len) cues[index + 1].span.from else std.math.maxInt(u64);
            shown = if (at < to and each.text.len > 0) each.text else null;
        }
        return shown;
    }

    /// What parts a line's text into the pieces shown one after the other (`part`).
    pub const part_separator = '|';

    /// The text of the line whose speech file a script or the game names `speech`, such as
    /// `ms_dice22_001.ut`, looked up as the game looks the file up (`bigfile.memberName`); null
    /// where no mod gives one.
    pub fn of(held: Subtitles, speech: []const u8) ?[]const u8 {
        if (held.lines.count() == 0) return null;
        var member: [bigfile.member_name_room]u8 = undefined;
        var lowered: [bigfile.member_name_room]u8 = undefined;
        return held.lines.get(std.ascii.lowerString(&lowered, bigfile.memberName(&member, speech)));
    }

    /// The piece of `text` shown `elapsed` ticks into a line of `length` ticks, without the blanks
    /// at its ends; empty for a text of blanks. A text without `part_separator` is one piece. Each piece of one with it shows for a share of the line
    /// equal to its share of the letters, so that a longer sentence stays longer.
    pub fn part(text: []const u8, elapsed: i32, length: i32) []const u8 {
        var letters: usize = 0;
        var pieces = std.mem.splitScalar(u8, text, part_separator);
        while (pieces.next()) |piece| letters += trimmed(piece).len;
        if (letters == 0) return "";

        // A line of no length shows its first piece.
        const whole: i32 = @max(length, 1);
        const reached = @as(u64, @intCast(std.math.clamp(elapsed, 0, whole))) * letters / @as(u64, @intCast(whole));
        var shown: usize = 0;
        var last: []const u8 = "";
        pieces.reset();
        while (pieces.next()) |piece| {
            const words = trimmed(piece);
            if (words.len == 0) continue;
            last = words;
            shown += words.len;
            if (reached < shown) return words;
        }
        return last;
    }

    fn trimmed(piece: []const u8) []const u8 {
        return std.mem.trim(u8, piece, " \t");
    }
};

const Encoded = struct {
    text: []const u8,
    /// How many of its characters the page lacks, each of which became a question mark.
    lost: usize,
    /// Whether it was longer than the game reads of a string (`language.max_length`).
    cut: bool,
};

/// `text`, which is UTF-8, in the page `in`, written over its own bytes: a character takes one
/// byte in a page, and at least one in UTF-8.
fn encode(in: language.Page, text: []u8) Encoded {
    var points = (std.unicode.Utf8View.init(text) catch unreachable).iterator();
    var length: usize = 0;
    var lost: usize = 0;
    while (points.nextCodepoint()) |point| {
        if (length == language.max_length) return .{ .text = text[0..length], .lost = lost, .cut = true };
        if (!in.holds(point)) lost += 1;
        text[length] = in.fromUnit(std.math.cast(u16, point) orelse '?');
        length += 1;
    }
    return .{ .text = text[0..length], .lost = lost, .cut = false };
}

test encode {
    var polish = "Działko ż".*;
    const central = encode(.central_european, &polish);
    try std.testing.expectEqualStrings("Dzia\xB3ko \xBF", central.text);
    try std.testing.expectEqual(0, central.lost);
    // The Western page has neither letter. A question mark of the text's own is no loss.
    var western = "Działko ż?".*;
    const lossy = encode(.western, &western);
    try std.testing.expectEqualStrings("Dzia?ko ??", lossy.text);
    try std.testing.expectEqual(2, lossy.lost);
    try std.testing.expect(!lossy.cut);

    var long: [language.max_length + 2]u8 = @splat('a');
    const cut = encode(.western, &long);
    try std.testing.expectEqual(language.max_length, cut.text.len);
    try std.testing.expect(cut.cut);
}

test Files {
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "mods/a-english");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/a-english/mod.ini", .data = "[Text]\nStrings=strings.txt\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/a-english/strings.txt", .data = "1 = Laser\n2 = Shield\n" });
    try tmp.dir.createDirPath(io, "mods/b-polski");
    try tmp.dir.writeFile(io, .{
        .sub_path = "mods/b-polski/mod.ini",
        .data = "[Text]\nstrings=Strings.TXT\nItac=itac.txt\nSubtitles=missing.txt\n",
    });
    try tmp.dir.writeFile(io, .{
        .sub_path = "mods/b-polski/strings.txt",
        .data = "# Polish\n2 = Działko\n3 =\nnot an entry\n9 = No such string\nsettings.video.shadows = CIENIE\nsettings.video.bloom =\nsettings.video.gone = NIC\n",
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/b-polski/itac.txt", .data = "1 = \" \"\n" });

    var loaded: mods.Mods = try .open(arena, io, tmp.dir, null);
    defer loaded.close(arena);
    // A text file belongs to its mod, so it replaces no game file of its name.
    try std.testing.expect(!loaded.has("strings.txt"));
    try std.testing.expect(!loaded.has("itac.txt"));

    // The file a mod names and doesn't have is left out.
    const files: Files = try .read(arena, loaded.list);
    try std.testing.expectEqual(3, files.list.len);
    // The Polish letter takes the game to the Central European page.
    try std.testing.expectEqual(.central_european, files.page());
    try std.testing.expectEqual(.western, (Files{}).page());

    // A later mod's entry wins, an entry without a text changes nothing, and neither does one for
    // a string the game lacks.
    var strings = [_][]const u8{ "one", "two", "three" };
    try files.apply(arena, .strings, .central_european, &strings);
    try std.testing.expectEqualStrings("Laser", strings[0]);
    try std.testing.expectEqualStrings("Dzia\xB3ko", strings[1]);
    try std.testing.expectEqualStrings("three", strings[2]);
    // An entry with a name gives OpenReliant's own text of that name; one without a text gives
    // none, and neither does a name OpenReliant has no text for.
    const known = [_]ui.text.Named{ .{ .name = "settings.video.shadows", .english = "SHADOWS" }, .{ .name = "settings.video.bloom", .english = "BLOOM" } };
    const own = try files.named(arena, .central_european, &known);
    try std.testing.expectEqual(1, own.len);
    try std.testing.expectEqualStrings("settings.video.shadows", own[0].name);
    try std.testing.expectEqualStrings("CIENIE", own[0].text);
    var itac = [_][]const u8{"ITAC"};
    try files.apply(arena, .itac, .central_european, &itac);
    try std.testing.expectEqualStrings(" ", itac[0]);
}

test Subtitles {
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "mods/a-english");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/a-english/mod.ini", .data = "[Text]\nSubtitles=subtitles.txt\n" });
    try tmp.dir.writeFile(io, .{
        .sub_path = "mods/a-english/subtitles.txt",
        .data = "MS_DICE22_001 = Stay close.\nms_moo_002 = Launch when ready.\nms_open_003 =\n",
    });
    try tmp.dir.createDirPath(io, "mods/b-polski");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/b-polski/mod.ini", .data = "[Text]\nSubtitles=napisy.txt\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/b-polski/napisy.txt", .data = "ms_dice22_001 = Trzymaj si\u{119}.\n" });

    var loaded: mods.Mods = try .open(arena, io, tmp.dir, null);
    defer loaded.close(arena);
    const files: Files = try .read(arena, loaded.list);
    const held = try files.subtitles(arena, files.page());

    // A line is found as the game names its file, whatever the case, and a later mod's text wins.
    try std.testing.expectEqualStrings("Trzymaj si\xEA.", held.of("ms_dice22_001.ut").?);
    try std.testing.expectEqualStrings("Launch when ready.", held.of("ms_speech\\MS_MOO_002.ut").?);
    // A line left open, and one no mod names, have no text.
    try std.testing.expectEqual(null, held.of("ms_open_003.ut"));
    try std.testing.expectEqual(null, held.of("ms_other_001.ut"));
    try std.testing.expectEqual(null, Subtitles.none.of("ms_dice22_001.ut"));
}

test "Subtitles.cue" {
    const io = std.testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "mods/a-english");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/a-english/mod.ini", .data = "[Text]\nSubtitles=subtitles.txt\n" });
    // Cues in any order, one without an end, and one with a bad time.
    try tmp.dir.writeFile(io, .{
        .sub_path = "mods/a-english/subtitles.txt",
        .data = "New_M01.bik@4.5-7 = Second.\nnew_m01.bik@0 = First.\nnew_m01.bik@9 =\nnew_m01.bik@x = Bad.\nms_moo_002 = Line.\n",
    });
    try tmp.dir.createDirPath(io, "mods/b-later");
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/b-later/mod.ini", .data = "[Text]\nSubtitles=subtitles.txt\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "mods/b-later/subtitles.txt", .data = "new_m01.bik@4.5-8 = Replaced.\n" });

    var loaded: mods.Mods = try .open(arena, io, tmp.dir, null);
    defer loaded.close(arena);
    const files: Files = try .read(arena, loaded.list);
    const held = try files.subtitles(arena, files.page());

    // A cue without an end shows up to the next cue.
    try std.testing.expectEqualStrings("First.", held.cue("new_m01.bik", 0).?);
    try std.testing.expectEqualStrings("First.", held.cue("NEW_M01.BIK", 4499).?);
    // A later mod's cue at the same time wins, up to its own end.
    try std.testing.expectEqualStrings("Replaced.", held.cue("movies\\new_m01.bik", 4500).?);
    try std.testing.expectEqualStrings("Replaced.", held.cue("new_m01.bik", 7999).?);
    try std.testing.expectEqual(null, held.cue("new_m01.bik", 8000));
    try std.testing.expectEqual(null, held.cue("new_m01.bik", 60000));
    try std.testing.expectEqual(null, held.cue("new_m02.bik", 0));
    // Cues aren't speech lines, and speech lines aren't cues.
    try std.testing.expectEqual(null, held.of("new_m01.bik"));
    try std.testing.expectEqualStrings("Line.", held.of("ms_moo_002.ut").?);
    try std.testing.expectEqual(null, Subtitles.none.cue("new_m01.bik", 0));
}

test "Subtitles.Span.parse" {
    try std.testing.expectEqual(Subtitles.Span{ .from = 4780 }, Subtitles.Span.parse("4.78").?);
    try std.testing.expectEqual(Subtitles.Span{ .from = 4780, .to = 7120 }, Subtitles.Span.parse("4.78-7.12").?);
    try std.testing.expectEqual(null, Subtitles.Span.parse("7-4"));
    try std.testing.expectEqual(null, Subtitles.Span.parse("4.78-"));
    try std.testing.expectEqual(null, Subtitles.Span.parse(""));
    try std.testing.expectEqual(null, Subtitles.Span.parse("nan"));
}

test "Subtitles.part" {
    // One piece shows for the whole line.
    try std.testing.expectEqualStrings("Stay close.", Subtitles.part("Stay close.", 0, 100));
    try std.testing.expectEqualStrings("Stay close.", Subtitles.part(" Stay close. ", 99, 100));
    // Two pieces of 4 and 12 letters share the line as 1 to 3.
    const text = "Now. | Break right.";
    try std.testing.expectEqualStrings("Now.", Subtitles.part(text, 0, 160));
    try std.testing.expectEqualStrings("Now.", Subtitles.part(text, 39, 160));
    try std.testing.expectEqualStrings("Break right.", Subtitles.part(text, 40, 160));
    try std.testing.expectEqualStrings("Break right.", Subtitles.part(text, 160, 160));
    // A time outside the line, a line of no length, and empty pieces.
    try std.testing.expectEqualStrings("Now.", Subtitles.part(text, -5, 160));
    try std.testing.expectEqualStrings("Break right.", Subtitles.part(text, 500, 160));
    try std.testing.expectEqualStrings("Now.", Subtitles.part(text, 0, 0));
    try std.testing.expectEqualStrings("Go.", Subtitles.part("| Go. |", 0, 10));
    try std.testing.expectEqualStrings("", Subtitles.part(" | ", 0, 10));
}
