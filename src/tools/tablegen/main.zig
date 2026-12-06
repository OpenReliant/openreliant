//! tablegen: derives the engine's static tables from the game binary.
//!
//!     tablegen opcodes <LANCER.EXE> <disassembly.asm> <output.zig>
//!     tablegen commands <LANCER.EXE> <output.zig>
//!     tablegen conditions <LANCER.EXE> <output.zig>
//!     tablegen models <LANCER.EXE> <disassembly.asm> <output.zig>
//!     tablegen flight <LANCER.EXE> <output.zig>
//!     tablegen combat <LANCER.EXE> <output.zig>
//!     tablegen guns <LANCER.EXE> <output.zig>
//!     tablegen sounds <LANCER.EXE> <output.zig>
//!     tablegen controls <LANCER.EXE> <output.zig>
//!     tablegen orders <LANCER.EXE> <output.zig>
//!     tablegen maneuvers <LANCER.EXE> <output.zig>
//!     tablegen views <LANCER.EXE> <output.zig>
//!     tablegen objectives <LANCER.EXE> <output.zig>
//!     tablegen itac <LANCER.EXE> <output.zig>
//!     tablegen sequences <LANCER.EXE> <output.zig>
//!     tablegen speech <LANCER.EXE> <output.zig>
//!     tablegen faces <LANCER.EXE> <output.zig>
//!     tablegen pool <LANCER.EXE> <output.zig>
//!     tablegen rooms <LANCER.EXE> <output.zig>
//!     tablegen locker <LANCER.EXE> <output.zig>
//!     tablegen menus <LANCER.EXE> <output.zig>
//!     tablegen sources <LANCER.EXE> <disassembly.asm> <strings.tsv> <output.zig>
//!
//! `opcodes`: the VM dispatches on a byte through a table of handler addresses. Reading that table
//! gives the opcode set, and following each handler gives the size and shape of the instruction it
//! decodes. `disassembly.asm` is what `make ghidra-export` writes for the payload executable.
//!
//! `commands`: the Executor catalogue that `0x21 command` indexes, which needs only the binary.
//!
//! `conditions`: the trigger condition catalogue, which also needs only the binary.
//!
//! `models`: the model of each ship type, and the models mounted on attachment points, which the
//! engine loads in code that the listing lets this follow.
//!
//! `flight`: the word of each ship type's flight stats that the executable holds: how the AI
//! turns it.
//!
//! `combat`: the words of each ship type's combat stats that the executable holds: whether it can
//! be targeted, its name, its class and its side.
//!
//! `guns`: the words of each gun type's record that the executable holds: what a shot costs the
//! ship, the sound it makes and how often that sound is heard.
//!
//! `sounds`: the 3D sounds' definitions, the voice classes they play on, and how the player's
//! engine sounds for each ship type.
//!
//! `controls`: the player's actions and the bindings the game starts with.
//!
//! `orders`: the orders objects follow, with their routines, flags and priorities.
//!
//! `maneuvers`: the combat maneuvers' scripts, their opcodes' routines and Fight's choice lists.
//!
//! `views`: the camera's views, with the string that names each and its two flags.
//!
//! `objectives`: the strings that name each mission's objectives.
//!
//! `itac`: the ITAC's tables: the shapes it lights under the pointer, the strings of each
//! mission's debriefing by the rating its script gave it, its news items, its video reports, the
//! fighters, capital ships, squadrons and personnel of either side, and its KILLBOARD's pilots.
//!
//! `sequences`: how each capital ship type that splits in two as its hull is destroyed does so.
//!
//! `speech`: the speech codec's tables, the levels of its reflection coefficients and the code
//! its pulses are read with.
//!
//! `faces`: the pilots' faces, the string that names each pilot, its side and the films of its
//! face.
//!
//! `pool`: the pilots that replace the wingmen who die, in the order the game takes them.
//!
//! `locker`: where the locker shows each medal and ribbon, on each carrier, and its shape on each
//! frame of the lid's movie.
//!
//! `menus`: where the pointer finds the items of the main menu, of the YES or NO dialog and of the
//! video screen.
//!
//! `rooms`: the views of the Reliant's rooms and the Yamato's, with their hotspots, movies,
//! labels, exits and actions.
//!
//! `sources`: the source files the payload was compiled from, in link order, and the code known to
//! be each one's, from the paths their assertions hold. `strings.tsv` is the export's too.
//!
//! All come straight out of the binary, so the tables written are transcripts of the engine rather
//! than readings of the mission files.

