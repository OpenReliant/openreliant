//! The host's mission objects as each client holds them. The client keeps a copy of each object's
//! slot, slot for slot: its `Record`, which holds every field that the engine's types say can
//! travel (`Codec`), and its `Pose`, which says where it is and how it moves. A pointer into a
//! machine's own memory never travels, and each machine moves the object between poses. Each
//! state goes as the change from the last one the client said it holds, so an object that doesn't
//! change costs nothing (Quake 3's snapshots, as Fiedler describes them in "Snapshot
//! Compression").
//!
//! A message (`Header` and its entries) carries the host's tick and clock, a serial that the
//! client sends back with its input once it holds the message (`Replica.receive`), the mission's
//! wing, and the states the host chose for that client, the nearest and the longest waiting
//! objects first (`Sender.page`).
const std = @import("std");
const assert = std.debug.assert;
const engine = @import("openreliant").engine;
const wire = @import("wire.zig");
const game = engine.game;
const create = game.create;
const gameobj = game.gameobj;

const max_objects = gameobj.max_objects;

// --- What a slot copies -------------------------------------------------------------------------

/// The fields of a slot (`create.Slot`) that the host sends. The others are what each machine
/// keeps for itself: what its type gives the object, its model and how it is drawn. The motion
/// routine travels, and a client runs it where it needs no order's state (`clientMotion`).
/// The current order's own state travels apart from them (`OrderState`), and so do what a
/// launching ship rides (`Record.seat`) and whether it cloaks (`Record.cloaking`): each machine
/// shows its own cloak coming on and going (`game.cloak.follow`).
const copied = [_][]const u8{ "object", "landing", "specials", "orders", "last_attacker", "last_attacker_generation", "escort_target", "queued", "motion" };
const kept = [_][]const u8{ "state", "cloak", "combat", "flight", "cloaking_parts", "type", "model", "motion_aside", "glide", "glided", "drawn_glide", "drawn", "riding", "guns", "gun_groups", "components", "shield", "smoke", "extra" };

/// The fields of an object that change as it moves. They don't travel in its record: its pose
/// carries them (`Pose`), and each machine's simulation moves the object between poses.
const motion_fields = [_][]const u8{ "root", "velocity", "rotation" };

comptime {
    for (motion_fields) |name| assert(@hasField(gameobj.GameObject, name));
}

/// Whether the field `name` of `T` travels in a record.
fn travels(comptime T: type, comptime name: []const u8) bool {
    @setEvalBranchQuota(10_000);
    if (T != gameobj.GameObject) return true;
    for (motion_fields) |moving| {
        if (comptime std.mem.eql(u8, moving, name)) return false;
    }
    return true;
}

/// Where an object is, which way it faces, its velocity and its turn each tick, as the host sends
/// them: its facing in the precision of the pilots' ships (`wire.Facing`), and its turn as angles.
pub const Pose = struct {
    position: [3]f32,
    facing: wire.Facing,
    velocity: [3]f32,
    turn: [3]f32,

    pub fn of(object: *const gameobj.GameObject) Pose {
        return .{
            .position = object.nextPosition(),
            .facing = wire.packFacing(object.root.next_orientation),
            .velocity = object.velocity.vector(),
            .turn = engine.surrender.math.angles(object.rotation),
        };
    }

    pub fn orientation(pose: *const Pose) engine.surrender.math.Matrix {
        return wire.unpackFacing(pose.facing);
    }

    pub fn rotation(pose: *const Pose) engine.surrender.math.Matrix {
        return engine.surrender.math.fromAngles(pose.turn[0], pose.turn[1], pose.turn[2]);
    }

    /// Puts the object where the pose has it, moving as the pose says, as a client takes it in.
    /// The host's copy of what the client flies (`Sender.Ghost`) takes it in the same way.
    pub fn put(pose: *const Pose, object: *gameobj.GameObject, drawn: *game.objects.Model.Local) void {
        game.objects.setPlace(object, drawn, .{ .position = pose.position, .orientation = pose.orientation() });
        object.velocity = .of(pose.velocity);
        object.rotation = pose.rotation();
    }

    fn finite(pose: *const Pose) bool {
        for (pose.position ++ pose.velocity ++ pose.turn) |axis| {
            if (!std.math.isFinite(axis)) return false;
        }
        return true;
    }

    /// What a pose the client doesn't hold yet goes as the change from.
    const still = std.mem.zeroes(Pose);
};

/// A slot's state as the host sends it: the fields of `copied`, as the slot has them.
pub const Record = struct {
    object: gameobj.GameObject,
    landing: @FieldType(create.Slot, "landing"),
    specials: @FieldType(create.Slot, "specials"),
    orders: @FieldType(create.Slot, "orders"),
    last_attacker: @FieldType(create.Slot, "last_attacker"),
    last_attacker_generation: @FieldType(create.Slot, "last_attacker_generation"),
    escort_target: @FieldType(create.Slot, "escort_target"),
    queued: @FieldType(create.Slot, "queued"),
    motion: @FieldType(create.Slot, "motion"),
    /// Where a launching ship rides its carrier (`launch.Seat`), which the client holds it at as
    /// the host's launch does, from the order's state and the slot's `riding`.
    seat: ?game.launch.Seat,
    /// The current order's own state, where a client shows the order (`game.moments.shown`); all
    /// zero otherwise, so that an order whose state changes each step costs nothing.
    state: OrderState,
    /// Whether its cloak is on or coming on.
    cloaking: bool,

    /// A record whose bytes are all zero. A state the client doesn't hold yet goes as the change
    /// from it: most of an object's fields are zero, so they cost a bit each.
    fn zero(record: *Record) void {
        @memset(std.mem.asBytes(record), 0);
    }

    pub fn of(slot: *const create.Slot) Record {
        var record: Record = undefined;
        inline for (copied) |name| @field(record, name) = @field(slot, name);
        record.seat = .of(slot);
        const entry = slot.current();
        record.state = if (entry != null and game.moments.shown(entry.?.order)) .of(&slot.state) else .none;
        record.cloaking = if (slot.cloak) |cloak| !cloak.going else false;
        return record;
    }

    /// Writes the record into `slot`, but for the pointers it holds and the object's motion, which
    /// stay the slot's own. The slot's motion routine is the one a client can run
    /// (`clientMotion`), and a launching ship rides where the seat says (`launch.Seat.take`).
    pub fn copyTo(record: *const Record, slot: *create.Slot) void {
        inline for (copied) |name| Codec(@FieldType(Record, name)).copy(&@field(slot, name), &@field(record, name));
        slot.motion = clientMotion(record.motion);
        // The state of an order the client doesn't show stays the client's own, such as a
        // launch's, which the seat fills.
        if (slot.current()) |entry| if (game.moments.shown(entry.order)) record.state.copyTo(&slot.state);
        game.launch.Seat.take(record.seat, slot);
    }
};

/// The current order's own state (`create.Slot.state`) as a record carries it: its bytes as words.
/// Which of its kinds the state holds depends on the order, and a few kinds hold pointers into a
/// machine's own memory (`local`). Their bytes stay the receiver's own and travel as zero, whatever
/// the kind, so no table of orders and kinds is needed. The kinds a client reads keep clear of
/// those bytes (`client_kinds`).
pub const OrderState = struct {
    words: [word_count]u32,

    const State = game.aigeneric.State;
    const word_count = game.aigeneric.state_size / @sizeOf(u32);

    /// The state of an order a client doesn't show.
    pub const none: OrderState = .{ .words = @splat(0) };

    pub fn of(state: *const State) OrderState {
        var held: OrderState = undefined;
        const bytes = std.mem.asBytes(&held.words);
        for (bytes, &state.bytes, local_bytes) |*into, from, local_byte| into.* = if (local_byte) 0 else from;
        return held;
    }

    pub fn copyTo(held: *const OrderState, state: *State) void {
        for (&state.bytes, std.mem.asBytes(&held.words), local_bytes) |*into, from, local_byte| {
            if (!local_byte) into.* = from;
        }
    }

    /// The bytes of the state that hold a local value in any of its kinds.
    const local_bytes: [game.aigeneric.state_size]bool = blk: {
        @setEvalBranchQuota(100_000);
        var marks: [game.aigeneric.state_size]bool = @splat(false);
        for (@typeInfo(State).@"union".field_types) |Kind| markLocal(Kind, 0, &marks);
        break :blk marks;
    };

    fn markLocal(comptime T: type, comptime at: usize, comptime marks: *[game.aigeneric.state_size]bool) void {
        if (local(T)) {
            for (at..at + @sizeOf(T)) |byte| marks[byte] = true;
            return;
        }
        switch (@typeInfo(T)) {
            .@"struct" => |info| for (info.field_names, info.field_types) |name, F| markLocal(F, at + @offsetOf(T, name), marks),
            .array => |array| for (0..array.len) |n| markLocal(array.child, at + n * @sizeOf(array.child), marks),
            else => {},
        }
    }

    /// The kinds of the state a client reads to show an order.
    const client_kinds = [_][]const u8{ "explode", "lights", "eject", "disrupted" };

    comptime {
        assert(@sizeOf(OrderState) == game.aigeneric.state_size);
        // No named field of a kind a client reads lies in the bytes that stay local.
        for (client_kinds) |kind| {
            const Kind = @FieldType(State, kind);
            for (@typeInfo(Kind).@"struct".field_names) |name| {
                if (std.mem.startsWith(u8, name, "_unknown")) continue;
                const start = @offsetOf(Kind, name);
                for (start..start + @sizeOf(@FieldType(Kind, name))) |byte| {
                    if (local_bytes[byte]) @compileError("the order state's " ++ kind ++ "." ++ name ++ " lies in bytes that stay local");
                }
            }
        }
    }
};

