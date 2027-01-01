//! Threads and the blocking `std.Io` for the work the engine does beside the game: the standard
//! library's, and libnx's on the Nintendo Switch, which it doesn't support.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;

const on_switch = builtin.os.tag == .@"switch";

pub const Thread = if (on_switch) Horizon else std.Thread;
pub const Threaded = if (on_switch) Shared else std.Io.Threaded;

/// A worker's stack on the Switch.
const stack_size = 2 * 1024 * 1024;

const Running = opaque {};
extern fn nx_thread_start(entry: *const fn (?*anyopaque) callconv(.c) void, argument: ?*anyopaque, stack: usize, game: bool) ?*Running;
extern fn nx_thread_join(thread: *Running) void;
extern fn nx_thread_detach(thread: *Running) void;
extern fn nx_core_count() c_uint;

const Horizon = struct {
    running: *Running,

    pub const SpawnError = std.Thread.SpawnError;

    pub fn getCpuCount() error{}!usize {
        return nx_core_count();
    }

    pub fn spawn(_: std.Thread.SpawnConfig, comptime function: anytype, args: anytype) SpawnError!Horizon {
        const Args = @TypeOf(args);
        const gpa = std.heap.c_allocator;
        const Start = struct {
            fn run(raw: ?*anyopaque) callconv(.c) void {
                const boxed: *Args = @ptrCast(@alignCast(raw.?));
                const taken = boxed.*;
                gpa.destroy(boxed);
                @call(.auto, function, taken);
            }
        };
        const boxed = gpa.create(Args) catch return error.SystemResources;
        boxed.* = args;
        const running = nx_thread_start(Start.run, boxed, stack_size, false) orelse {
            gpa.destroy(boxed);
            return error.SystemResources;
        };
        return .{ .running = running };
    }

    pub fn join(thread: Horizon) void {
        nx_thread_join(thread.running);
    }

    pub fn detach(thread: Horizon) void {
        nx_thread_detach(thread.running);
    }
};

/// The program's one `std.Io`, which any thread can use.
const Shared = struct {
    pub fn init(_: Allocator, _: struct {}) Shared {
        return .{};
    }

    pub fn deinit(_: *Shared) void {}

    pub fn io(_: *Shared) std.Io {
        return std.Options.debug_io;
    }
};