const std = @import("std");
const Io = std.Io;

const openreliant = @import("openreliant");
const max_file_size = openreliant.engine.files.max_file_size;

// The tables' files are `pub`, so that the test block at the end runs their tests.
pub const combat = @import("combat.zig");
pub const commands = @import("commands.zig");
pub const itac = @import("itac.zig");
pub const conditions = @import("conditions.zig");
pub const controls = @import("controls.zig");
pub const eval = @import("eval.zig");
pub const faces = @import("faces.zig");
pub const pool = @import("pool.zig");
pub const flight = @import("flight.zig");
pub const gun_stats = @import("guns.zig");
pub const sound_tables = @import("sounds.zig");
pub const image = @import("image.zig");
pub const locker = @import("locker.zig");
pub const menus = @import("menus.zig");
pub const maneuvers = @import("maneuvers.zig");
pub const models = @import("models.zig");
pub const orders = @import("orders.zig");
pub const rooms = @import("rooms.zig");
pub const sources = @import("sources.zig");
pub const sequences = @import("sequences.zig");
pub const speech = @import("speech.zig");
pub const statements = @import("statements.zig");
pub const views = @import("views.zig");
pub const objectives = @import("objectives.zig");
pub const x86 = @import("x86.zig");
pub const zig_text = @import("zig_text.zig");

/// Virtual address of the dispatch table, found from the `CALL dword ptr [...]` that the
/// interpreter's inner loop makes.
const dispatch_table: u32 = 0x004F6350;

/// Entries the table could hold. The real one is shorter; where it ends is worked out below.
const max_opcodes = 256;

const Handler = struct {
    opcode: u8,
    address: u32,
    shape: eval.Shape,
    /// Whether the instruction starts a statement (`statements.read`).
    starts_statement: bool,
};

const usage =
    \\usage: tablegen opcodes <LANCER.EXE> <disassembly.asm> <output.zig>
    \\       tablegen commands <LANCER.EXE> <output.zig>
    \\       tablegen conditions <LANCER.EXE> <output.zig>
    \\       tablegen models <LANCER.EXE> <disassembly.asm> <output.zig>
    \\       tablegen flight <LANCER.EXE> <output.zig>
    \\       tablegen combat <LANCER.EXE> <output.zig>
    \\       tablegen guns <LANCER.EXE> <output.zig>
    \\       tablegen sounds <LANCER.EXE> <output.zig>
    \\       tablegen controls <LANCER.EXE> <output.zig>
    \\       tablegen orders <LANCER.EXE> <output.zig>
    \\       tablegen maneuvers <LANCER.EXE> <output.zig>
    \\       tablegen views <LANCER.EXE> <output.zig>
    \\       tablegen objectives <LANCER.EXE> <output.zig>
    \\       tablegen itac <LANCER.EXE> <output.zig>
    \\       tablegen sequences <LANCER.EXE> <output.zig>
    \\       tablegen speech <LANCER.EXE> <output.zig>
    \\       tablegen faces <LANCER.EXE> <output.zig>
    \\       tablegen pool <LANCER.EXE> <output.zig>
    \\       tablegen rooms <LANCER.EXE> <output.zig>
    \\       tablegen locker <LANCER.EXE> <output.zig>
    \\       tablegen menus <LANCER.EXE> <output.zig>
    \\       tablegen sources <LANCER.EXE> <disassembly.asm> <strings.tsv> <output.zig>
    \\
;