/// The routine a client moves an object by: the host's where it needs no order's state, which
/// only the host holds. Without one, the object goes on by the velocity and the turn its pose
/// gives it, which the host sends again once its place drifts (`Sender.take`).
pub fn clientMotion(motion: ?game.motion.Motion) ?game.motion.Motion {
    const routine = motion orelse return null;
    return if (routine.standsAlone()) routine else null;
}

comptime {
    // Every field of a slot is either sent or kept, so a field added to it fails the build until
    // it is put in one of the two.
    @setEvalBranchQuota(20_000);
    const names = @typeInfo(create.Slot).@"struct".field_names;
    if (names.len != copied.len + kept.len) @compileError("create.Slot has fields the mirror neither sends nor keeps");
    for (names) |name| {
        var found = 0;
        for (copied ++ kept) |listed| {
            if (std.mem.eql(u8, name, listed)) found += 1;
        }
        if (found != 1) @compileError("create.Slot." ++ name ++ " is neither sent nor kept by the mirror");
    }
    // The record holds the copied fields, the seat, the order's state and the cloak.
    assert(@typeInfo(Record).@"struct".field_names.len == copied.len + 3);
}

// --- Bits ---------------------------------------------------------------------------------------

/// Packs values bit by bit into a fixed buffer, least significant bit first. Setting `bit` back to
/// an earlier place takes back what was written after it.
pub const Writer = struct {
    bytes: []u8,
    bit: usize = 0,

    pub fn bits(w: *Writer, value: u64, count: u7) error{NoSpaceLeft}!void {
        if (w.bit + count > w.bytes.len * 8) return error.NoSpaceLeft;
        var left = count;
        var rest = value;
        while (left > 0) {
            const byte = w.bit / 8;
            const shift: u3 = @intCast(w.bit % 8);
            const take: u7 = @min(8 - @as(u7, shift), left);
            const mask: u64 = (@as(u64, 1) << @intCast(take)) - 1;
            w.bytes[byte] &= (@as(u8, 1) << shift) - 1;
            w.bytes[byte] |= @intCast((rest & mask) << shift);
            rest >>= @intCast(take);
            left -= take;
            w.bit += take;
        }
    }

    pub fn flag(w: *Writer, value: bool) error{NoSpaceLeft}!void {
        return w.bits(@intFromBool(value), 1);
    }

    /// A whole number, four bits at a time, each group followed by a bit saying whether more follow,
    /// so that a small count costs five bits.
    pub fn number(w: *Writer, value: u32) error{NoSpaceLeft}!void {
        var rest = value;
        while (true) {
            try w.bits(rest & 0xF, 4);
            rest >>= 4;
            try w.flag(rest != 0);
            if (rest == 0) return;
        }
    }

    /// The bytes written so far.
    pub fn written(w: *const Writer) []const u8 {
        return w.bytes[0 .. (w.bit + 7) / 8];
    }
};

pub const Reader = struct {
    bytes: []const u8,
    bit: usize = 0,

    pub fn bits(r: *Reader, count: u7) error{EndOfStream}!u64 {
        if (r.bit + count > r.bytes.len * 8) return error.EndOfStream;
        var value: u64 = 0;
        var done: u7 = 0;
        while (done < count) {
            const byte = r.bytes[r.bit / 8];
            const shift: u3 = @intCast(r.bit % 8);
            const take: u7 = @min(8 - @as(u7, shift), count - done);
            const mask: u64 = (@as(u64, 1) << @intCast(take)) - 1;
            value |= ((@as(u64, byte) >> shift) & mask) << @intCast(done);
            done += take;
            r.bit += take;
        }
        return value;
    }

    pub fn flag(r: *Reader) error{EndOfStream}!bool {
        return try r.bits(1) != 0;
    }

    pub fn number(r: *Reader) Error!u32 {
        var value: u64 = 0;
        var shift: u6 = 0;
        while (true) : (shift += 4) {
            value |= try r.bits(4) << shift;
            if (!try r.flag()) break;
            if (shift == 28) return error.InvalidMirror;
        }
        return std.math.cast(u32, value) orelse error.InvalidMirror;
    }
};

test "bits taken back leave nothing in what is written in their place" {
    var bytes: [4]u8 = undefined;
    var w: Writer = .{ .bytes = &bytes };
    try w.bits(0b101, 3);
    const end = w.bit;
    try w.bits(0xFFFF, 16);
    w.bit = end;
    try w.bits(0, 16);
    var r: Reader = .{ .bytes = w.written() };
    try std.testing.expectEqual(0b101, try r.bits(3));
    try std.testing.expectEqual(0, try r.bits(16));
}

test "bits pack across bytes and read back" {
    var buffer: [16]u8 = undefined;
    var w: Writer = .{ .bytes = &buffer };
    try w.flag(true);
    try w.bits(0x1234_5678_9ABC_DEF0, 64);
    try w.bits(5, 3);
    try std.testing.expectEqual(9, w.written().len);
    var r: Reader = .{ .bytes = w.written() };
    try std.testing.expect(try r.flag());
    try std.testing.expectEqual(0x1234_5678_9ABC_DEF0, try r.bits(64));
    try std.testing.expectEqual(5, try r.bits(3));
    try std.testing.expectError(error.EndOfStream, r.bits(8));
    var full: Writer = .{ .bytes = buffer[0..1] };
    try std.testing.expectError(error.NoSpaceLeft, full.bits(0, 9));
    w = .{ .bytes = &buffer };
    try w.number(3);
    try std.testing.expectEqual(5, w.bit);
    try w.number(std.math.maxInt(u32));
    r = .{ .bytes = w.written() };
    try std.testing.expectEqual(3, try r.number());
    try std.testing.expectEqual(std.math.maxInt(u32), try r.number());
}

// --- The codec ----------------------------------------------------------------------------------

pub const Error = error{ EndOfStream, InvalidMirror };

/// Whether a value of `T` is something a machine keeps for itself: a pointer, or the address the
/// original kept in an object's record (`engine.Pointer`). It never travels, and a copy leaves the
/// receiver's own.
fn local(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .pointer, .@"opaque", .@"fn" => true,
        .optional => |optional| @typeInfo(optional.child) == .pointer,
        .@"enum" => @hasDecl(T, "Target") and T == engine.Pointer(T.Target),
        else => false,
    };
}

/// Whether `T` holds a local value anywhere in it.
fn holdsLocal(comptime T: type) bool {
    @setEvalBranchQuota(100_000);
    if (local(T)) return true;
    return switch (@typeInfo(T)) {
        .@"struct" => |info| for (info.field_types, info.field_attrs) |F, attrs| {
            if (!attrs.@"comptime" and holdsLocal(F)) break true;
        } else false,
        .array => |array| holdsLocal(array.child),
        .vector => |vector| holdsLocal(vector.child),
        .optional => |optional| holdsLocal(optional.child),
        .@"union" => |info| for (info.field_types) |F| {
            if (holdsLocal(F)) break true;
        } else false,
        else => false,
    };
}

/// Whether `T` holds an object, whose motion stays where it is copied to.
fn holdsMotion(comptime T: type) bool {
    return switch (@typeInfo(T)) {
        .@"struct" => T == gameobj.GameObject,
        .array => |array| holdsMotion(array.child),
        else => false,
    };
}

