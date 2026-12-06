//! A struct's fields as a page's values, so that a struct of settings is the one list of them: a
//! page's rows read and write the fields by their names, and the fields' defaults are the rows'.
//! A boolean field is a toggle's value, an enum's is the name of its tag, and a number's is a
//! number. A field of another type is converted by a codec the game gives.

const std = @import("std");

const page = @import("page.zig");
const Value = page.Value;

/// The value of a boolean, an enum or a number; null for an enum's value that has no name.
pub fn valueOf(given: anytype) ?Value {
    return switch (@typeInfo(@TypeOf(given))) {
        .bool => .{ .boolean = given },
        .@"enum" => .{ .text = std.enums.tagName(@TypeOf(given), given) orelse return null },
        .int, .float => .{ .number = std.math.lossyCast(f64, given) },
        else => @compileError("no value for a " ++ @typeName(@TypeOf(given)) ++ " without a codec"),
    };
}

/// `value` as a `T`; null where it doesn't suit it.
pub fn into(comptime T: type, value: Value) ?T {
    switch (@typeInfo(T)) {
        .bool => return if (value == .boolean) value.boolean else null,
        .@"enum" => return if (value == .text) std.meta.stringToEnum(T, value.text) else null,
        .int => {
            if (value != .number or !std.math.isFinite(value.number)) return null;
            const whole = @round(value.number);
            if (whole < std.math.minInt(T) or whole > std.math.maxInt(T)) return null;
            return @intFromFloat(whole);
        },
        .float => return if (value == .number) @floatCast(value.number) else null,
        else => @compileError("no " ++ @typeName(T) ++ " from a value without a codec"),
    }
}

/// The fields of `S` as values. `Codecs` holds, under a field's name, a namespace with `value`,
/// the field as a value, and `from`, a value as the field or null where it doesn't suit, for each
/// field whose type has no value of its own.
pub fn Fields(comptime S: type, comptime Codecs: type) type {
    return struct {
        const names = @typeInfo(S).@"struct".field_names;
        /// Room to compare every field's name with a key at compile time.
        const comptime_quota = 100_000;

        fn Field(comptime name: []const u8) type {
            return @FieldType(S, name);
        }

        fn valueOfField(comptime name: []const u8, given: Field(name)) ?Value {
            return if (@hasDecl(Codecs, name)) @field(Codecs, name).value(given) else valueOf(given);
        }

        fn fieldOf(comptime name: []const u8, value: Value) ?Field(name) {
            return if (@hasDecl(Codecs, name)) @field(Codecs, name).from(value) else into(Field(name), value);
        }

        /// Whether `key` names a field.
        pub fn has(key: []const u8) bool {
            @setEvalBranchQuota(comptime_quota);
            inline for (names) |name| if (std.mem.eql(u8, key, name)) return true;
            return false;
        }

        /// The value of the field `key` of `from`; null for a key that names no field.
        pub fn get(from: S, key: []const u8) ?Value {
            inline for (names) |name| if (std.mem.eql(u8, key, name)) return valueOfField(name, @field(from, name));
            return null;
        }

        /// Sets the field `key` of `to` to `value`, where it suits the field. Whether that changed
        /// it.
        pub fn set(to: *S, key: []const u8, value: Value) bool {
            inline for (names) |name| if (std.mem.eql(u8, key, name)) {
                const wanted = fieldOf(name, value) orelse return false;
                if (std.meta.eql(@field(to, name), wanted)) return false;
                @field(to, name) = wanted;
                return true;
            };
            return false;
        }

        /// Whether the field `key` is the same in `first` and `second`.
        pub fn same(first: S, second: S, key: []const u8) bool {
            inline for (names) |name| if (std.mem.eql(u8, key, name)) return std.meta.eql(@field(first, name), @field(second, name));
            return true;
        }

        /// The default of the field `name`, which a row of that key has.
        pub fn default(comptime name: []const u8) Value {
            return comptime valueOfField(name, @field(S{}, name)).?;
        }

        /// The values of every field of `given` but those `left` names, as a preset holds them.
        pub fn values(comptime given: S, comptime left: []const []const u8) []const page.KeyValue {
            comptime {
                var made: []const page.KeyValue = &.{};
                fields: for (names) |name| {
                    for (left) |each| if (std.mem.eql(u8, each, name)) continue :fields;
                    made = made ++ [_]page.KeyValue{.{ .key = name, .value = valueOfField(name, @field(given, name)).? }};
                }
                return made;
            }
        }

        /// What is wrong between the fields and `rows`, if anything: a field without a row, or a
        /// row with a value whose key names neither a field nor one of `others`, which another
        /// struct or the game keeps.
        pub fn mismatch(comptime rows: []const page.Row, comptime others: []const []const u8) ?[]const u8 {
            comptime {
                for (names) |name| {
                    const found = for (rows) |row| {
                        if (row.control.hasValue() and std.mem.eql(u8, row.key, name)) break true;
                    } else false;
                    if (!found) return "the field " ++ name ++ " has no row";
                }
                rows: for (rows) |row| {
                    if (!row.control.hasValue()) continue;
                    for (names ++ others) |name| if (std.mem.eql(u8, row.key, name)) continue :rows;
                    return "the row " ++ row.key ++ " has no field";
                }
                return null;
            }
        }
    };
}

