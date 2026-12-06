//! The words a menu shows, by reference: a game's string by its id, words as they are given, or
//! text of OpenReliant's own by a name, with the English it shows where nothing replaces it. A
//! translation gives its own text for a name, so the names are part of what mods rely on.
//!
//! **Improvement:** the original's menus write strings of its language table alone.

const std = @import("std");

/// Text of OpenReliant's own: the name a translation gives its text by, and the English.
pub const Named = struct {
    name: []const u8,
    english: []const u8,
};

pub const Ref = union(enum) {
    /// No words.
    none,
    /// Words as they are, such as a mod's own label.
    words: []const u8,
    /// A string of the game's language table, by its id.
    string: u32,
    /// Text of OpenReliant's own.
    named: Named,
    /// A string of the game's language table, with the English to show where the table lacks it
    /// or leaves it blank.
    fallback: Fallback,

    pub const Fallback = struct { string: u32, english: []const u8 };

    /// The game's string `id`, or `english` where the game has none.
    pub fn stringOr(id: u32, english: []const u8) Ref {
        return .{ .fallback = .{ .string = id, .english = english } };
    }

    /// OpenReliant's text `name`, which shows `english` where nothing replaces it.
    pub fn of(name: []const u8, english: []const u8) Ref {
        return .{ .named = .{ .name = name, .english = english } };
    }

    pub fn isNone(ref: Ref) bool {
        return switch (ref) {
            .none => true,
            .words => |words| words.len == 0,
            .string, .named, .fallback => false,
        };
    }
};

/// Where a game's words come from: its strings by their ids, and the text that replaces
/// OpenReliant's own by its name.
pub const Source = struct {
    context: *const anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// The game's string `id`; empty for one it lacks.
        string: *const fn (context: *const anyopaque, id: u32) []const u8,
        /// The text that replaces the one named `name`; null for none.
        named: *const fn (context: *const anyopaque, name: []const u8) ?[]const u8,
    };

    /// The words `ref` stands for.
    pub fn words(source: Source, ref: Ref) []const u8 {
        return switch (ref) {
            .none => "",
            .words => |given| given,
            .string => |id| source.vtable.string(source.context, id),
            .named => |named| source.vtable.named(source.context, named.name) orelse named.english,
            .fallback => |fallback| {
                const found = source.vtable.string(source.context, fallback.string);
                return if (std.mem.trim(u8, found, " \t\r\n").len == 0) fallback.english else found;
            },
        };
    }

    /// The words `ref` stands for with `parts` in their places, written into `buffer`: see `fill`.
    pub fn filled(source: Source, buffer: []u8, ref: Ref, parts: []const []const u8) []const u8 {
        return fill(buffer, source.words(ref), parts);
    }

    /// A source with no strings and nothing replaced, which shows the English.
    pub const english: Source = .{ .context = undefined, .vtable = &.{ .string = noString, .named = noName } };

    fn noString(_: *const anyopaque, _: u32) []const u8 {
        return "";
    }

    fn noName(_: *const anyopaque, _: []const u8) ?[]const u8 {
        return null;
    }
};

/// The most parts a text has places for: `{1}` to `{9}`.
pub const most_parts = 9;

/// `template` with each place `{1}` to `{9}` replaced by the part of that number, written into
/// `buffer`. A translation moves the places to where its language wants them. A place with no part
/// is left out, anything else between braces stays as it is, and words that don't fit in `buffer`
/// are cut off at its end.
pub fn fill(buffer: []u8, template: []const u8, parts: []const []const u8) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    var rest = template;
    while (rest.len > 0) {
        if (rest.len >= 3 and rest[0] == '{' and rest[2] == '}' and rest[1] >= '1' and rest[1] <= '0' + most_parts) {
            const at = rest[1] - '1';
            if (at < parts.len) writer.writeAll(parts[at]) catch break;
            rest = rest[3..];
            continue;
        }
        const next = std.mem.findScalarPos(u8, rest, 1, '{') orelse rest.len;
        writer.writeAll(rest[0..next]) catch break;
        rest = rest[next..];
    }
    return writer.buffered();
}

test fill {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("MISSION 2 OF 3", fill(&buffer, "MISSION {1} OF {2}", &.{ "2", "3" }));
    // A translation puts the parts in its own order, and can leave one out.
    try std.testing.expectEqualStrings("3: 2", fill(&buffer, "{2}: {1}", &.{ "2", "3" }));
    try std.testing.expectEqualStrings("FROM A MOD", fill(&buffer, "FROM {1}", &.{ "A MOD", "UNUSED" }));
    // A place with no part is left out, and other braces stay.
    try std.testing.expectEqualStrings("A  {x} {0}", fill(&buffer, "A {3} {x} {0}", &.{"1"}));
    try std.testing.expectEqualStrings("{", fill(&buffer, "{", &.{}));
    // A translation's text for the name is the one filled.
    try std.testing.expectEqualStrings("FROM X", Source.english.filled(&buffer, .of("a.from", "FROM {1}"), &.{"X"}));
}