/// How a value of `T` travels. With a base, the value the receiver already has, each part is
/// preceded by a bit saying whether it changed, and only what changed follows. Without one,
/// every part follows.
///
/// - A bool is a bit, and a number, an enum or a packed struct its bits. A received value that
///   isn't one of an exhaustive enum's is refused, as anywhere in a packed struct.
/// - A struct, an array or a vector goes part by part.
/// - An optional is a bit for whether it holds a value, and the value.
/// - A tagged union is its tag and its value; an untagged one, the bytes of its fixed layout.
/// - A local value (`local`) doesn't travel at all, nor an object's motion (`motion_fields`).
pub fn Codec(comptime T: type) type {
    return struct {
        const info = @typeInfo(T);

        comptime {
            // A local value inside an optional or a union would come from the sender when the
            // receiver has none of its own to keep.
            switch (info) {
                .optional => |optional| if (!local(T) and holdsLocal(optional.child)) @compileError("a local value inside " ++ @typeName(T)),
                .@"union" => if (holdsLocal(T)) @compileError("a local value inside " ++ @typeName(T)),
                else => {},
            }
        }

        pub fn encode(w: *Writer, value: *const T, base: ?*const T) error{NoSpaceLeft}!void {
            if (comptime local(T)) return;
            if (base) |held| {
                const changed = !same(value, held);
                try w.flag(changed);
                if (!changed) return;
            }
            try encodeWhole(w, value, base);
        }

        fn encodeWhole(w: *Writer, value: *const T, base: ?*const T) error{NoSpaceLeft}!void {
            switch (info) {
                .void => {},
                .bool => try w.flag(value.*),
                .int, .float, .@"enum" => try w.bits(raw(value.*), @bitSizeOf(T)),
                .@"struct" => |s| if (s.layout == .@"packed") {
                    try w.bits(raw(value.*), @bitSizeOf(T));
                } else inline for (s.field_names, s.field_types, s.field_attrs) |name, F, attrs| {
                    if (attrs.@"comptime" or comptime !travels(T, name)) continue;
                    try Codec(F).encode(w, &@field(value, name), if (base) |held| &@field(held, name) else null);
                },
                .array, .vector => {
                    for (0..length) |at| {
                        const item: Child = value.*[at];
                        const held: ?Child = if (base) |b| b.*[at] else null;
                        try Codec(Child).encode(w, &item, if (held) |*h| h else null);
                    }
                },
                .optional => |optional| {
                    try w.flag(value.* != null);
                    const payload = if (value.*) |*held| held else return;
                    const before: ?*const optional.child = if (base) |b| (if (b.*) |*held| held else null) else null;
                    try Codec(optional.child).encode(w, payload, before);
                },
                .@"union" => |u| if (u.tag_type) |Tag| {
                    const tag: Tag = value.*;
                    try Codec(Tag).encodeWhole(w, &tag, null);
                    switch (value.*) {
                        inline else => |*payload, active| {
                            const before = if (base) |b| (if (b.* == active) &@field(b.*, @tagName(active)) else null) else null;
                            try Codec(@TypeOf(payload.*)).encode(w, payload, before);
                        },
                    }
                } else {
                    try Codec([@sizeOf(T)]u8).encode(w, std.mem.asBytes(value), if (base) |b| std.mem.asBytes(b) else null);
                },
                else => @compileError("the mirror can't send a " ++ @typeName(T)),
            }
        }

        pub fn decode(r: *Reader, out: *T, base: ?*const T) Error!void {
            if (comptime local(T)) return;
            if (base) |held| {
                if (!try r.flag()) {
                    copy(out, held);
                    return;
                }
            }
            try decodeWhole(r, out, base);
        }

        fn decodeWhole(r: *Reader, out: *T, base: ?*const T) Error!void {
            switch (info) {
                .void => {},
                .bool => out.* = try r.flag(),
                .int, .float => out.* = @bitCast(@as(Bits, @intCast(try r.bits(@bitSizeOf(T))))),
                .@"enum" => out.* = try enumOf(try r.bits(@bitSizeOf(T))),
                .@"struct" => |s| if (s.layout == .@"packed") {
                    const value: T = @bitCast(@as(Bits, @intCast(try r.bits(@bitSizeOf(T)))));
                    if (!valid(value)) return error.InvalidMirror;
                    out.* = value;
                } else inline for (s.field_names, s.field_types, s.field_attrs) |name, F, attrs| {
                    if (attrs.@"comptime" or comptime !travels(T, name)) continue;
                    try Codec(F).decode(r, &@field(out, name), if (base) |held| &@field(held, name) else null);
                },
                .array, .vector => {
                    for (0..length) |at| {
                        var item: Child = out.*[at];
                        const held: ?Child = if (base) |b| b.*[at] else null;
                        try Codec(Child).decode(r, &item, if (held) |*h| h else null);
                        out.*[at] = item;
                    }
                },
                .optional => |optional| {
                    if (!try r.flag()) {
                        out.* = null;
                        return;
                    }
                    const before: ?*const optional.child = if (base) |b| (if (b.*) |*held| held else null) else null;
                    var payload: optional.child = if (before) |held| held.* else undefined;
                    try Codec(optional.child).decode(r, &payload, before);
                    out.* = payload;
                },
                .@"union" => |u| if (u.tag_type) |Tag| {
                    var tag: Tag = undefined;
                    try Codec(Tag).decodeWhole(r, &tag, null);
                    switch (tag) {
                        inline else => |active| {
                            const name = @tagName(active);
                            const Payload = @FieldType(T, name);
                            const before: ?*const Payload = if (base) |b| (if (b.* == active) &@field(b.*, name) else null) else null;
                            var payload: Payload = if (before) |held| held.* else undefined;
                            try Codec(Payload).decode(r, &payload, before);
                            out.* = @unionInit(T, name, payload);
                        },
                    }
                } else {
                    try Codec([@sizeOf(T)]u8).decode(r, std.mem.asBytes(out), if (base) |b| std.mem.asBytes(b) else null);
                },
                else => @compileError("the mirror can't send a " ++ @typeName(T)),
            }
        }

        /// Whether `a` and `b` agree on everything that travels, number by number bit for bit.
        pub fn same(a: *const T, b: *const T) bool {
            if (comptime local(T)) return true;
            switch (info) {
                .void => return true,
                .bool => return a.* == b.*,
                .int, .float, .@"enum" => return raw(a.*) == raw(b.*),
                .@"struct" => |s| {
                    if (s.layout == .@"packed") return raw(a.*) == raw(b.*);
                    inline for (s.field_names, s.field_types, s.field_attrs) |name, F, attrs| {
                        if (attrs.@"comptime" or comptime !travels(T, name)) continue;
                        if (!Codec(F).same(&@field(a, name), &@field(b, name))) return false;
                    }
                    return true;
                },
                .array, .vector => {
                    for (0..length) |at| {
                        const left: Child = a.*[at];
                        const right: Child = b.*[at];
                        if (!Codec(Child).same(&left, &right)) return false;
                    }
                    return true;
                },
                .optional => |optional| {
                    const left = if (a.*) |*held| held else return b.* == null;
                    const right = if (b.*) |*held| held else return false;
                    return Codec(optional.child).same(left, right);
                },
                .@"union" => |u| {
                    if (u.tag_type == null) return std.mem.eql(u8, std.mem.asBytes(a), std.mem.asBytes(b));
                    switch (a.*) {
                        inline else => |*payload, active| return b.* == active and Codec(@TypeOf(payload.*)).same(payload, &@field(b.*, @tagName(active))),
                    }
                },
                else => @compileError("the mirror can't compare a " ++ @typeName(T)),
            }
        }

        /// Copies what travels of `from` into `into`, leaving the local values `into` has.
        pub fn copy(into: *T, from: *const T) void {
            if (comptime local(T)) return;
            if (comptime !holdsLocal(T) and !holdsMotion(T)) {
                into.* = from.*;
                return;
            }
            switch (info) {
                .@"struct" => |s| inline for (s.field_names, s.field_types, s.field_attrs) |name, F, attrs| {
                    if (attrs.@"comptime" or comptime !travels(T, name)) continue;
                    Codec(F).copy(&@field(into, name), &@field(from, name));
                },
                .array => |array| for (into, from) |*item, *held| Codec(array.child).copy(item, held),
                else => unreachable,
            }
        }

        const Bits = @Int(.unsigned, @bitSizeOf(T));

        const length = switch (info) {
            .array => |array| array.len,
            .vector => |vector| vector.len,
            else => 0,
        };

        const Child = switch (info) {
            .array => |array| array.child,
            .vector => |vector| vector.child,
            else => void,
        };

        fn raw(value: T) u64 {
            return switch (info) {
                .@"enum" => @as(Bits, @bitCast(@backingInt(value))),
                else => @as(Bits, @bitCast(value)),
            };
        }

        fn enumOf(bits: u64) error{InvalidMirror}!T {
            const Backing = info.@"enum".tag_type;
            const value: Backing = @bitCast(@as(Bits, @intCast(bits)));
            return std.enums.fromInt(T, value) orelse error.InvalidMirror;
        }

        /// Whether every enum in a packed struct holds one of its values.
        fn valid(value: T) bool {
            switch (info) {
                .@"enum" => return std.enums.fromInt(T, @backingInt(value)) != null,
                .@"struct" => |s| inline for (s.field_names, s.field_types) |name, F| {
                    if (!Codec(F).valid(@field(value, name))) return false;
                },
                else => {},
            }
            return true;
        }
    };
}

test "a value travels whole, then as what changed" {
    const Sample = struct {
        flags: packed struct(u8) { on: bool = false, off: bool = true, _: u6 = 0 } = .{},
        speed: f32 = 1,
        count: [3]i16 = .{ 1, 2, 3 },
        kind: enum(u8) { one, two } = .one,
        maybe: ?u32 = null,
        choice: union(enum) { none, some: f32 } = .none,
        address: engine.Pointer(u8) = .null,
    };
    const C = Codec(Sample);
    var buffer: [64]u8 = undefined;

    // Whole, a pointer left as the receiver has it.
    const sent: Sample = .{ .speed = 2.5, .count = .{ 4, 5, 6 }, .kind = .two, .maybe = 7, .choice = .{ .some = 0.5 }, .address = @fromBackingInt(@intCast(9)) };
    var w: Writer = .{ .bytes = &buffer };
    try C.encode(&w, &sent, null);
    var got: Sample = .{ .address = @fromBackingInt(@intCast(3)) };
    var r: Reader = .{ .bytes = w.written() };
    try C.decode(&r, &got, null);
    try std.testing.expect(C.same(&sent, &got));
    try std.testing.expectEqual(@as(engine.Pointer(u8), @fromBackingInt(@intCast(3))), got.address);

    // Unchanged, it is a single bit.
    w = .{ .bytes = &buffer };
    try C.encode(&w, &sent, &got);
    try std.testing.expectEqual(1, w.bit);

    // One number changed costs its own bits and a bit for each part.
    var next = sent;
    next.count[1] = -8;
    w = .{ .bytes = &buffer };
    try C.encode(&w, &next, &got);
    try std.testing.expect(w.bit < 32);
    var after = got;
    r = .{ .bytes = w.written() };
    try C.decode(&r, &after, &got);
    try std.testing.expectEqual(-8, after.count[1]);
    try std.testing.expect(C.same(&next, &after));

    // A value an exhaustive enum doesn't have is refused.
    var bad: Writer = .{ .bytes = &buffer };
    try bad.bits(0, 8);
    try bad.bits(0, 32);
    try bad.bits(0, 48);
    try bad.bits(5, 8);
    r = .{ .bytes = bad.written() };
    try std.testing.expectError(error.InvalidMirror, C.decode(&r, &got, null));
}

