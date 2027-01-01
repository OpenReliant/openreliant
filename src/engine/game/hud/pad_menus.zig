//! The menus a gamepad shows while X or Y is held, in the layouts with layers (`input.pads`): on the
//! left what the buttons do, and for X, on the right, the names to choose a target from. They are the
//! Dreamcast version's, whose addresses these docs give (its `GAME.EXE`, based at `0x00010000`).
//! It lays them out on a screen of 640 by 480. OpenReliant keeps those distances from the sides of
//! the screen and from its middle, and draws the D-pad, the buttons and the marks itself.

const std = @import("std");

const ai = @import("../ai.zig");
const aigeneric = @import("../aigeneric.zig");
const create = @import("../create.zig");
const gameobj = @import("../gameobj.zig");
const hud = @import("../hud.zig");
const input = @import("../../input.zig");
const math = @import("../../surrender/math.zig");
const objects = @import("../objects.zig");
const pads = input.pads;
const target_display = @import("target_display.zig");
const Pen = hud.Pen;

const Colour = [4]f32;

fn rgb(red: f32, green: f32, blue: f32) Colour {
    return .{ red / 255, green / 255, blue / 255, 1 };
}

/// The colours of the words and the arrows (`0x00085750`), and of the name chosen and, in the menu of
/// Y, the words of a button held (`0x00085C78`).
const plain = rgb(244, 98, 47);
const chosen = rgb(255, 255, 255);
/// The colours of the friendlies' marks (`0x000882D2`) and of the others' (`0x000882F6`).
const friendly_mark = rgb(36, 255, 0);
const hostile_mark = rgb(197, 20, 13);
const button_face = rgb(200, 38, 32);

/// The Dreamcast's screen.
const width = 640;
const height = 480;

/// Where the title stands (`0x000856BC`).
const title_at: [2]i32 = .{ 36, 152 };

/// The cross, 54 by 55 from (87, 192) (`0x000852EA`): its middle, how far its arms reach and how
/// wide they are, and the radius of the ring in it.
const cross_at: [2]i32 = .{ 114, 219 };
const cross_reach = 26;
const cross_half = 8;
const cross_ring = 7.0;

/// A row of the menu: its button and what that does. The rows stand `row_height` apart
/// (`0x000852EA`, `0x00085708`).
const Row = struct { command: pads.Command, words: []const u8 };
const face_at: [2]i32 = .{ 50, 277 };
const words_at: [2]i32 = .{ 71, 270 };
const row_height = 22;
const face_half = 10.0;

/// What a direction of the D-pad does, and where its words stand (`0x000857B2`).
const Direction = struct { command: pads.Command, words: []const []const u8, at: [2]i32, alignment: hud.Align };
const line_height = 14;

const Menu = struct { title: []const u8, directions: [4]Direction, rows: []const Row };

fn directions(up: [2]Said, across: [2]Said) [4]Direction {
    return .{
        .{ .command = up[0][0], .words = up[0][1], .at = .{ 118, 180 }, .alignment = .centre },
        .{ .command = up[1][0], .words = up[1][1], .at = .{ 118, 250 }, .alignment = .centre },
        .{ .command = across[0][0], .words = across[0][1], .at = .{ 83, 208 }, .alignment = .right },
        .{ .command = across[1][0], .words = across[1][1], .at = .{ 147, 208 }, .alignment = .left },
    };
}
const Said = struct { pads.Command, []const []const u8 };

const menu_word: []const []const u8 = &.{"<MENU>"};

/// The menu of X (`0x0010C9F8`).
const targeting: Menu = .{
    .title = "TARGETING",
    .directions = directions(
        .{ .{ .previous_name, menu_word }, .{ .next_name, menu_word } },
        .{ .{ .previous_page, menu_word }, .{ .next_page, menu_word } },
    ),
    .rows = &.{
        .{ .command = .{ .action = .target_nearest_friendly }, .words = "NEAREST FRIENDLY" },
        .{ .command = .{ .action = .target_nearest_enemy }, .words = "NEAREST ENEMY" },
        .{ .command = .{ .action = .target_torpedo }, .words = "TORPEDO BOMBER" },
    },
};

