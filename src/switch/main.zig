//! The program's root on the Nintendo Switch: it gives the standard library the system it has no
//! support for (`io.zig`), then runs the game's own `main`.

const std = @import("std");
const game = @import("game");
const horizon = @import("io.zig");

pub const os = struct {
    pub const PATH_MAX = horizon.max_path;
    pub const NAME_MAX = 255;
    pub const heap = struct {
        pub const page_allocator = std.heap.c_allocator;
    };
};

pub const std_options: std.Options = .{
    .logFn = game.std_options.logFn,
    .page_size_min = 4096,
    .page_size_max = 4096,
};
pub const std_options_debug_threaded_io = null;
pub const std_options_debug_io: std.Io = horizon.io;
pub const std_options_cwd = horizon.cwd;

pub const panic = std.debug.FullPanic(panicked);

fn panicked(message: []const u8, first: ?usize) noreturn {
    @branchHint(.cold);
    nx_panic(message.ptr, message.len, first orelse @returnAddress());
}

extern fn nx_panic(message: [*]const u8, size: usize, from: usize) noreturn;
extern fn nx_prepare() void;
extern fn nx_open_terminal(path: [*:0]const u8) void;

/// The game's drawing thread needs more stack than the 1 MiB the homebrew loader gives `main`.
const stack_size = 16 * 1024 * 1024;

/// More options for the game, separated by spaces or lines, in a file beside the program.
const options_name = "options.txt";

const Program = struct {
    args: []const [*:0]const u8,
    status: u8 = 1,

    fn run(raw: ?*anyopaque) callconv(.c) void {
        const program: *Program = @ptrCast(@alignCast(raw.?));
        program.status = program.play() catch |err| status: {
            std.log.err("{s}", .{@errorName(err)});
            break :status 1;
        };
    }

    fn play(program: Program) !u8 {
        const gpa = std.heap.c_allocator;
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        var environ: std.process.Environ.Map = .init(gpa);
        defer environ.deinit();

        var args: std.ArrayList([*:0]const u8) = .empty;
        try args.appendSlice(arena.allocator(), program.args);
        if (args.items.len == 0) try args.append(arena.allocator(), "openreliant");
        if (std.Io.Dir.cwd().readFileAlloc(horizon.io, options_name, arena.allocator(), .limited(4096))) |text| {
            var words = std.mem.tokenizeAny(u8, text, " \t\r\n");
            while (words.next()) |word| try args.append(arena.allocator(), try arena.allocator().dupeSentinel(u8, word, 0));
        } else |_| {}

        return game.main(.{
            .minimal = .{ .environ = .empty, .args = .{ .vector = args.items } },
            .arena = &arena,
            .gpa = gpa,
            .io = horizon.io,
            .environ_map = &environ,
            .preopens = .empty,
        });
    }
};

export fn main(argc: c_int, argv: [*]const [*:0]const u8) c_int {
    nx_prepare();
    nx_open_terminal("terminal.log");
    horizon.setUp(if (argc > 0) std.mem.span(argv[0]) else "");
    var program: Program = .{ .args = argv[0..@intCast(argc)] };
    const thread = horizon.Thread.start(Program.run, &program, stack_size, true) orelse return 1;
    thread.join();
    return program.status;
}