// --- Messages -----------------------------------------------------------------------------------

/// How many states of each slot each side keeps to take the changes from.
pub const history_length = 8;
/// The most bytes a message holds, which keeps it, with the message's kind, in one datagram.
pub const capacity = 1100;
/// How many records a message carries at most.
pub const max_entries = 160;
/// How many of the latest messages' serials an input carries back.
pub const acks = 4;

const Wing = game.mission.WingSlots;

/// A message's header: the host's tick and mission clock when it was written, its serial, how many
/// times the host started over for the client (`Sender.Peer.epoch`), and the mission's wing. Each
/// entry's tick and clock go as how far they lie before these.
pub const Header = struct {
    tick: u32,
    clock: i32,
    serial: u16,
    epoch: u8,
    wing: Wing,

    fn write(header: *const Header, w: *Writer) !void {
        try w.bits(header.tick, 32);
        try w.bits(@as(u32, @bitCast(header.clock)), 32);
        try w.bits(header.serial, 16);
        try w.bits(header.epoch, 8);
        try Codec(Wing).encode(w, &header.wing, null);
    }

    fn read(r: *Reader) Error!Header {
        var header: Header = .{
            .tick = @intCast(try r.bits(32)),
            .clock = @bitCast(@as(u32, @intCast(try r.bits(32)))),
            .serial = @intCast(try r.bits(16)),
            .epoch = @intCast(try r.bits(8)),
            .wing = undefined,
        };
        try Codec(Wing).decode(r, &header.wing, null);
        if (header.tick == 0 or header.serial == 0) return error.InvalidMirror;
        for (header.wing) |entry| if (entry) |slot| if (slot >= max_objects) return error.InvalidMirror;
        return header;
    }

    /// The host's tick a message was written at, or null for bytes too short to hold one.
    pub fn tickOf(bytes: []const u8) ?u32 {
        var r: Reader = .{ .bytes = bytes };
        return @intCast(r.bits(32) catch return null);
    }
};

/// The states one side keeps of a slot, the newest last written.
const History = struct {
    ticks: [history_length]u32 = @splat(0),
    clocks: [history_length]i32 = @splat(0),
    /// The host's reuse of the slot for each; 0 for a slot left empty.
    reuses: [history_length]u32 = @splat(0),
    records: [history_length]Record = undefined,
    poses: [history_length]Pose = undefined,
    newest: u8 = 0,

    /// Makes room for a new state and returns its place, whose record and pose the caller writes.
    fn push(history: *History, tick: u32, clock: i32, reuse: u32) usize {
        history.newest = @intCast((@as(usize, history.newest) + 1) % history_length);
        history.ticks[history.newest] = tick;
        history.clocks[history.newest] = clock;
        history.reuses[history.newest] = reuse;
        return history.newest;
    }

    /// The place of the state taken at `tick` of the host's reuse `reuse`, if it is still kept.
    fn find(history: *const History, tick: u32, reuse: u32) ?usize {
        if (tick == 0) return null;
        for (history.ticks, history.reuses, 0..) |at, held, place| {
            if (at == tick and held == reuse) return place;
        }
        return null;
    }

    fn newestTick(history: *const History) u32 {
        return history.ticks[history.newest];
    }
};

/// Whether the host sends the object in `slot`: an object a mission made, there in the world.
fn shown(all: *const create.Objects, slot: usize) bool {
    if (slot < all.players or slot >= all.count) return false;
    const object = &all.slots[slot].object;
    return object.created and !object.flags.outOfFrame() and !object.flags.hidden;
}

const slot_bits = std.math.log2_int_ceil(usize, max_objects);

// --- Moments ------------------------------------------------------------------------------------

/// A moment of the object in a slot as the host noted it (`game.moments`), which each client shows
/// once: its serial, the host's count of the moments it noted, from 1; the host's tick at the
/// moment; the mission clock it is due at, the host's when it noted it, as a queued order is due
/// at a tick (`aigeneric.Queued.due`); and what it is (`Body`).
pub const Noted = struct {
    serial: u32,
    tick: u32,
    due: i32,
    body: Body,

    /// What a moment says: the slot and the host's reuse of it, what happened, the order's entry
    /// and its state as they stood (`OrderState`), and the objects made in it.
    pub const Body = struct {
        slot: u16,
        reuse: u32,
        kind: game.moments.Kind,
        entry: game.aigeneric.OrderState,
        state: OrderState,
        made: [game.moments.max_made]?Made,

        /// What a moment goes as the change from, so that what it doesn't use costs a bit.
        const blank: Body = .{ .slot = 0, .reuse = 0, .kind = .{ .part_destroyed = 0 }, .entry = .{}, .state = .none, .made = @splat(null) };

        /// The moment `moment` of the object in slot `index`, with the reuses of the slots as the
        /// host's objects hold them now.
        pub fn of(all: *const create.Objects, index: u16, moment: *const game.moments.Moment) Body {
            var body: Body = .{ .slot = index, .reuse = all.reuses[index], .kind = moment.kind, .entry = moment.entry, .state = .of(&moment.state), .made = @splat(null) };
            for (moment.made, &body.made) |entry, *into| {
                const slot = entry orelse continue;
                into.* = .{ .slot = slot, .reuse = all.reuses[slot] };
            }
            return body;
        }
    };

    /// An object a moment made: its slot and the host's reuse of it.
    pub const Made = struct { slot: u16, reuse: u32 };

    /// The moment, for the client to show (`game.moments.show`).
    pub fn asMoment(noted: *const Noted) game.moments.Moment {
        var moment: game.moments.Moment = .{ .kind = noted.body.kind, .entry = noted.body.entry };
        noted.body.state.copyTo(&moment.state);
        for (noted.body.made, &moment.made) |entry, *into| into.* = if (entry) |made| made.slot else null;
        return moment;
    }

    fn write(noted: *const Noted, w: *Writer, header: *const Header) error{NoSpaceLeft}!void {
        try w.bits(noted.serial, 32);
        try w.number(header.tick - noted.tick);
        try w.number(@bitCast(header.clock -% noted.due));
        try Codec(Body).encode(w, &noted.body, &Body.blank);
    }

    fn read(r: *Reader, header: *const Header) Error!Noted {
        const serial: u32 = @intCast(try r.bits(32));
        const before = try r.number();
        if (serial == 0 or before >= header.tick) return error.InvalidMirror;
        var noted: Noted = .{ .serial = serial, .tick = header.tick - before, .due = header.clock -% @as(i32, @bitCast(try r.number())), .body = Body.blank };
        try Codec(Body).decode(r, &noted.body, &Body.blank);
        if (noted.body.slot >= max_objects or noted.body.reuse == 0) return error.InvalidMirror;
        for (noted.body.made) |entry| if (entry) |made| if (made.slot >= max_objects) return error.InvalidMirror;
        return noted;
    }
};

/// How many of the latest moments the host keeps to send, and the client to show.
pub const moment_memory = 64;

// --- The host -----------------------------------------------------------------------------------