/// Whether `name` can name a text: lower-case letters, digits and underscores in parts joined by
/// full stops, starting with a letter, so that no name reads as a string's id.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or !std.ascii.isLower(name[0])) return false;
    var last: u8 = '.';
    for (name) |character| {
        const part = std.ascii.isLower(character) or std.ascii.isDigit(character) or character == '_';
        if (!part and !(character == '.' and last != '.')) return false;
        last = character;
    }
    return last != '.';
}

/// Every text `Namespace` declares: its public declarations that are a `Ref`, in the order they
/// are declared. A screen keeps its own text in one such namespace, so that a game's list of named
/// text comes from the screens' declarations.
pub fn refsIn(comptime Namespace: type) []const Ref {
    comptime {
        var found: []const Ref = &.{};
        for (@typeInfo(Namespace).@"struct".decl_names) |name| {
            const declared = @field(Namespace, name);
            if (@TypeOf(declared) == Ref) found = found ++ [_]Ref{declared};
        }
        return found;
    }
}

test refsIn {
    const screen = struct {
        pub const title: Ref = .of("screen.title", "TITLE");
        pub const rows = 3;
        pub const leave: Ref = .{ .string = 0x10 };
    };
    const refs = comptime refsIn(screen);
    try std.testing.expectEqual(2, refs.len);
    try std.testing.expectEqualStrings("screen.title", refs[0].named.name);
}

/// The named text among `refs`, each name once, in the order they come. A name given two
/// different English texts fails the build.
pub fn namedOf(comptime refs: []const Ref) []const Named {
    comptime {
        // Room to compare each name with those before it.
        @setEvalBranchQuota(1000 + 200 * refs.len * refs.len);
        var found: []const Named = &.{};
        refs: for (refs) |ref| {
            const named = switch (ref) {
                .named => |named| named,
                .none, .words, .string, .fallback => continue,
            };
            if (!validName(named.name)) @compileError("the text name " ++ named.name ++ " is not a name");
            for (found) |before| if (std.mem.eql(u8, before.name, named.name)) {
                if (!std.mem.eql(u8, before.english, named.english)) @compileError("the text " ++ named.name ++ " has two English texts");
                continue :refs;
            };
            found = found ++ [_]Named{named};
        }
        return found;
    }
}

test Source {
    const source: Source = .english;
    try std.testing.expectEqualStrings("", source.words(.none));
    try std.testing.expectEqualStrings("AS GIVEN", source.words(.{ .words = "AS GIVEN" }));
    try std.testing.expectEqualStrings("SHADOWS", source.words(.of("settings.video.shadows", "SHADOWS")));
    // A translation's text replaces the English, by the name.
    const Polish = struct {
        fn string(_: *const anyopaque, id: u32) []const u8 {
            return if (id == 7) "LASER" else "";
        }
        fn named(_: *const anyopaque, name: []const u8) ?[]const u8 {
            return if (std.mem.eql(u8, name, "settings.video.shadows")) "CIENIE" else null;
        }
    };
    const polish: Source = .{ .context = undefined, .vtable = &.{ .string = Polish.string, .named = Polish.named } };
    try std.testing.expectEqualStrings("CIENIE", polish.words(.of("settings.video.shadows", "SHADOWS")));
    try std.testing.expectEqualStrings("BLOOM", polish.words(.of("settings.video.bloom", "BLOOM")));
    try std.testing.expectEqualStrings("LASER", polish.words(.{ .string = 7 }));
    // A string the game lacks shows the English given with it.
    try std.testing.expectEqualStrings("LASER", polish.words(.stringOr(7, "A LASER")));
    try std.testing.expectEqualStrings("A MISSILE", polish.words(.stringOr(8, "A MISSILE")));
}

test validName {
    try std.testing.expect(validName("settings.video.hdr_white"));
    try std.testing.expect(!validName("5000"));
    try std.testing.expect(!validName("settings..video"));
    try std.testing.expect(!validName("settings.video."));
    try std.testing.expect(!validName("Settings"));
    try std.testing.expect(!validName(""));
}

test namedOf {
    const named = comptime namedOf(&.{ .of("a.one", "ONE"), .{ .string = 3 }, .of("a.two", "TWO"), .of("a.one", "ONE"), .none });
    try std.testing.expectEqual(2, named.len);
    try std.testing.expectEqualStrings("a.two", named[1].name);
}