const Mode = union(enum) {
    opcodes: struct { binary: []const u8, listing: []const u8, output: []const u8 },
    commands: struct { binary: []const u8, output: []const u8 },
    conditions: struct { binary: []const u8, output: []const u8 },
    models: struct { binary: []const u8, listing: []const u8, output: []const u8 },
    flight: struct { binary: []const u8, output: []const u8 },
    combat: struct { binary: []const u8, output: []const u8 },
    guns: struct { binary: []const u8, output: []const u8 },
    sounds: struct { binary: []const u8, output: []const u8 },
    controls: struct { binary: []const u8, output: []const u8 },
    orders: struct { binary: []const u8, output: []const u8 },
    maneuvers: struct { binary: []const u8, output: []const u8 },
    views: struct { binary: []const u8, output: []const u8 },
    objectives: struct { binary: []const u8, output: []const u8 },
    itac: struct { binary: []const u8, output: []const u8 },
    sequences: struct { binary: []const u8, output: []const u8 },
    speech: struct { binary: []const u8, output: []const u8 },
    faces: struct { binary: []const u8, output: []const u8 },
    pool: struct { binary: []const u8, output: []const u8 },
    rooms: struct { binary: []const u8, output: []const u8 },
    locker: struct { binary: []const u8, output: []const u8 },
    menus: struct { binary: []const u8, output: []const u8 },
    sources: struct { binary: []const u8, listing: []const u8, strings: []const u8, output: []const u8 },

    /// The mode `args` names, then its paths in the order its fields list them.
    fn parse(args: []const [:0]const u8) ?Mode {
        if (args.len == 0) return null;
        const tag = std.meta.stringToEnum(std.meta.Tag(Mode), args[0]) orelse return null;
        const rest = args[1..];
        switch (tag) {
            inline else => |mode| {
                const Paths = @FieldType(Mode, @tagName(mode));
                const names = @typeInfo(Paths).@"struct".field_names;
                if (rest.len != names.len) return null;
                var paths: Paths = undefined;
                inline for (names, 0..) |name, i| @field(paths, name) = rest[i];
                return @unionInit(Mode, @tagName(mode), paths);
            },
        }
    }
};

/// The most of Ghidra's listing this reads: it is not one of the game's files, and runs longer.
const max_listing_size = std.fmt.parseIntSizeSuffix("256MiB", 10) catch unreachable;

/// The payload executable at `path`, read whole, as a reader of its memory.
fn loadBinary(init: std.process.Init, arena: std.mem.Allocator, path: []const u8) !image.Reader {
    const binary = try Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(max_file_size));
    return .init(try .parse(binary), binary);
}

/// The Ghidra export's file at `path`, read whole.
fn loadExport(init: std.process.Init, arena: std.mem.Allocator, path: []const u8) ![]u8 {
    return Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(max_listing_size));
}

/// Writes the file at `path` with `emitFn`, which takes the writer and then `args`.
fn writeOutput(init: std.process.Init, path: []const u8, comptime emitFn: anytype, args: anytype) !void {
    var buffer: [16 << 10]u8 = undefined;
    var out: Io.File.Writer = .init(try Io.Dir.cwd().createFile(init.io, path, .{}), init.io, &buffer);
    defer out.file.close(init.io);
    try @call(.auto, emitFn, .{&out.interface} ++ args);
    try out.interface.flush();
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const mode = Mode.parse(args[1..]) orelse {
        std.debug.print("{s}", .{usage});
        return 2;
    };
    return switch (mode) {
        .opcodes => |paths| opcodes(init, arena, paths),
        .commands => |paths| catalogue(init, arena, paths),
        .conditions => |paths| conditionCatalogue(init, arena, paths),
        .models => |paths| modelTables(init, arena, paths),
        .flight => |paths| flightTable(init, arena, paths),
        .combat => |paths| combatTable(init, arena, paths),
        .guns => |paths| gunTable(init, arena, paths),
        .sounds => |paths| soundTables(init, arena, paths),
        .controls => |paths| controlTable(init, arena, paths),
        .orders => |paths| orderTable(init, arena, paths),
        .maneuvers => |paths| maneuverTable(init, arena, paths),
        .views => |paths| viewTable(init, arena, paths),
        .objectives => |paths| objectiveTable(init, arena, paths),
        .itac => |paths| itacTables(init, arena, paths),
        .sequences => |paths| sequenceTable(init, arena, paths),
        .speech => |paths| speechTables(init, arena, paths),
        .faces => |paths| faceTable(init, arena, paths),
        .pool => |paths| poolTable(init, arena, paths),
        .rooms => |paths| roomTable(init, arena, paths),
        .locker => |paths| lockerTables(init, arena, paths),
        .menus => |paths| menuTables(init, arena, paths),
        .sources => |paths| sourceMap(init, arena, paths),
    };
}