/// What the host keeps to send its objects: the states it last took of each slot, and for each
/// pilot what that pilot's client has said it holds.
pub const Sender = struct {
    history: [max_objects]History,
    ghosts: [max_objects]Ghost,
    blank: Record,
    peers: [peer_count]Peer,
    /// The latest moments noted (`note`), by serial, and the serial of the newest; 0 for none.
    moments: [moment_memory]Noted,
    moment_serial: u32,

    const peer_count = wire.slots;

    pub const Peer = struct {
        /// The tick and the host's reuse of the newest state of each slot the client holds; a
        /// reuse of 0 for a slot the client holds empty, and a tick of 0 for none.
        held: [max_objects]Held = @splat(.{}),
        /// The ticks of the last states sent of each slot, newest last, so that a change is only
        /// ever taken from a state the client can still have kept.
        sent_ticks: [max_objects][history_length]u32 = @splat(@splat(0)),
        /// How long each slot has waited, which decides what goes first.
        waited: [max_objects]f32 = @splat(0),
        /// The host's tick each slot was last sent at, so that the messages of one view don't
        /// send it twice.
        sent_at: [max_objects]u32 = @splat(0),
        pages: [page_memory]Sent = @splat(.{}),
        next_serial: u16 = 1,
        /// How many of the host's ticks the client last took to say it holds a message, which a
        /// state already on its way waits before it goes again (`page`).
        round_trip: u32 = 0,
        /// How many times the host started over for this client, which the client sends back when
        /// it asks to (`Replica.lost`), so that one request starts over once.
        epoch: u8 = 0,
        /// The newest moment the client said it holds, the newest sent to it, and the host's tick
        /// that went at. Moments the client doesn't hold go with each message, and again once the
        /// client should have said it holds them.
        moments_held: u32 = 0,
        moments_sent: u32 = 0,
        moments_sent_at: u32 = 0,

        const page_memory = 64;

        const Held = struct { tick: u32 = 0, reuse: u32 = 0 };

        const Sent = struct {
            serial: u16 = 0,
            /// The host's tick it went at.
            tick: u32 = 0,
            /// The newest moment it carried; 0 for none.
            moments_upto: u32 = 0,
            count: u16 = 0,
            entries: [max_entries]Entry = undefined,

            const Entry = struct { slot: u16, tick: u32, reuse: u32 };
        };

        const Base = struct { tick: u32, place: usize };

        fn base(peer: *const Peer, history: *const History, slot: usize, reuse: u32) ?Base {
            const held = peer.held[slot];
            if (held.tick == 0 or held.reuse != reuse) return null;
            // Only the states sent since the one the client holds can have pushed it out of the
            // client's own history.
            if (peer.inFlight(slot) + 1 >= history_length) return null;
            return .{ .tick = held.tick, .place = history.find(held.tick, reuse) orelse return null };
        }

        /// How many states of `slot` went since the one the client holds.
        fn inFlight(peer: *const Peer, slot: usize) usize {
            var count: usize = 0;
            for (peer.sent_ticks[slot]) |at| {
                if (at > peer.held[slot].tick) count += 1;
            }
            return count;
        }

        fn noteSent(peer: *Peer, slot: usize, tick: u32) void {
            const ticks = &peer.sent_ticks[slot];
            std.mem.copyForwards(u32, ticks[0 .. history_length - 1], ticks[1..]);
            ticks[history_length - 1] = tick;
        }
    };

    /// What a client carries a slot's object to from the newest state taken of it: that state,
    /// flown on step by step by the code the client flies it with. The host takes a new state only
    /// once the real object drifts from it, so an object that flies on as the client expects
    /// costs nothing (Fiedler, "State Synchronization"; dead reckoning).
    const Ghost = struct {
        record: Record,
        drawn: game.objects.Model.Local,
        clock: i32,

        fn start(ghost: *Ghost, record: *const Record, pose: *const Pose, clock: i32) void {
            ghost.record = record.*;
            pose.put(&ghost.record.object, &ghost.drawn);
            ghost.clock = clock;
        }

        /// Flies the copy on to `clock`, a step at a time, as `engine.input.stepShip` flies an
        /// object without a pilot's command on a client: by its flight models (`flight`,
        /// `motion.flightOf`) in the cockpit's view.
        fn fly(ghost: *Ghost, flight: ?game.motion.Flight, clock: i32) void {
            const object = &ghost.record.object;
            while (clock -% ghost.clock >= gameobj.ticks_per_step) : (ghost.clock +%= gameobj.ticks_per_step) {
                object.root.commitNext();
                const models = flight orelse continue;
                game.motion.move(object, models, .cockpit, clientMotion(ghost.record.motion), null, .{});
            }
        }

        /// Whether the client's copy still holds the object as it is: its record the same but for
        /// how it steers (`steering`), and its place, facing and velocity within
        /// `drift_reach`, `drift_turn` and `drift_speed`. A ship that rides its carrier needs only
        /// the record: the client holds it on the carrier (`launch.hold`).
        fn holds(ghost: *const Ghost, now: *const Record, pose: *const Pose) bool {
            const math = engine.surrender.math;
            var expected = ghost.record;
            inline for (steering) |name| @field(expected.object, name) = @field(now.object, name);
            if (!Codec(Record).same(now, &expected)) return false;
            // A ship riding its carrier goes where the carrier goes, on the client as on the host.
            if (now.seat != null) return true;
            const carried: Pose = .of(&ghost.record.object);
            for (pose.facing, carried.facing) |at, held| {
                if (@abs(at -% held) > drift_turn) return false;
            }
            return math.distance(pose.position, carried.position) <= drift_reach and
                math.distance(pose.velocity, carried.velocity) <= drift_speed;
        }

        /// The fields of an object that change where it goes: its speed and turn rates, which its
        /// flight changes each step, and the inputs and throttle its orders steer it by. A change
        /// to them is judged by the drift it causes, so an order that nudges the controls each
        /// step doesn't send the object each view.
        const steering = [_][]const u8{ "speed", "pitch_rate", "yaw_rate", "roll_rate", "pitch_input", "yaw_input", "roll_input", "lateral_input", "throttle", "last_throttle" };
    };

    /// How far an object may drift from where the client carries it before the host sends it
    /// again, in the game's units: a fraction of a fighter's length.
    const drift_reach: f32 = 1;
    /// How far its facing may turn from the client's on any axis, in steps of `wire.Facing`: about
    /// a tenth of a degree.
    const drift_turn = 20;
    /// How far its velocity may differ from the client's, in the game's units for each step of
    /// the original.
    const drift_speed: f32 = 1;

    pub fn allocate(gpa: std.mem.Allocator) !*Sender {
        const sender = try gpa.create(Sender);
        Record.zero(&sender.blank);
        sender.reset();
        return sender;
    }

    /// Forgets every state, as a mission starts.
    pub fn reset(sender: *Sender) void {
        for (&sender.history) |*history| history.* = .{};
        for (&sender.peers) |*peer| peer.* = .{};
        sender.moment_serial = 0;
    }

    /// Forgets what the client of pilot slot `index` holds, as the pilot joins or leaves. A pilot
    /// who joins shows none of the moments before.
    pub fn forget(sender: *Sender, index: usize) void {
        sender.peers[index] = .{ .moments_held = sender.moment_serial, .moments_sent = sender.moment_serial };
    }

    /// Keeps a moment (`Noted.Body.of`), noted at the host's tick `tick`, for every client to show
    /// once its mission clock reaches `due` (`game.moments.note`).
    pub fn note(sender: *Sender, body: *const Noted.Body, tick: u32, due: i32) void {
        const serial = sender.moment_serial + 1;
        sender.moments[serial % moment_memory] = .{ .serial = serial, .tick = tick, .due = due, .body = body.* };
        sender.moment_serial = serial;
    }

    /// Starts over for the client of pilot slot `index`, which lost track of the states the host
    /// sends changes from, as of `epoch` (`Replica.lost`). The serials go on, so that the ones the
    /// client still sends back don't name new messages.
    pub fn startOver(sender: *Sender, index: usize, epoch: u8) void {
        const peer = &sender.peers[index];
        if (epoch != peer.epoch) return;
        // The moments go on: the client takes each once, whatever the states.
        peer.* = .{
            .next_serial = peer.next_serial,
            .epoch = epoch +% 1,
            .round_trip = peer.round_trip,
            .moments_held = peer.moments_held,
            .moments_sent = peer.moments_sent,
            .moments_sent_at = peer.moments_sent_at,
        };
    }

    /// The client of pilot slot `index` holds the message `serial`, as the host learns at its
    /// tick `tick`.
    pub fn ack(sender: *Sender, index: usize, serial: u16, tick: u32) void {
        if (serial == 0) return;
        const peer = &sender.peers[index];
        const page_sent = &peer.pages[serial % Peer.page_memory];
        if (page_sent.serial != serial) return;
        peer.round_trip = tick -| page_sent.tick;
        peer.moments_held = @max(peer.moments_held, page_sent.moments_upto);
        for (page_sent.entries[0..page_sent.count]) |entry| {
            const held = &peer.held[entry.slot];
            if (entry.tick > held.tick) held.* = .{ .tick = entry.tick, .reuse = entry.reuse };
        }
        page_sent.serial = 0;
    }

    /// Takes each slot's state at `tick` where the client's copy no longer holds it (`Ghost`), once
    /// before the messages of a view. A state's tick is the one it was taken at, and it holds until
    /// the next. `stats` are the ship types' stats the client flies fighters by too
    /// (`gameobj.World.shipStats`).
    pub fn take(sender: *Sender, all: *const create.Objects, stats: ?*const create.Stats, tick: u32, clock: i32) void {
        for (&sender.history, 0..) |*history, slot| {
            const newest = history.reuses[history.newest];
            if (!shown(all, slot)) {
                if (newest != 0) _ = history.push(tick, clock, 0);
                continue;
            }
            const now: Record = .of(&all.slots[slot]);
            const pose: Pose = .of(&all.slots[slot].object);
            const ghost = &sender.ghosts[slot];
            if (newest == all.reuses[slot] and history.newestTick() != 0) {
                ghost.fly(game.motion.flightOf(&all.slots[slot], stats), clock);
                if (ghost.holds(&now, &pose)) continue;
            }
            const place = history.push(tick, clock, all.reuses[slot]);
            history.records[place] = now;
            history.poses[place] = pose;
            ghost.start(&now, &pose, clock);
        }
    }

    /// Writes the next message for the client of pilot slot `index` into `buffer` and returns
    /// its bytes, or null when the client holds every slot as the host last took it (`take`).
    /// The slots go by how long each has waited, which grows faster the nearer it is to the
    /// pilot's ship.
    pub fn page(sender: *Sender, all: *const create.Objects, index: usize, tick: u32, clock: i32, buffer: []u8) error{NoSpaceLeft}!?[]const u8 {
        const peer = &sender.peers[index];
        var order: [max_objects]u16 = undefined;
        var waiting: usize = 0;
        const from: ?engine.surrender.math.Vector = if (index < all.count and all.slots[index].object.created) all.slots[index].object.nextPosition() else null;
        for (&sender.history, 0..) |*history, slot| {
            const newest = history.newestTick();
            // A slot the host never had needs nothing, and nor does one the client holds as the
            // host last took it. A state on its way goes again only once the client should have
            // said it holds it.
            if (newest == 0 or peer.held[slot].tick == newest or peer.sent_at[slot] == tick) continue;
            if (peer.sent_ticks[slot][history_length - 1] == newest and tick -% peer.sent_at[slot] <= peer.round_trip) continue;
            // An object that changes every view on a slow link waits for the client to say it
            // holds one of the states on their way, so the client keeps one to take changes from.
            if (peer.held[slot].tick != 0 and peer.inFlight(slot) >= most_in_flight) continue;
            const live = history.reuses[history.newest] != 0;
            if (!live and peer.held[slot].tick == 0) continue;
            peer.waited[slot] += if (live) weight(from, history.poses[history.newest].position) else nearest_weight;
            order[waiting] = @intCast(slot);
            waiting += 1;
        }
        // The moments the client doesn't hold, which the host still keeps, go with a message when
        // one is new, or once the client should have said it holds them.
        const first_moment = @max(peer.moments_held + 1, sender.moment_serial -| (moment_memory - 1), 1);
        const moments_owed = sender.moment_serial >= first_moment and
            (sender.moment_serial > peer.moments_sent or tick -% peer.moments_sent_at > peer.round_trip);
        if (waiting == 0 and !moments_owed) return null;
        const Order = struct {
            fn before(waited: *const [max_objects]f32, a: u16, b: u16) bool {
                return waited[a] > waited[b];
            }
        };
        std.mem.sort(u16, order[0..waiting], &peer.waited, Order.before);

        const serial = peer.next_serial;
        var w: Writer = .{ .bytes = buffer };
        const header: Header = .{ .tick = tick, .clock = clock, .serial = serial, .epoch = peer.epoch, .wing = all.wing };
        try header.write(&w);
        const memory = &peer.pages[serial % Peer.page_memory];
        memory.* = .{ .serial = serial, .tick = tick };
        // Each moment, oldest first, while there is room, with a bit kept for the moments' end and
        // one for the entries' end.
        if (moments_owed) {
            var at = first_moment;
            while (at <= sender.moment_serial) : (at += 1) {
                const mark = w.bit;
                (struct {
                    fn put(into: *Writer, noted: *const Noted, head: *const Header) error{NoSpaceLeft}!void {
                        try into.flag(true);
                        try noted.write(into, head);
                    }
                }).put(&w, &sender.moments[at % moment_memory], &header) catch {
                    w.bit = mark;
                    break;
                };
                if (w.bit + 2 > buffer.len * 8) {
                    w.bit = mark;
                    break;
                }
                memory.moments_upto = at;
            }
            if (memory.moments_upto != 0) {
                peer.moments_sent = @max(peer.moments_sent, memory.moments_upto);
                peer.moments_sent_at = tick;
            }
        }
        try w.flag(false);
        // The last bit of the buffer is kept for the end.
        var entries: Writer = .{ .bytes = buffer, .bit = w.bit };
        for (order[0..waiting]) |slot| {
            if (memory.count == max_entries) break;
            const history = &sender.history[slot];
            const reuse = history.reuses[history.newest];
            const taken = history.newestTick();
            const mark = entries.bit;
            sender.writeEntry(&entries, &header, history, peer, slot) catch {
                entries.bit = mark;
                break;
            };
            if (entries.bit + 1 > buffer.len * 8) {
                entries.bit = mark;
                break;
            }
            peer.noteSent(slot, taken);
            peer.sent_at[slot] = tick;
            peer.waited[slot] = 0;
            memory.entries[memory.count] = .{ .slot = slot, .tick = taken, .reuse = reuse };
            memory.count += 1;
        }
        if (memory.count == 0 and memory.moments_upto == 0) {
            memory.serial = 0;
            return null;
        }
        try entries.flag(false);
        peer.next_serial = if (serial == std.math.maxInt(u16)) 1 else serial + 1;
        return entries.written();
    }

    /// An entry: the slot, how long before the message the state was taken, and whether the slot
    /// is empty. A live slot's state then goes as the change from the state the client holds, if
    /// the host still has it, or from a blank one, with the host's reuse of the slot.
    fn writeEntry(sender: *const Sender, w: *Writer, header: *const Header, history: *const History, peer: *const Peer, slot: u16) error{NoSpaceLeft}!void {
        const newest = history.newest;
        const reuse = history.reuses[newest];
        const taken = history.ticks[newest];
        try w.flag(true);
        try w.bits(slot, slot_bits);
        try w.number(header.tick - taken);
        try w.number(@bitCast(header.clock -% history.clocks[newest]));
        try w.flag(reuse != 0);
        if (reuse == 0) return;
        const before = peer.base(history, slot, reuse);
        try w.flag(before != null);
        if (before) |held| try w.number(taken - held.tick) else try w.bits(reuse, 32);
        try Codec(Record).encode(w, &history.records[newest], if (before) |held| &history.records[held.place] else &sender.blank);
        try Codec(Pose).encode(w, &history.poses[newest], if (before) |held| &history.poses[held.place] else &Pose.still);
    }

    /// How much a slot's wait grows each message: more the nearer the object is to the pilot's
    /// ship, so that what the pilot sees close by moves on most often.
    fn weight(from: ?engine.surrender.math.Vector, at: engine.surrender.math.Vector) f32 {
        const pilot = from orelse return 1;
        const apart = engine.surrender.math.distance(pilot, at);
        return 1 + nearest_weight / (1 + apart / near);
    }

    /// The most states of one object on their way to a client at once: short of what the client
    /// keeps (`history_length`), so that the state it holds is still there to take changes from.
    const most_in_flight = history_length - 2;
    const nearest_weight: f32 = 4;
    const near: f32 = 20000;
};

