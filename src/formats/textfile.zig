//! Text files: the game's text as plain UTF-8, one entry a line, for translators to edit
//! ([Text files](../../docs/formats/textfile.md)). `sltool text export` writes them
//! from a game's string modules and speech archive. The format is OpenReliant's own: the game
//! keeps its text in `LANGUAGE.DLL` and `ITACLANG.DLL`.
//!
//! ```text
//! # A comment.
//! 568 = Laser Cannon
//! 90 = " "
//! 1204 = The first line.\nThe second line.
//! ```
//!
//! An entry is a key, `=`, and a text. The key is a string's id or a speech line's name. Spaces
//! and tabs around the key and around the text don't count. A text in double quotes keeps the
//! spaces inside them, and an entry without a text stands for none, so that a translator can
//! leave a line open.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

/// What starts a comment, as the first character of a line that isn't a space or a tab.
pub const comment = '#';

/// What parts the key from the text: the first one of the line.
pub const separator = '=';

/// What a text is put between to keep the spaces at its ends.
pub const quote = '"';

/// What starts an escape in a text.
pub const escape = '\\';

/// The characters a text can't hold as they are, and the letter that stands for each after
/// `escape`.
pub const Escaped = enum(u8) {
    line_feed = '\n',
    carriage_return = '\r',
    tab = '\t',
    backslash = escape,

    pub fn letter(escaped: Escaped) u8 {
        return switch (escaped) {
            .line_feed => 'n',
            .carriage_return => 'r',
            .tab => 't',
            .backslash => escape,
        };
    }

    pub fn ofLetter(found: u8) ?Escaped {
        return for (std.enums.values(Escaped)) |escaped| {
            if (escaped.letter() == found) break escaped;
        } else null;
    }

    pub fn ofByte(byte: u8) ?Escaped {
        return std.enums.fromInt(Escaped, byte);
    }
};

/// The bytes that mark a file as UTF-8, which some editors put at its start.
const byte_order_mark = "\xEF\xBB\xBF";

const blanks = " \t";

/// Writes `words` as a comment line.
pub fn writeComment(writer: *Writer, words: []const u8) Writer.Error!void {
    try writer.print("{c} {s}\n", .{ comment, words });
}

/// Writes the entry of `key` with `text`, which is UTF-8. An empty text writes an entry without
/// one.
pub fn writeEntry(writer: *Writer, key: []const u8, text: []const u8) Writer.Error!void {
    try writer.print("{s} {c}", .{ key, separator });
    if (text.len == 0) return writer.writeByte('\n');
    const quoted = needsQuotes(text);
    try writer.writeByte(' ');
    if (quoted) try writer.writeByte(quote);
    for (text) |byte| {
        if (Escaped.ofByte(byte)) |escaped| {
            try writer.writeAll(&.{ escape, escaped.letter() });
        } else {
            try writer.writeByte(byte);
        }
    }
    if (quoted) try writer.writeByte(quote);
    try writer.writeByte('\n');
}

/// Whether `text` would read back changed without quotes: it starts or ends with a space, or
/// with a quote that the reader would take off.
fn needsQuotes(text: []const u8) bool {
    return isEdge(text[0]) or isEdge(text[text.len - 1]);
}

fn isEdge(byte: u8) bool {
    return byte == ' ' or byte == quote;
}

/// An entry as its line holds it.
pub const Entry = struct {
    key: []const u8,
    /// The text with its escapes, and without its quotes. Never empty.
    raw: []const u8,
    /// The line of the file the entry is on, from 1.
    line: usize,

    /// The text in `buffer`, which must hold at least `raw.len` bytes. An escape this format
    /// doesn't have stays as it is written.
    pub fn text(entry: Entry, buffer: []u8) []u8 {
        var length: usize = 0;
        var at: usize = 0;
        while (at < entry.raw.len) : (at += 1) {
            const byte = entry.raw[at];
            const escaped: ?Escaped = if (byte == escape and at + 1 < entry.raw.len) .ofLetter(entry.raw[at + 1]) else null;
            if (escaped) |found| {
                buffer[length] = @backingInt(found);
                at += 1;
            } else {
                buffer[length] = byte;
            }
            length += 1;
        }
        return buffer[0..length];
    }

    /// `text` in memory of its own.
    pub fn textAlloc(entry: Entry, gpa: Allocator) Allocator.Error![]u8 {
        const buffer = try gpa.alloc(u8, entry.raw.len);
        errdefer gpa.free(buffer);
        const read = entry.text(buffer);
        return gpa.realloc(buffer, read.len);
    }
};

pub const Error = error{
    /// A line that is neither blank nor a comment has no `=`. `Entries.line` says which.
    NoSeparator,
    /// A line has no key before its `=`.
    NoKey,
};