/// The menu of Y (`0x0010C9FC`).
const systems: Menu = .{
    .title = "SYSTEMS",
    .directions = directions(
        .{ .{ .{ .action = .attack_my_target }, &.{"ORDER ATTACK"} }, .{ .{ .action = .help_me }, &.{"ORDER HELP"} } },
        .{ .{ .previous_camera, &.{ "PREV", "CAM" } }, .{ .next_camera, &.{ "NEXT", "CAM" } } },
    ),
    .rows = &.{
        .{ .command = .strafe, .words = "STRAFE" },
        .{ .command = .roll, .words = "ROLL" },
        .{ .command = device_command, .words = "" },
        .{ .command = .{ .action = .gunnery_window }, .words = "NEXT GUN MODE" },
        .{ .command = .{ .action = .toggle_blindfire }, .words = "TOGGLE BLINDFIRE" },
    },
};

/// The button that works the ship's devices, whose row names the last one fitted (`0x000859A0`).
const device_command: pads.Command = .{ .action = .cloak_ship };

fn deviceWords(all: *const create.Objects) ?[]const u8 {
    const charges = &all.player_states[all.player].charges;
    if (charges.get(.cloak).setting != .absent) return "CLOAKING DEVICE";
    if (charges.get(.spectral_shields).setting != .absent) return "SPECTRAL SHIELDS";
    if (charges.get(.ecm).setting != .absent) return "ECM";
    return null;
}

/// The list's title (`0x0008562C`), its arrows (`0x00088458`), and its rows: the names
/// (`0x000885B8`) and the middles of their marks (`0x00088118`).
const list_at: [2]i32 = .{ 450, 150 };
const arrows_at = [2][2]i32{ .{ 440, 157 }, .{ 593, 157 } };
const names_at: [2]i32 = .{ 475, 170 };
const marks_at: [2]i32 = .{ 461, 176 };
const name_height = 31;
/// How many names show before the chosen one, and after it.
const names_around = 2;

/// The mark of a ship that attacks the player flashes, lit for half of each of these ticks
/// (`0x000883CC`).
const flash_ticks = 50;

pub const Page = enum(u2) {
    friendlies,
    enemies,
    subobjects,

    fn side(page: Page) ?gameobj.Side(i32) {
        return switch (page) {
            .friendlies => .friendly,
            .enemies => .hostile,
            .subobjects => null,
        };
    }

    fn title(page: Page) []const u8 {
        return switch (page) {
            .friendlies => "FRIENDLIES",
            .enemies => "ENEMIES",
            .subobjects => "SUBOBJECTS",
        };
    }

    fn stepped(page: Page, step: input.Step) ?Page {
        return switch (step) {
            .next => if (page == .subobjects) null else @fromBackingInt(@backingInt(page) + 1),
            .previous => if (page == .friendlies) null else @fromBackingInt(@backingInt(page) - 1),
        };
    }
};