test valueOf {
    const Shadows = enum { off, low, high };
    try std.testing.expectEqual(Value{ .boolean = true }, valueOf(true).?);
    try std.testing.expectEqualStrings("low", valueOf(Shadows.low).?.text);
    try std.testing.expectEqual(Value{ .number = 4 }, valueOf(@as(u8, 4)).?);
    try std.testing.expectEqual(Shadows.high, into(Shadows, .{ .text = "high" }).?);
    try std.testing.expectEqual(null, into(Shadows, .{ .text = "soft" }));
    try std.testing.expectEqual(null, into(Shadows, .{ .number = 1 }));
    try std.testing.expectEqual(8, into(u8, .{ .number = 8 }).?);
    try std.testing.expectEqual(null, into(u8, .{ .number = 300 }));
    try std.testing.expectEqual(null, into(bool, .{ .number = 1 }));
}

test Fields {
    const Chosen = struct {
        bloom: bool = true,
        shadows: Shadows = .high,
        samples: u8 = 4,
        rate: ?f32 = null,

        const Shadows = enum { off, low, high };
    };
    // A rate is a number, and none is -1.
    const Codecs = struct {
        pub const rate = struct {
            pub fn value(given: ?f32) ?Value {
                return .{ .number = given orelse -1 };
            }
            pub fn from(value_given: Value) ??f32 {
                if (value_given != .number) return null;
                return if (value_given.number < 0) @as(?f32, null) else @as(?f32, @floatCast(value_given.number));
            }
        };
    };
    const fields = Fields(Chosen, Codecs);
    var chosen: Chosen = .{};
    try std.testing.expect(fields.has("shadows") and !fields.has("fog"));
    try std.testing.expectEqualStrings("high", fields.get(chosen, "shadows").?.text);
    try std.testing.expectEqual(Value{ .number = -1 }, fields.get(chosen, "rate").?);
    try std.testing.expectEqual(null, fields.get(chosen, "fog"));
    // A value that suits its field sets it, and only a change counts.
    try std.testing.expect(fields.set(&chosen, "shadows", .{ .text = "off" }));
    try std.testing.expect(!fields.set(&chosen, "shadows", .{ .text = "off" }));
    try std.testing.expect(!fields.set(&chosen, "shadows", .{ .text = "soft" }));
    try std.testing.expect(fields.set(&chosen, "rate", .{ .number = 60 }));
    try std.testing.expectEqual(Chosen{ .shadows = .off, .rate = 60 }, chosen);
    try std.testing.expect(fields.same(chosen, .{ .rate = 60 }, "rate") and !fields.same(chosen, .{}, "shadows"));
    // The defaults, and a preset's values without the fields it leaves alone.
    try std.testing.expectEqual(Value{ .number = 4 }, fields.default("samples"));
    const values = comptime fields.values(.{ .bloom = false }, &.{ "samples", "rate" });
    try std.testing.expectEqual(2, values.len);
    try std.testing.expectEqualStrings("bloom", values[0].key);
    try std.testing.expectEqual(Value{ .boolean = false }, values[0].value);
    // Each field has a row, and each row a field or a place elsewhere.
    const rows = comptime rows: {
        var made: [5]page.Row = undefined;
        for (&made, [_][]const u8{ "bloom", "shadows", "samples", "rate", "view" }) |*row, key| {
            row.* = .{ .key = key, .label = .{ .words = "ROW" }, .default = .{ .boolean = true }, .control = .toggle };
        }
        break :rows made;
    };
    try std.testing.expectEqual(null, comptime fields.mismatch(&rows, &.{"view"}));
    try std.testing.expectEqualStrings("the row view has no field", (comptime fields.mismatch(&rows, &.{})).?);
    try std.testing.expectEqualStrings("the field rate has no row", (comptime fields.mismatch(rows[0..3], &.{})).?);
}