// --- The client ---------------------------------------------------------------------------------

/// What a client keeps of the host's objects: the states the host sent of each slot, the
/// newest messages' serials to send back, and the wing.
pub const Replica = struct {
    history: [max_objects]History,
    /// The newest messages taken, which each input sends back (`wire.Input.mirror_acks`).
    serials: [acks]u16,
    /// The wings the latest messages carried, by tick.
    wings: [history_length]Wings,
    /// The host's epoch when a message held a change from a state the client no longer has.
    /// Each input asks the host to start over (`Sender.startOver`) until a message of a later
    /// epoch comes.
    lost: ?u8,
    blank: Record,
    /// The moments taken and not shown yet, oldest first (`Noted`), and the serial of the newest
    /// taken, so that each is taken once.
    moments: [moment_memory]Noted,
    moment_count: usize,
    moments_seen: u32,

    const Wings = struct { tick: u32, wing: Wing };

    pub fn allocate(gpa: std.mem.Allocator) !*Replica {
        const replica = try gpa.create(Replica);
        Record.zero(&replica.blank);
        replica.reset();
        return replica;
    }

    pub fn reset(replica: *Replica) void {
        for (&replica.history) |*history| history.* = .{};
        replica.serials = @splat(0);
        replica.wings = @splat(.{ .tick = 0, .wing = @splat(null) });
        replica.lost = null;
        replica.moment_count = 0;
        replica.moments_seen = 0;
    }

    /// The moments taken and not shown yet, oldest first.
    pub fn pendingMoments(replica: *const Replica) []const Noted {
        return replica.moments[0..replica.moment_count];
    }

    /// Lets the moment at `at` among the pending ones go, shown or too old to show.
    pub fn dropMoment(replica: *Replica, place: usize) void {
        std.mem.copyForwards(Noted, replica.moments[place .. replica.moment_count - 1], replica.moments[place + 1 .. replica.moment_count]);
        replica.moment_count -= 1;
    }

    fn takeMoment(replica: *Replica, noted: Noted) void {
        if (noted.serial <= replica.moments_seen) return;
        replica.moments_seen = noted.serial;
        if (replica.moment_count == moment_memory) {
            std.log.warn("the moment {d} of object {d} is not shown: too many wait", .{ replica.moments[0].serial, replica.moments[0].body.slot });
            replica.dropMoment(0);
        }
        replica.moments[replica.moment_count] = noted;
        replica.moment_count += 1;
    }

    /// Takes a message's states into the history, and notes its serial to send back.
    pub fn receive(replica: *Replica, bytes: []const u8) Error!void {
        var r: Reader = .{ .bytes = bytes };
        const header = try Header.read(&r);
        if (replica.lost) |epoch| {
            if (header.epoch == epoch) return;
            replica.lost = null;
        }
        var oldest: usize = 0;
        for (replica.wings, 0..) |entry, place| {
            if (entry.tick < replica.wings[oldest].tick) oldest = place;
        }
        replica.wings[oldest] = .{ .tick = header.tick, .wing = header.wing };
        while (try r.flag()) replica.takeMoment(try Noted.read(&r, &header));
        while (try r.flag()) {
            const slot: usize = @intCast(try r.bits(slot_bits));
            if (slot >= max_objects) return error.InvalidMirror;
            const before_message = try r.number();
            if (before_message >= header.tick) return error.InvalidMirror;
            const taken = header.tick - before_message;
            const clock = header.clock -% @as(i32, @bitCast(try r.number()));
            const history = &replica.history[slot];
            const fresh = history.newestTick() < taken;
            if (!try r.flag()) {
                if (fresh) _ = history.push(taken, clock, 0);
                continue;
            }
            var reuse: u32 = undefined;
            var before: ?usize = null;
            if (try r.flag()) {
                const since = try r.number();
                if (since == 0 or since >= taken) return error.InvalidMirror;
                const held = taken - since;
                // The host takes the change from the reuse the client holds.
                for (history.ticks, history.reuses, 0..) |kept_tick, kept_reuse, place| {
                    if (kept_tick == held and kept_reuse != 0) {
                        before = place;
                        reuse = kept_reuse;
                    }
                }
                if (before == null) {
                    // The change is from a state this client no longer has, so what follows
                    // can't be read: the client asks the host to start over.
                    replica.lost = header.epoch;
                    replica.serials = @splat(0);
                    return;
                }
            } else {
                reuse = @intCast(try r.bits(32));
                if (reuse == 0) return error.InvalidMirror;
            }
            const from_record = if (before) |place| &history.records[place] else &replica.blank;
            const from_pose = if (before) |place| &history.poses[place] else &Pose.still;
            var record: Record = from_record.*;
            try Codec(Record).decode(&r, &record, from_record);
            var pose: Pose = from_pose.*;
            try Codec(Pose).decode(&r, &pose, from_pose);
            if (!pose.finite()) return error.InvalidMirror;
            if (!fresh) continue;
            const place = history.push(taken, clock, reuse);
            history.records[place] = record;
            history.poses[place] = pose;
        }
        std.mem.copyBackwards(u16, replica.serials[1..], replica.serials[0 .. acks - 1]);
        replica.serials[0] = header.serial;
    }

    pub const Held = struct { tick: u32, clock: i32, reuse: u32, record: *const Record, pose: *const Pose };

    /// The newest state of `slot` the host sent at or before `tick`.
    pub fn at(replica: *const Replica, slot: usize, tick: u32) ?Held {
        const history = &replica.history[slot];
        var best: ?usize = null;
        for (history.ticks, 0..) |taken, index| {
            if (taken == 0 or taken > tick) continue;
            if (best == null or taken > history.ticks[best.?]) best = index;
        }
        const index = best orelse return null;
        return .{ .tick = history.ticks[index], .clock = history.clocks[index], .reuse = history.reuses[index], .record = &history.records[index], .pose = &history.poses[index] };
    }

    /// The newest wing sent at or before `tick`.
    pub fn wingAt(replica: *const Replica, tick: u32) ?Wing {
        var best: ?usize = null;
        for (replica.wings, 0..) |entry, index| {
            if (entry.tick == 0 or entry.tick > tick) continue;
            if (best == null or entry.tick > replica.wings[best.?].tick) best = index;
        }
        return replica.wings[best orelse return null].wing;
    }
};