/// What a page lists, one after another (`0x00084CE4`): the ships of its side that the player can aim
/// at within reach, or the components of the player's target, unless that is friendly.
const Listing = struct {
    all: *const create.Objects,
    page: Page,
    target: aigeneric.Target,
    at: usize = 0,

    fn of(all: *const create.Objects, page: Page) Listing {
        return .{ .all = all, .page = page, .target = all.slots[all.player].orders[0].target.resolve(all) };
    }

    fn next(listing: *Listing) ?aigeneric.Target {
        const all = listing.all;
        const side = listing.page.side() orelse {
            const index = listing.target.slotIn(all) orelse return null;
            const slot = &all.slots[index];
            if (!slot.object.flags.components or slot.object.side == .friendly) return null;
            const count = @min(@max(slot.object.component_count, 0), slot.components.len);
            while (listing.at < count) {
                defer listing.at += 1;
                const part = slot.components[listing.at] orelse continue;
                if (part.targetable and part.standing()) return .at(index, @intCast(listing.at));
            }
            return null;
        };
        const from = all.slots[all.player].drawn.position;
        while (listing.at < all.count) {
            defer listing.at += 1;
            const slot = &all.slots[listing.at];
            if (listing.at == all.player or slot.object.side != side) continue;
            const target: aigeneric.Target = .at(@intCast(listing.at), null);
            if (!ai.targetValid(all, target, .{})) continue;
            if (math.distance(from, slot.drawn.position) <= hud.pick_reach) return target;
        }
        return null;
    }

    fn holds(listing: Listing, target: aigeneric.Target) bool {
        return target.index == listing.target.index and
            (listing.page != .subobjects or target.component == listing.target.component);
    }

    const Places = struct { count: usize = 0, chosen: ?usize = null };

    fn places(listing: Listing) Places {
        var rest = listing;
        var found: Places = .{};
        while (rest.next()) |target| : (found.count += 1) {
            if (found.chosen == null and listing.holds(target)) found.chosen = found.count;
        }
        return found;
    }

    fn nth(listing: Listing, place: usize) ?aigeneric.Target {
        var rest = listing;
        for (0..place) |_| _ = rest.next() orelse return null;
        return rest.next();
    }
};

pub const Pages = struct {
    page: Page = .friendlies,
    /// Whether X was held last time.
    open: bool = false,

    /// What X's D-pad does, which runs with the targeting keys (`0x0003568C`): left and right turn the
    /// page, and up and down choose the names on it in turn. Turning to a page of the other side lets go
    /// of the target, and with no target the page's first name is chosen once the menu shows
    /// (`0x0008521E`). The menu opens on the friendlies if the target is one of them.
    pub fn run(pages: *Pages, state: *hud.State, keys: hud.Keys) void {
        const pad = &keys.devices.pad;
        const all = keys.all;
        const was_open = pages.open;
        pages.open = pad.layer == .targeting and keys.devices.scheme() != null;
        if (!pages.open) return;
        const current = (ai.playerControlEntry(all) orelse return).target.resolve(all);
        const side = if (current.slotIn(all)) |index| all.slots[index].object.side else null;
        if (!was_open and side == .friendly) pages.page = .friendlies;

        if (turned(pad, .next_page, .previous_page)) |step| {
            if (pages.page.stepped(step)) |page| {
                pages.page = page;
                hud.beep(keys.world, .done);
                switch (page) {
                    .friendlies, .enemies => {
                        const kept = side == page.side();
                        input.setPlayerTarget(state, all, if (kept) current.index else -1, aigeneric.Target.whole, keys.multiplayer);
                    },
                    .subobjects => all.player_states[all.player].controls.matching_speed = false,
                }
            } else hud.beep(keys.world, .refused);
        }
        const listing: Listing = .of(all, pages.page);
        const places = listing.places();
        if (places.count == 0) return;
        if (turned(pad, .next_name, .previous_name)) |step| {
            const last = places.count - 1;
            const place = if (places.chosen) |at| switch (step) {
                .next => if (at == last) 0 else at + 1,
                .previous => if (at == 0) last else at - 1,
            } else 0;
            choose(state, keys, listing.nth(place) orelse return);
            hud.beep(keys.world, .done);
        } else if (places.chosen == null and pad.menu() == .targeting) {
            const none = if (pages.page == .subobjects) listing.target.isWhole() else listing.target.index < 0;
            if (none) choose(state, keys, listing.nth(0) orelse return);
        }
    }

    fn choose(state: *hud.State, keys: hud.Keys, target: aigeneric.Target) void {
        input.setPlayerTarget(state, keys.all, target.index, target.component, keys.multiplayer);
    }

    fn turned(pad: *pads.State, comptime next: @EnumLiteral(), comptime previous: @EnumLiteral()) ?input.Step {
        if (pad.chose(next)) return .next;
        return if (pad.chose(previous)) .previous else null;
    }

    pub const Shown = struct { ticks: u32, multiplayer: bool };

    /// Draws the menu of the button held (`0x00084CE4`, `0x00085600`, `0x000858DC`), its words in `font`.
    pub fn draw(pages: Pages, pen: Pen, font: *hud.Opened, devices: *const input.Devices, all: *const create.Objects, shown: Shown) hud.Error!void {
        const scheme = devices.scheme() orelse return;
        const layer = devices.pad.menu() orelse return;
        const menu: *const Menu = if (layer == .targeting) &targeting else &systems;
        const left: Side = .{ .pen = pen, .font = font, .side = .left };
        const lit = layer == .systems;
        try left.write(title_at, menu.title, plain, .left);
        left.drawCross();
        for (menu.directions) |direction| {
            const colour = if (lit and devices.pad.held(scheme, layer, direction.command)) chosen else plain;
            for (direction.words, 0..) |words, line| {
                try left.write(.{ direction.at[0], direction.at[1] + @as(i32, @intCast(line)) * line_height }, words, colour, direction.alignment);
            }
        }
        var down: i32 = 0;
        for (menu.rows) |row| {
            const button = pads.buttonFor(scheme, layer, row.command) orelse continue;
            const words = if (std.meta.eql(row.command, device_command)) deviceWords(all) orelse continue else row.words;
            try left.drawButton(.{ face_at[0], face_at[1] + down }, button);
            try left.write(.{ words_at[0], words_at[1] + down }, words, if (lit and devices.pad.held(scheme, layer, row.command)) chosen else plain, .left);
            down += row_height;
        }
        if (layer == .targeting) try pages.drawList(.{ .pen = pen, .font = font, .side = .right }, all, shown);
    }

    fn drawList(pages: Pages, right: Side, all: *const create.Objects, shown: Shown) hud.Error!void {
        try right.write(list_at, pages.page.title(), plain, .left);
        if (pages.page.stepped(.previous) != null) right.drawArrow(arrows_at[0], .{ -3, 0 });
        if (pages.page.stepped(.next) != null) right.drawArrow(arrows_at[1], .{ 3, 0 });
        const listing: Listing = .of(all, pages.page);
        const places = listing.places();
        if (places.count == 0) return right.write(names_at, "<NONE>", plain, .left);
        const middle = places.chosen orelse 0;
        for (0..2 * names_around + 1) |line| {
            const place = std.math.sub(usize, middle + line, names_around) catch continue;
            const target = listing.nth(place) orelse break;
            const down: i32 = @intCast(line * name_height);
            try right.write(.{ names_at[0], names_at[1] + down }, nameOf(target, all, right.pen, shown.multiplayer), if (place == places.chosen) chosen else plain, .left);
            if (!attacksPlayer(all, target) or shown.ticks % flash_ticks < flash_ticks / 2) {
                right.drawMark(.{ marks_at[0], marks_at[1] + down }, pages.page);
            }
        }
    }
};