fn catalogue(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "commands")) !u8 {
    const all = try commands.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, commands.emit, .{all});
    std.debug.print("{d} commands -> {s}\n", .{ all.len, paths.output });
    return 0;
}

fn conditionCatalogue(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "conditions")) !u8 {
    const catalogue_read = try conditions.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, conditions.emit, .{catalogue_read});
    std.debug.print("{d} conditions -> {s}\n", .{ catalogue_read.conditions.len, paths.output });
    return 0;
}

fn modelTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "models")) !u8 {
    const reader = try loadBinary(init, arena, paths.binary);
    const tables = try models.read(arena, reader, try x86.parse(arena, try loadExport(init, arena, paths.listing)));
    try writeOutput(init, paths.output, models.emit, .{tables});
    std.debug.print("{d} ship types and the attachment models -> {s}\n", .{ tables.ship_types.len, paths.output });
    return 0;
}

fn flightTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "flight")) !u8 {
    const types = try flight.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, flight.emit, .{types});
    std.debug.print("{d} ship types' turns -> {s}\n", .{ types.len, paths.output });
    return 0;
}

fn combatTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "combat")) !u8 {
    const types = try combat.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, combat.emit, .{types});
    std.debug.print("{d} ship types' combat words -> {s}\n", .{ types.len, paths.output });
    return 0;
}

fn gunTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "guns")) !u8 {
    const types = try gun_stats.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, gun_stats.emit, .{types});
    std.debug.print("{d} gun types' own words -> {s}\n", .{ types.len, paths.output });
    return 0;
}

fn soundTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "sounds")) !u8 {
    const tables = try sound_tables.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, sound_tables.emit, .{tables});
    std.debug.print("{d} 3D sounds, their voice classes and the engines -> {s}\n", .{ tables.definitions.len, paths.output });
    return 0;
}

fn controlTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "controls")) !u8 {
    const binary = try loadBinary(init, arena, paths.binary);
    const bindings = try controls.read(arena, binary);
    try writeOutput(init, paths.output, controls.emit, .{ bindings, try controls.readKeys(arena, binary), try controls.readList(arena, binary) });
    std.debug.print("{d} actions -> {s}\n", .{ bindings.len, paths.output });
    return 0;
}

fn objectiveTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "objectives")) !u8 {
    const rows = try objectives.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, objectives.emit, .{rows});
    std.debug.print("{d} rows of objectives -> {s}\n", .{ rows.len, paths.output });
    return 0;
}

fn itacTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "itac")) !u8 {
    const tables = try itac.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, itac.emit, .{tables});
    std.debug.print("{d} lit shapes, {d} tables of debriefings, {d} news items, {d} video reports, {d} and {d} fighters, {d} and {d} capital ships, {d} and {d} squadrons, {d} and {d} personnel and {d} pilots -> {s}\n", .{ tables.lit_shapes.len, tables.debriefings.len, tables.news.len, tables.videos.len, tables.fighters[0].len, tables.fighters[1].len, tables.ships[0].len, tables.ships[1].len, tables.squadrons[0].len, tables.squadrons[1].len, tables.personnel[0].len, tables.personnel[1].len, tables.pilots.len, paths.output });
    return 0;
}