/// What a client keeps between the host's messages and the flight that takes them
/// (`Replica.receive`), and what the client's inputs send back.
pub const Inbox = struct {
    messages: [length][capacity]u8 = undefined,
    lengths: [length]u16 = @splat(0),
    count: u8 = 0,
    /// The serials and the request to start over each input carries (`wire.Input`).
    serials: [acks]u16 = @splat(0),
    lost: ?u8 = null,

    const length = 16;

    /// Keeps a message until the flight takes it; with the inbox full, the oldest goes.
    pub fn keep(inbox: *Inbox, bytes: []const u8) void {
        if (bytes.len > capacity) return;
        if (inbox.count == length) {
            std.mem.copyForwards([capacity]u8, inbox.messages[0 .. length - 1], inbox.messages[1..]);
            std.mem.copyForwards(u16, inbox.lengths[0 .. length - 1], inbox.lengths[1..]);
            inbox.count -= 1;
        }
        @memcpy(inbox.messages[inbox.count][0..bytes.len], bytes);
        inbox.lengths[inbox.count] = @intCast(bytes.len);
        inbox.count += 1;
    }

    /// Gives the kept messages to `replica`, and notes what the next inputs send back.
    pub fn deliver(inbox: *Inbox, replica: *Replica) Error!void {
        defer inbox.count = 0;
        for (inbox.messages[0..inbox.count], inbox.lengths[0..inbox.count]) |*message, size| try replica.receive(message[0..size]);
        inbox.serials = replica.serials;
        inbox.lost = replica.lost;
    }
};

test "a client holds what the host sends, and then takes only what changed" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const enemy = try mission.add(.of(.predator), .{ 100, 200, 300 });
    all.slots[enemy].object.armor = .all(40);
    all.wing = .{ 0, enemy, null, null, null, null };

    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);
    var buffer: [1400]u8 = undefined;

    // The first message carries the whole object.
    sender.take(all, null, 10, 100);
    const first = (try sender.page(all, 0, 10, 100, &buffer)).?;
    const whole = first.len;
    try replica.receive(first);
    try std.testing.expectEqual(1, replica.serials[0]);
    const held = replica.at(enemy, 10).?;
    try std.testing.expectEqual(all.reuses[enemy], held.reuse);
    try std.testing.expectEqual(40, held.record.object.armor.fore);
    try std.testing.expectEqual(enemy, replica.wingAt(10).?[1].?);

    // Until the client says it holds it, the host sends it whole again.
    all.slots[enemy].object.armor.fore = 25;
    sender.take(all, null, 11, 110);
    const again = (try sender.page(all, 0, 11, 110, &buffer)).?;
    try std.testing.expect(again.len + 8 >= whole);
    try replica.receive(again);

    // Once it does, only the change travels.
    sender.ack(0, replica.serials[0], 11);
    all.slots[enemy].object.armor.fore = 10;
    sender.take(all, null, 12, 120);
    const change = (try sender.page(all, 0, 12, 120, &buffer)).?;
    try std.testing.expect(change.len < whole / 4);
    try replica.receive(change);
    try std.testing.expectEqual(10, replica.at(enemy, 12).?.record.object.armor.fore);
    try std.testing.expectEqual(25, replica.at(enemy, 11).?.record.object.armor.fore);

    // An object that doesn't change isn't sent again.
    sender.ack(0, replica.serials[0], 12);
    sender.take(all, null, 13, 130);
    try std.testing.expectEqual(null, try sender.page(all, 0, 13, 130, &buffer));

    // An object gone from the host is gone from the client.
    all.slots[enemy].object.created = false;
    sender.take(all, null, 14, 140);
    const gone = (try sender.page(all, 0, 14, 140, &buffer)).?;
    try replica.receive(gone);
    try std.testing.expectEqual(0, replica.at(enemy, 14).?.reuse);
    sender.ack(0, replica.serials[0], 14);
    sender.take(all, null, 15, 150);
    try std.testing.expectEqual(null, try sender.page(all, 0, 15, 150, &buffer));
}

test "the host sends an object again only once it drifts from where the client carries it" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const enemy = try mission.add(.of(.predator), .{ 100, 0, 0 });
    const ship = &all.slots[enemy].object;
    ship.throttle = 1;
    ship.yaw_input = 0.5;
    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);
    var buffer: [capacity]u8 = undefined;
    var tick: u32 = 10;
    var clock: i32 = 100;
    sender.take(all, null, tick, clock);
    try replica.receive((try sender.page(all, 0, tick, clock, &buffer)).?);
    sender.ack(0, replica.serials[0], tick);
    // It turns and speeds up as its inputs say, as the client flies it: nothing goes.
    for (0..20) |_| {
        for (0..2) |_| {
            ship.root.commitNext();
            game.motion.moveSlot(mission.world(), enemy);
        }
        tick += 1;
        clock += 2 * gameobj.ticks_per_step;
        sender.take(all, null, tick, clock);
        try std.testing.expectEqual(null, try sender.page(all, 0, tick, clock, &buffer));
    }
    // A knock the client can't know of moves it aside: it goes again.
    game.objects.setPlace(ship, &all.slots[enemy].drawn, .{ .position = ship.nextPosition() + engine.surrender.math.Vector{ 0, 10, 0 }, .orientation = ship.root.next_orientation });
    tick += 1;
    sender.take(all, null, tick, clock);
    const moved = (try sender.page(all, 0, tick, clock, &buffer)).?;
    try replica.receive(moved);
    // Until the client could have said it holds it, it doesn't go again.
    sender.peers[0].round_trip = 3;
    ship.armor.fore = 5;
    tick += 1;
    sender.take(all, null, tick, clock);
    try std.testing.expect(try sender.page(all, 0, tick, clock, &buffer) != null);
    tick += 1;
    sender.take(all, null, tick, clock);
    try std.testing.expectEqual(null, try sender.page(all, 0, tick, clock, &buffer));
}

test "the host's copy flies a fighter's launch motion by the ship types' stats, as the client does" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    // The first ship type's flight model is slower than the fighter's own.
    mission.tables.flight[0].max_speed = 100;
    mission.tables.combat[@backingInt(gameobj.GameType.sabre)].class = .fighter;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const fighter = try mission.add(.of(.sabre), .{ 100, 0, 0 });
    all.slots[fighter].motion = .downward;
    all.slots[fighter].object.throttle = 1;
    var world = mission.world();
    world.spawn = mission.spawn(create.testing.no_models);
    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);
    var buffer: [capacity]u8 = undefined;
    var tick: u32 = 10;
    var clock: i32 = 100;
    sender.take(all, world.shipStats(), tick, clock);
    try replica.receive((try sender.page(all, 0, tick, clock, &buffer)).?);
    sender.ack(0, replica.serials[0], tick);
    // It drops out by the first ship type's model on the host and in the copy: nothing goes.
    for (0..20) |_| {
        for (0..2) |_| {
            all.slots[fighter].object.root.commitNext();
            game.motion.moveSlot(world, fighter);
        }
        tick += 1;
        clock += 2 * gameobj.ticks_per_step;
        sender.take(all, world.shipStats(), tick, clock);
        try std.testing.expectEqual(null, try sender.page(all, 0, tick, clock, &buffer));
    }
}