/// The entries of a text file, in order. Blank lines, comments and entries without a text are
/// passed over.
pub const Entries = struct {
    rest: []const u8,
    /// The line last read, from 1; 0 before the first.
    line: usize = 0,

    pub fn of(file: []const u8) Entries {
        return .{ .rest = if (std.mem.startsWith(u8, file, byte_order_mark)) file[byte_order_mark.len..] else file };
    }

    pub fn next(entries: *Entries) Error!?Entry {
        while (entries.rest.len > 0) {
            const end = std.mem.findScalar(u8, entries.rest, '\n') orelse entries.rest.len;
            const line = std.mem.trim(u8, entries.rest[0..end], blanks ++ "\r");
            entries.rest = entries.rest[@min(end + 1, entries.rest.len)..];
            entries.line += 1;
            if (line.len == 0 or line[0] == comment) continue;
            const split = std.mem.findScalar(u8, line, separator) orelse return error.NoSeparator;
            const key = std.mem.trimEnd(u8, line[0..split], blanks);
            if (key.len == 0) return error.NoKey;
            var raw = std.mem.trimStart(u8, line[split + 1 ..], blanks);
            if (raw.len >= 2 and raw[0] == quote and raw[raw.len - 1] == quote) raw = raw[1 .. raw.len - 1];
            if (raw.len == 0) continue;
            return .{ .key = key, .raw = raw, .line = entries.line };
        }
        return null;
    }
};

test writeEntry {
    var buffer: [256]u8 = undefined;
    var writer: Writer = .fixed(&buffer);
    try writeComment(&writer, "Guns");
    try writeEntry(&writer, "568", "Laser Cannon");
    try writeEntry(&writer, "90", " ");
    try writeEntry(&writer, "91", "");
    try writeEntry(&writer, "92", "one\ntwo\\three");
    try writeEntry(&writer, "93", "\"Viper\"");
    try std.testing.expectEqualStrings(
        \\# Guns
        \\568 = Laser Cannon
        \\90 = " "
        \\91 =
        \\92 = one\ntwo\\three
        \\93 = ""Viper""
        \\
    , writer.buffered());
}

test Entries {
    var entries: Entries = .of(byte_order_mark ++
        "# A comment, then a blank line.\r\n" ++
        "\r\n" ++
        "568 = Laser Cannon\r\n" ++
        "  ms_dice22_001=Działko = laser  \n" ++
        "91 =\n" ++
        "90 = \" \"\n" ++
        "92 = one\\ntwo\\\\three\\q\\");
    var buffer: [64]u8 = undefined;

    const first = (try entries.next()).?;
    try std.testing.expectEqualStrings("568", first.key);
    try std.testing.expectEqualStrings("Laser Cannon", first.text(&buffer));
    try std.testing.expectEqual(3, first.line);

    // Only the first `=` parts the key from the text, and UTF-8 passes through.
    const second = (try entries.next()).?;
    try std.testing.expectEqualStrings("ms_dice22_001", second.key);
    try std.testing.expectEqualStrings("Działko = laser", second.text(&buffer));

    // The entry without a text is passed over, and quotes keep a blank.
    const third = (try entries.next()).?;
    try std.testing.expectEqualStrings("90", third.key);
    try std.testing.expectEqualStrings(" ", third.text(&buffer));

    // An escape the format doesn't have, and a backslash at the end, stay as written.
    const fourth = (try entries.next()).?;
    try std.testing.expectEqualStrings("one\ntwo\\three\\q\\", fourth.text(&buffer));
    const owned = try fourth.textAlloc(std.testing.allocator);
    defer std.testing.allocator.free(owned);
    try std.testing.expectEqualStrings("one\ntwo\\three\\q\\", owned);
    try std.testing.expectEqual(null, try entries.next());

    var broken: Entries = .of("568 = Laser Cannon\nno separator here\n");
    _ = try broken.next();
    try std.testing.expectError(error.NoSeparator, broken.next());
    try std.testing.expectEqual(2, broken.line);
    var keyless: Entries = .of(" = text\n");
    try std.testing.expectError(error.NoKey, keyless.next());
}

test "every text reads back as it was written" {
    const texts = [_][]const u8{
        "Laser Cannon",
        " ",
        "  two spaces each side  ",
        "\"quoted\"",
        "\"",
        "ends with a quote\"",
        "a\\nb",
        "tab\there",
        "line\r\nbreak",
        "trailing backslash\\",
        "ż = ź",
        "\\",
    };
    var file: [1024]u8 = undefined;
    var writer: Writer = .fixed(&file);
    for (texts, 0..) |text, index| {
        var key: [8]u8 = undefined;
        try writeEntry(&writer, try std.fmt.bufPrint(&key, "{d}", .{index + 1}), text);
    }
    var entries: Entries = .of(writer.buffered());
    var buffer: [64]u8 = undefined;
    for (texts) |text| try std.testing.expectEqualStrings(text, (try entries.next()).?.text(&buffer));
    try std.testing.expectEqual(null, try entries.next());
}