fn viewTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "views")) !u8 {
    const records = try views.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, views.emit, .{records});
    std.debug.print("{d} views -> {s}\n", .{ records.len, paths.output });
    return 0;
}

fn sequenceTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "sequences")) !u8 {
    const records = try sequences.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, sequences.emit, .{records});
    std.debug.print("{d} explosion sequences -> {s}\n", .{ records.len, paths.output });
    return 0;
}

fn speechTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "speech")) !u8 {
    const tables = try speech.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, speech.emit, .{tables});
    std.debug.print("{d} levels and {d} symbols -> {s}\n", .{ tables.levels.len, tables.records.len, paths.output });
    return 0;
}

fn faceTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "faces")) !u8 {
    const found = try faces.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, faces.emit, .{found});
    std.debug.print("{d} pilots' faces -> {s}\n", .{ found.len, paths.output });
    return 0;
}

fn poolTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "pool")) !u8 {
    const found = try pool.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, pool.emit, .{found});
    std.debug.print("{d} pilots of the pool -> {s}\n", .{ found.len, paths.output });
    return 0;
}

fn roomTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "rooms")) !u8 {
    const entries = comptime blk: {
        const values = std.enums.values(openreliant.engine.game.interface.rooms.Entry);
        var addresses: [values.len]u32 = undefined;
        for (&addresses, values) |*address, entry| address.* = @backingInt(entry);
        break :blk addresses;
    };
    const found = try rooms.read(arena, try loadBinary(init, arena, paths.binary), &entries);
    try writeOutput(init, paths.output, rooms.emit, .{found});
    std.debug.print("{d} views of the rooms -> {s}\n", .{ found.len, paths.output });
    return 0;
}

fn lockerTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "locker")) !u8 {
    const tables = try locker.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, locker.emit, .{tables});
    std.debug.print("{d} tables of the locker's medals and ribbons -> {s}\n", .{ tables.values.len, paths.output });
    return 0;
}

fn menuTables(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "menus")) !u8 {
    const tables = try menus.read(try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, menus.emit, .{tables});
    std.debug.print("the front end's tables of the main menu, the dialog and the video screen -> {s}\n", .{paths.output});
    return 0;
}

fn orderTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "orders")) !u8 {
    const table = try orders.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, orders.emit, .{ table, try orders.identifiers(arena, table.orders) });
    std.debug.print("{d} orders in {d} groups -> {s}\n", .{ table.orders.len, table.groups.len, paths.output });
    return 0;
}

fn maneuverTable(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "maneuvers")) !u8 {
    const table = try maneuvers.read(arena, try loadBinary(init, arena, paths.binary));
    try writeOutput(init, paths.output, maneuvers.emit, .{ arena, table });
    std.debug.print("{d} maneuvers -> {s}\n", .{ table.maneuvers.len, paths.output });
    return 0;
}

fn opcodes(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "opcodes")) !u8 {
    const reader = try loadBinary(init, arena, paths.binary);
    const listing = try loadExport(init, arena, paths.listing);

    const base = reader.base;
    const text = reader.image.sectionByName(".text") orelse {
        std.debug.print("{s}: no .text section\n", .{paths.binary});
        return 1;
    };
    const text_start = base + text.virtual_address;
    const text_end = text_start + text.virtual_size;

    const entries = reader.records(u32, dispatch_table, max_opcodes) catch {
        std.debug.print("dispatch table at {x} is not in the image\n", .{dispatch_table});
        return 1;
    };

    const starts = statements.read(reader) catch |err| {
        std.debug.print("vm_starts_statement at {x:0>8}: {t}\n", .{ statements.function, err });
        return 1;
    };

    const functions = try x86.parse(arena, listing);
    var by_address: std.AutoHashMapUnmanaged(u32, x86.Function) = .empty;
    for (functions) |function| try by_address.put(arena, function.address, function);

    // The table runs from its start to the first entry that is neither empty nor a code address.
    // Past that point the data is some other structure, which holds values that happen to look
    // like addresses.
    var handlers: std.ArrayList(Handler) = .empty;
    var length: usize = 0;
    for (entries, 0..) |entry, opcode| {
        if (entry == 0) continue;
        if (entry < text_start or entry >= text_end) break;
        length = opcode + 1;

        const handler = by_address.get(entry) orelse {
            std.debug.print("opcode {x:0>2}: no function at {x:0>8} in the listing\n", .{ opcode, entry });
            return 1;
        };
        const shape = eval.analyze(arena, handler) catch |err| {
            std.debug.print("opcode {x:0>2} ({s}): {t}\n", .{ opcode, handler.name, err });
            return 1;
        };
        try handlers.append(arena, .{ .opcode = @intCast(opcode), .address = entry, .shape = shape, .starts_statement = starts[opcode] });
    }

    try writeOutput(init, paths.output, emit, .{ handlers.items, length });
    std.debug.print("{d} opcodes over a table of {d} entries -> {s}\n", .{
        handlers.items.len, length, paths.output,
    });
    return 0;
}