test "a client takes each of the host's moments once, until it says it holds them" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const enemy = try mission.add(.of(.predator), .{ 100, 200, 300 });

    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);
    var buffer: [1400]u8 = undefined;
    sender.take(all, null, 10, 100);
    try replica.receive((try sender.page(all, 0, 10, 100, &buffer)).?);
    sender.ack(0, replica.serials[0], 10);

    // A moment goes with the next message, even one that carries no state.
    var moment: game.moments.Moment = .{ .kind = .{ .started = .explode } };
    moment.state.explode.end = 345;
    moment.made[0] = enemy;
    sender.note(&.of(all, enemy, &moment), 11, 105);
    sender.take(all, null, 11, 110);
    const first = (try sender.page(all, 0, 11, 110, &buffer)).?;
    try replica.receive(first);
    try std.testing.expectEqual(1, replica.pendingMoments().len);
    const noted = replica.pendingMoments()[0];
    try std.testing.expectEqual(105, noted.due);
    try std.testing.expectEqual(enemy, noted.body.slot);
    try std.testing.expectEqual(all.reuses[enemy], noted.body.made[0].?.reuse);
    const taken = noted.asMoment();
    try std.testing.expectEqual(345, taken.state.explode.end);
    try std.testing.expectEqual(game.moments.Kind{ .started = .explode }, taken.kind);

    // It waits for the round trip before it goes again, and the client takes it once.
    sender.peers[0].round_trip = 2;
    try std.testing.expectEqual(null, try sender.page(all, 0, 12, 120, &buffer));
    const again = (try sender.page(all, 0, 14, 140, &buffer)).?;
    try replica.receive(again);
    try std.testing.expectEqual(1, replica.pendingMoments().len);
    replica.dropMoment(0);

    // Once the client holds it, it goes no more.
    sender.ack(0, replica.serials[0], 14);
    try std.testing.expectEqual(null, try sender.page(all, 0, 20, 200, &buffer));

    // A pilot who joins doesn't show what happened before.
    sender.note(&.of(all, enemy, &moment), 21, 210);
    sender.forget(0);
    replica.reset();
    sender.take(all, null, 21, 210);
    try replica.receive((try sender.page(all, 0, 21, 210, &buffer)).?);
    try std.testing.expectEqual(0, replica.pendingMoments().len);
}

test "every moment reaches a client once and in order through lost messages and a changing ping" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const enemy = try mission.add(.of(.predator), .{ 100, 200, 300 });

    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);

    // Messages and acks each take 1 to 12 ticks, so they pass each other, and one in ten is lost.
    const Flight = struct { at: u32, bytes: [1400]u8 = undefined, len: usize = 0, serial: u16 = 0 };
    var to_client: [64]Flight = undefined;
    var to_client_count: usize = 0;
    var to_host: [1024]Flight = undefined;
    var to_host_count: usize = 0;
    var prng: std.Random.DefaultPrng = .init(1699);
    const random = prng.random();

    var noted: i32 = 0;
    var taken: i32 = 0;
    var buffer: [1400]u8 = undefined;
    var tick: u32 = 1;
    while (tick < 3000) : (tick += 1) {
        const clock: i32 = @intCast(tick * 10);
        if (tick < 2500 and tick % 3 == 0) {
            noted += 1;
            var moment: game.moments.Moment = .{ .kind = .{ .started = .explode } };
            moment.state.explode.end = noted;
            sender.note(&.of(all, enemy, &moment), tick, clock);
        }
        sender.take(all, null, tick, clock);
        if (try sender.page(all, 0, tick, clock, &buffer)) |bytes| {
            if (random.uintLessThan(u8, 10) != 0) {
                const flight = &to_client[to_client_count];
                flight.* = .{ .at = tick + random.intRangeAtMost(u32, 1, 12), .len = bytes.len };
                @memcpy(flight.bytes[0..bytes.len], bytes);
                to_client_count += 1;
            }
        }
        var place: usize = 0;
        while (place < to_client_count) {
            if (to_client[place].at > tick) {
                place += 1;
                continue;
            }
            try replica.receive(to_client[place].bytes[0..to_client[place].len]);
            to_client[place] = to_client[to_client_count - 1];
            to_client_count -= 1;
            for (replica.serials) |serial| if (serial != 0 and random.uintLessThan(u8, 10) != 0) {
                to_host[to_host_count] = .{ .at = tick + random.intRangeAtMost(u32, 1, 12), .serial = serial };
                to_host_count += 1;
            };
        }
        // The client shows its moments in the order the host noted them.
        while (replica.pendingMoments().len > 0) {
            taken += 1;
            try std.testing.expectEqual(taken, replica.pendingMoments()[0].asMoment().state.explode.end);
            replica.dropMoment(0);
        }
        place = 0;
        while (place < to_host_count) {
            if (to_host[place].at > tick) {
                place += 1;
                continue;
            }
            sender.ack(0, to_host[place].serial, tick);
            to_host[place] = to_host[to_host_count - 1];
            to_host_count -= 1;
        }
    }
    try std.testing.expect(noted > 800);
    try std.testing.expectEqual(noted, taken);
}

test "the order's state travels for the orders a client shows" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const ship = try mission.add(.of(.predator), .{ 0, 0, 0 });
    const slot = mission.slot(ship);
    slot.object.order_count = 1;
    slot.orders[0].order = .fly_aimlessly;
    slot.state.bytes = @splat(0x5A);
    try std.testing.expectEqual(OrderState.none, Record.of(slot).state);
    slot.orders[0].order = .explode;
    slot.state.explode.end = 77;
    const record: Record = .of(slot);
    var held: game.aigeneric.State = .{ .bytes = @splat(0) };
    record.state.copyTo(&held);
    try std.testing.expectEqual(77, held.explode.end);
}

test "a client holds a launching ship on its carrier as the host's launch does" {
    const gpa = std.testing.allocator;
    const math = engine.surrender.math;
    var host: gameobj.testing.Mission = undefined;
    try host.init(gpa);
    defer host.deinit();
    var client: gameobj.testing.Mission = undefined;
    try client.init(gpa);
    defer client.deinit();
    var ships: [2]u16 = undefined;
    var carriers: [2]u16 = undefined;
    for ([_]*gameobj.testing.Mission{ &host, &client }, &ships, &carriers) |mission, *ship, *carrier| {
        _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
        mission.objects.players = 1;
        carrier.* = try mission.add(.of(.reliant), .{ 0, 0, 1000 });
        ship.* = try mission.add(.of(.predator), .{ 0, -20, 1000 });
    }
    // The host's launch has the ship ride the carrier's root, 20 below it.
    _ = try game.aigeneric.pushShip(host.orders(), ships[0], .launch, carriers[0], 0);
    const riding = host.slot(ships[0]);
    riding.riding = .{ .object = .of(host.objects, carriers[0]) };
    riding.state.launch.attached = true;
    riding.state.launch.position = .of(.{ 0, -20, 0 });
    riding.state.launch.orientation = math.identity;
    const record: Record = .of(riding);
    try std.testing.expect(record.seat != null);
    // The client takes it, and holds it under its own carrier wherever that is drawn.
    record.copyTo(client.slot(ships[1]));
    client.slot(carriers[1]).drawn.position = .{ 50, 0, 1000 };
    try std.testing.expect(game.launch.hold(client.objects, ships[1]));
    try std.testing.expectEqual(math.Vector{ 50, -20, 1000 }, client.slot(ships[1]).drawn.position);
    // Once the host lets it go, the client does too.
    riding.state.launch.attached = false;
    const released: Record = .of(riding);
    try std.testing.expectEqual(null, released.seat);
    released.copyTo(client.slot(ships[1]));
    try std.testing.expect(!game.launch.hold(client.objects, ships[1]));
}

test "a change from a state the client no longer has asks the host to start over" {
    const gpa = std.testing.allocator;
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(gpa);
    defer mission.deinit();
    const all = mission.objects;
    _ = try mission.add(.of(.predator), .{ 0, 0, 0 });
    all.players = 1;
    const enemy = try mission.add(.of(.predator), .{ 100, 0, 0 });
    const sender = try Sender.allocate(gpa);
    defer gpa.destroy(sender);
    const replica = try Replica.allocate(gpa);
    defer gpa.destroy(replica);
    var buffer: [1400]u8 = undefined;
    sender.take(all, null, 10, 100);
    try replica.receive((try sender.page(all, 0, 10, 100, &buffer)).?);
    sender.ack(0, replica.serials[0], 10);
    replica.reset();
    all.slots[enemy].object.armor.fore = 1;
    sender.take(all, null, 11, 110);
    try replica.receive((try sender.page(all, 0, 11, 110, &buffer)).?);
    try std.testing.expectEqual(0, replica.lost);
    try std.testing.expectEqual(0, replica.serials[0]);
    // The host starts over once, however many inputs ask it to.
    sender.startOver(0, replica.lost.?);
    sender.startOver(0, replica.lost.?);
    try std.testing.expectEqual(1, sender.peers[0].epoch);
    sender.take(all, null, 12, 120);
    try replica.receive((try sender.page(all, 0, 12, 120, &buffer)).?);
    try std.testing.expectEqual(null, replica.lost);
    try std.testing.expectEqual(1, replica.at(enemy, 12).?.record.object.armor.fore);
}