/// A ship's name, a pilot's in a multiplayer game, or that of a component's class.
fn nameOf(target: aigeneric.Target, all: *const create.Objects, pen: Pen, multiplayer: bool) []const u8 {
    const slot = &all.slots[target.slotIn(all) orelse return ""];
    if (target.part()) |component| {
        const part = slot.components[component] orelse return "";
        return pen.strings.string((target_display.named(part.class) orelse return "").name) orelse "";
    }
    if (multiplayer) if (all.boundParticipant(@intCast(target.index))) |pilot| return pilot.name.slice();
    const combat = slot.combat orelse return "";
    return pen.strings.string(combat.nameString() orelse return "") orelse "";
}

fn attacksPlayer(all: *const create.Objects, target: aigeneric.Target) bool {
    const slot = &all.slots[target.slotIn(all) orelse return false];
    const order = &slot.orders[0];
    return target.isWhole() and slot.object.side == .hostile and order.order == .fight and order.target.slotIn(all) == all.player;
}

/// One side of the screen, at whose edge a menu keeps its place on the Dreamcast's.
const Side = struct {
    pen: Pen,
    font: *hud.Opened,
    side: enum { left, right },

    fn placed(side: Side, at: [2]i32) [2]i32 {
        const down = at[1] - height / 2;
        return switch (side.side) {
            .left => side.pen.placed(.{ at[0], down }, 0, 0.5),
            .right => side.pen.placed(.{ at[0] - width, down }, 1, 0.5),
        };
    }

    fn write(side: Side, at: [2]i32, words: []const u8, colour: Colour, alignment: hud.Align) hud.Error!void {
        var pen = side.pen;
        pen.colour = colour;
        _ = try pen.textIn(side.font, side.placed(at), words, alignment);
    }

    /// The shape whose `corners` are so far from `at`, in the display's own pixels.
    fn fill(side: Side, comptime count: usize, at: [2]i32, corners: [count]hud.Point, colour: Colour) void {
        var moved: [count]hud.Point = undefined;
        for (&moved, corners) |*to, corner| to.* = side.point(at, corner);
        hud.fillConvex(count, side.pen.device, moved, colour);
    }

    fn point(side: Side, at: [2]i32, offset: hud.Point) hud.Point {
        const from = side.placed(at);
        return hud.Point{ @floatFromInt(from[0]), @floatFromInt(from[1]) } + offset * @as(hud.Point, @splat(side.pen.scale));
    }

    fn drawCross(side: Side) void {
        const near = cross_half;
        const far = cross_reach;
        const corners = [_]hud.Point{
            .{ -near, -far }, .{ near, -far }, .{ near, -near }, .{ far, -near }, .{ far, near },   .{ near, near },
            .{ near, far },   .{ -near, far }, .{ -near, near }, .{ -far, near }, .{ -far, -near }, .{ -near, -near },
        };
        for (corners, 0..) |corner, index| {
            side.pen.line(side.point(cross_at, corner), side.point(cross_at, corners[(index + 1) % corners.len]), plain);
        }
        const ring: hud.Point = @splat(cross_ring / face_half);
        for (disc, 0..) |corner, index| {
            side.pen.line(side.point(cross_at, corner * ring), side.point(cross_at, disc[(index + 1) % disc.len] * ring), plain);
        }
    }

    /// A round face for the buttons under the thumb and a square one for the rest, with the button's
    /// name on it.
    fn drawButton(side: Side, at: [2]i32, button: input.GamepadButton) hud.Error!void {
        switch (button) {
            .south, .east, .west, .north => side.fill(disc.len, at, disc, button_face),
            else => side.fill(4, at, .{ .{ -face_half, -face_half }, .{ face_half, -face_half }, .{ face_half, face_half }, .{ -face_half, face_half } }, button_face),
        }
        const letters = @divTrunc(@as(i32, @intCast(side.font.font.header.height)), 2);
        try side.write(.{ at[0], at[1] - letters }, pads.buttonName(button), chosen, .centre);
    }

    /// An arrow that points along `way`.
    fn drawArrow(side: Side, at: [2]i32, way: hud.Point) void {
        side.fill(3, at, .{ way, .{ -way[0], -6 }, .{ -way[0], 6 } }, plain);
    }

    fn drawMark(side: Side, at: [2]i32, page: Page) void {
        switch (page) {
            .friendlies => side.fill(3, at, .{ .{ 0, -5 }, .{ 5, 5 }, .{ -5, 5 } }, friendly_mark),
            .enemies => side.fill(3, at, .{ .{ 0, 5 }, .{ 5, -5 }, .{ -5, -5 } }, hostile_mark),
            .subobjects => side.fill(4, at, .{ .{ -4, -4 }, .{ 4, -4 }, .{ 4, 4 }, .{ -4, 4 } }, hostile_mark),
        }
    }
};