fn emit(w: *Io.Writer, handlers: []const Handler, length: usize) !void {
    try w.print(
        \\//! The mission script VM's instruction set.
        \\//!
        \\//! Generated by `src/tools/tablegen` from the payload executable's dispatch table at
        \\//! 0x{[table]X:0>8}, which holds {[length]d} entries. Do not edit by hand; run `make vm-opcodes`.
        \\
        \\const assert = @import("std").debug.assert;
        \\
        \\const dte = @import("../../formats/dte.zig");
        \\
        \\/// What an instruction does to the instruction pointer.
        \\pub const Form = enum {{
        \\    /// Execution continues at the instruction after the operands.
        \\    sequential,
        \\    /// The operand bytes hold a displacement, relative to their own position, to where
        \\    /// execution resumes. The instruction itself still ends after them.
        \\    branch,
        \\    /// The one operand byte is a total length, covering itself: `length - 1` bytes of
        \\    /// inline data follow it, and execution resumes after them.
        \\    inline_data,
        \\    /// Control passes somewhere a linear decoder cannot follow.
        \\    transfer,
        \\}};
        \\
        \\pub const Info = struct {{
        \\    /// The opcode, by its name (`dte.Opcode`).
        \\    opcode: dte.Opcode,
        \\    /// Operand bytes between the opcode and the next instruction. For `inline_data` this
        \\    /// counts only the length byte.
        \\    operands: u8,
        \\    form: Form,
        \\    /// Whether execution can continue at the instruction after the operands. Where it
        \\    /// cannot, the bytes that follow are reached only by a branch, so a linear sweep
        \\    /// would decode whatever happens to sit there.
        \\    falls_through: bool,
        \\    /// Whether the instruction starts a statement, which a step of the editor link stops before
        \\    /// (`vm_starts_statement`, 0x{[statements]X:0>8}).
        \\    starts_statement: bool,
        \\    /// Address of the handler in the payload executable.
        \\    handler: u32,
        \\}};
        \\
        \\/// Every opcode the VM implements, in order.
        \\pub const table = [_]Info{{
        \\
    , .{ .table = dispatch_table, .length = length, .statements = statements.function });

    for (handlers) |handler| {
        try w.writeAll("    .{ .opcode = ");
        try zig_text.enumValue(w, @as(openreliant.dte.Opcode, @fromBackingInt(handler.opcode)));
        try w.print(
            ", .operands = {d}, .form = .{t}, .falls_through = {}, .starts_statement = {}, .handler = 0x{X:0>8} }},\n",
            .{ handler.shape.operands, handler.shape.form, handler.shape.falls_through, handler.starts_statement, handler.address },
        );
    }

    try w.writeAll(
        \\};
        \\
        \\comptime {
        \\    // `find` relies on the order.
        \\    for (table[1..], table[0 .. table.len - 1]) |next, previous| assert(@backingInt(next.opcode) > @backingInt(previous.opcode));
        \\}
        \\
        \\/// Looks up `opcode`, or null when the VM has no handler for it.
        \\pub fn find(opcode: dte.Opcode) ?Info {
        \\    // The table is sorted, and short enough that a scan beats anything cleverer.
        \\    for (table) |info| {
        \\        if (info.opcode == opcode) return info;
        \\        if (@backingInt(info.opcode) > @backingInt(opcode)) break;
        \\    }
        \\    return null;
        \\}
        \\
        \\test find {
        \\    const std = @import("std");
        \\    try std.testing.expect(find(table[0].opcode) != null);
        \\    try std.testing.expect(find(@fromBackingInt(0x00)) == null);
        \\}
        \\
    );
}

fn sourceMap(init: std.process.Init, arena: std.mem.Allocator, paths: @FieldType(Mode, "sources")) !u8 {
    const reader = try loadBinary(init, arena, paths.binary);
    const code = try sources.functions(arena, try loadExport(init, arena, paths.listing));
    if (code.len == 0) return error.EmptyListing;
    const strings = try sources.stringAddresses(arena, try loadExport(init, arena, paths.strings));
    const files = try sources.read(arena, reader, code, strings);
    try writeOutput(init, paths.output, sources.emit, .{ code[0].address, files });

    var placed: usize = 0;
    for (files) |file| placed += @intFromBool(file.code != null);
    std.debug.print("{d} source files, {d} with code placed -> {s}\n", .{ files.len, placed, paths.output });
    return 0;
}

test Mode {
    const both = Mode.parse(&.{ "commands", "LANCER.EXE", "out.zig" }).?;
    try std.testing.expectEqualStrings("out.zig", both.commands.output);
    try std.testing.expectEqual(@as(?Mode, null), Mode.parse(&.{ "opcodes", "LANCER.EXE" }));
    try std.testing.expectEqual(@as(?Mode, null), Mode.parse(&.{"bogus"}));

    const models_mode = Mode.parse(&.{ "models", "LANCER.EXE", "disassembly.asm", "out.zig" }).?;
    try std.testing.expectEqualStrings("disassembly.asm", models_mode.models.listing);
    const controls_mode = Mode.parse(&.{ "controls", "LANCER.EXE", "out.zig" }).?;
    try std.testing.expectEqualStrings("out.zig", Mode.parse(&.{ "combat", "LANCER.EXE", "out.zig" }).?.combat.output);
    try std.testing.expectEqualStrings("out.zig", Mode.parse(&.{ "flight", "LANCER.EXE", "out.zig" }).?.flight.output);
    try std.testing.expectEqualStrings("LANCER.EXE", controls_mode.controls.binary);
    try std.testing.expectEqual(@as(?Mode, null), Mode.parse(&.{ "controls", "LANCER.EXE" }));
    try std.testing.expectEqualStrings("out.zig", Mode.parse(&.{ "views", "LANCER.EXE", "out.zig" }).?.views.output);
    const sources_mode = Mode.parse(&.{ "sources", "LANCER.EXE", "disassembly.asm", "strings.tsv", "out.zig" }).?;
    try std.testing.expectEqualStrings("strings.tsv", sources_mode.sources.strings);
}

test {
    std.testing.refAllDecls(@This());
}

test "emit writes the committed table again" {
    const testing = @import("testing.zig");
    const committed = openreliant.engine.vm.opcodes.table;
    var handlers: [committed.len]Handler = undefined;
    for (&handlers, committed) |*handler, entry| {
        handler.* = .{
            .opcode = @backingInt(entry.opcode),
            .address = entry.handler,
            .shape = .{ .operands = entry.operands, .form = std.meta.stringToEnum(eval.Form, @tagName(entry.form)).?, .falls_through = entry.falls_through },
            .starts_statement = entry.starts_statement,
        };
    }
    var out: Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    // The table runs to the last opcode a handler implements.
    try emit(&out.writer, &handlers, @as(usize, @backingInt(committed[committed.len - 1].opcode)) + 1);
    try testing.expectCommitted(@embedFile("committed opcodes"), out.written());
}