const disc = round: {
    var corners: [24]hud.Point = undefined;
    for (&corners, 0..) |*corner, index| {
        const angle = @as(f32, @floatFromInt(index)) * std.math.tau / corners.len;
        corner.* = .{ @cos(angle) * face_half, @sin(angle) * face_half };
    }
    break :round corners;
};

test Pages {
    var mission: gameobj.testing.Mission = undefined;
    try mission.init(std.testing.allocator);
    defer mission.deinit();
    const player = try mission.add(.of(.predator), @splat(0));
    try std.testing.expect(try aigeneric.push(mission.orders(), player, .player_control, .none));
    const all = mission.objects;
    var ships: [4]u16 = undefined;
    for (&ships, [_]gameobj.Type{ .of(.sabre), .of(.reliant), .of(.sabre), .of(.sabre) }, 1..) |*ship, kind, place| {
        ship.* = try mission.add(kind, .{ 0, 0, @floatFromInt(place * 5000) });
        mission.slot(ship.*).object.flags.targetable = true;
    }
    var devices: input.Devices = .{};
    devices.settings.gamepad_layout = .dreamcast;
    devices.joystick.kind = .gamepad;
    var stick = input.testing.stick();
    devices.joystick.device = stick.device();
    var state: hud.State = .{};
    const keys: hud.Keys = .{ .devices = &devices, .player = &mission.player, .all = all, .last_view = .cockpit, .multiplayer = false };
    const pages = &state.target_pages;
    const Tap = struct {
        devices: *input.Devices,
        state: *hud.State,
        keys: hud.Keys,

        fn press(tap: @This(), which: ?[]const u8) !?u16 {
            const pad = &tap.devices.pad;
            pad.layer = .targeting;
            pad.choices = .{};
            pad.latched = .{};
            inline for (@typeInfo(pads.Choices).@"struct".field_names) |name| {
                if (which) |asked| if (std.mem.eql(u8, asked, name)) {
                    @field(pad.choices, name) = true;
                };
            }
            tap.state.target_pages.run(tap.state, tap.keys);
            return tap.keys.all.slots[tap.keys.all.player].orders[0].target.slotIn(tap.keys.all);
        }
    };
    const tap: Tap = .{ .devices = &devices, .state = &state, .keys = keys };

    // Nothing is chosen before the menu shows, and then the first friend.
    try std.testing.expectEqual(null, try tap.press(null));
    devices.pad.now = 1000;
    try std.testing.expectEqual(ships[1], try tap.press(null));
    // The next page lets go of the friend, and chooses the first enemy.
    try std.testing.expectEqual(ships[0], try tap.press("next_page"));
    try std.testing.expectEqual(.enemies, pages.page);
    // Down goes through the enemies, and round.
    try std.testing.expectEqual(ships[2], try tap.press("next_name"));
    try std.testing.expectEqual(ships[3], try tap.press("next_name"));
    try std.testing.expectEqual(ships[0], try tap.press("next_name"));
    try std.testing.expectEqual(ships[3], try tap.press("previous_name"));
    // A Sabre lists no components.
    try std.testing.expectEqual(ships[3], try tap.press("next_page"));
    try std.testing.expectEqual(0, Listing.of(all, .subobjects).places().count);
    // Three components, the middle one not targetable: the first is chosen, then the last, and round.
    const slot = mission.slot(ships[3]);
    var parts: [3]objects.Model.Part = undefined;
    for (&parts, 0..) |*part, n| {
        part.* = .{ .hidden = false, .parent = null, .origin = @splat(0), .object = .{ .flags = .{}, .position = @splat(0), .radius = 0, .levels = &.{} } };
        part.targetable = n != 1;
        slot.components[n] = part;
    }
    slot.object.component_count = parts.len;
    slot.object.flags.components = true;
    const target = &all.slots[player].orders[0].target;
    for ([_]?[]const u8{ null, "next_name", "next_name", "previous_name" }, [_]i16{ 0, 2, 0, 2 }) |which, component| {
        _ = try tap.press(which);
        try std.testing.expectEqual(component, target.resolve(all).component);
    }
    // The page before keeps the enemy, as a whole.
    try std.testing.expectEqual(ships[3], try tap.press("previous_page"));
    try std.testing.expect(target.resolve(all).isWhole());
    // With a friend as its target, the menu opens on the friendlies.
    input.setPlayerTarget(&state, all, @intCast(ships[1]), -1, false);
    pages.open = false;
    _ = try tap.press(null);
    try std.testing.expectEqual(.friendlies, pages.page);
}
