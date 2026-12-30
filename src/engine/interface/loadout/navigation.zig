//! The hologram's controller focus. The buttons form a vertical strip above
//! two horizontal rows: fitted missiles and the models round the disc.
//! Keep the slot number when an unrelated missile becomes unavailable.
const std = @import("std");
const input = @import("../../input.zig");
const i3d = @import("../../genilib/interf/i3d.zig");
const canvas = @import("../../game/interface/canvas.zig");
const Loadout = @import("loadout.zig").Loadout;
const Button = @import("hologram.zig").Button;
const tables = @import("tables.zig");
const racks = @import("racks.zig");
const Focus = input.navigation.Focus;

const Line = struct {
    objects: [@max(tables.arc_slot_count, racks.max_hardpoints)]?*i3d.Object = @splat(null),

    fn move(line: *const Line, index: *usize, focus: Focus) ?*i3d.Object {
        const step: Focus = if (focus.action == .left) focus else .{ .action = .right };
        if (focus.action == .left or focus.action == .right) index.* = step.index(index.*, line.objects.len);
        for (0..line.objects.len) |_| {
            if (line.objects[index.*]) |object| return object;
            index.* = step.index(index.*, line.objects.len);
        }
        return null;
    }
};

const Row = union(enum) {
    button: Button,
    fitted,
    arc,
};

/// Each available command has its own stop in the vertical order.
const Layout = struct {
    missiles: bool,
    guns_open: bool,
    has_arc: bool,
    has_racks: bool,

    fn step(layout: Layout, current: Row, focus: Focus) Row {
        var rows: [std.enums.values(Button).len + 2]Row = undefined;
        var count: usize = 0;
        for ([_]Button{ .exit, .ships, .missiles, .guns, .default, .remove_all }) |button| {
            switch (button) {
                .ships => if (!layout.missiles and !layout.guns_open) continue,
                .missiles => if (layout.missiles) continue,
                .default, .remove_all => if (!layout.missiles) continue,
                else => {},
            }
            rows[count] = .{ .button = button };
            count += 1;
        }
        if (layout.has_racks) {
            rows[count] = .fitted;
            count += 1;
        }
        if (layout.has_arc) {
            rows[count] = .arc;
            count += 1;
        }
        const at = for (rows[0..count], 0..) |row, i| {
            if (std.meta.eql(row, current)) break i;
        } else count - 1;
        const vertical = focus.action == .up or focus.action == .down;
        return rows[if (vertical) focus.index(at, count) else at];
    }
};

pub const Selection = struct {
    row: Row = .arc,
    arc: usize = 0,
    fitted: usize = 0,
    full: bool = false,

    pub fn initial(loadout: *const Loadout) Selection {
        return .{ .arc = if (loadout.page == .ships) loadout.chosen else 0 };
    }

    pub fn update(selection: *Selection, loadout: *Loadout, focus: Focus) void {
        const interface = &loadout.interface;
        const missiles = loadout.page == .missiles;
        const action = focus.action;
        if (action == null and interface.hovered != null) return;
        const shortcut: ?Button = if (action) |key| switch (key) {
            .previous_page, .back => if (missiles or loadout.guns_open) .ships else null,
            .next_page => if (!missiles) .missiles else null,
            else => null,
        } else null;
        if (action == .back or action == .previous_page) selection.* = .initial(loadout);
        const object = if (shortcut) |button| &loadout.buttons.getPtr(button).object else selection.move(loadout, focus);
        interface.focusOn(object);
        if (action == .accept or shortcut != null) {
            const previous = loadout.page;
            interface.activate(object);
            if (previous != loadout.page or shortcut != null) selection.* = .initial(loadout);
            if (interface.busy or loadout.attaching != 0 or !object.clickable or previous != loadout.page) interface.focusOn(null);
        }
        selection.full = loadout.page == .missiles and selection.row == .arc and !interface.busy and !loadout.rackFree();
    }

    fn move(selection: *Selection, loadout: *Loadout, focus: Focus) *i3d.Object {
        const missiles = loadout.page == .missiles;
        const action = focus.action;
        var arc: Line = .{};
        var fitted: Line = .{};
        if (missiles) {
            for (loadout.icons, loadout.missile_slots) |*icon, slot| {
                if (slot != null and icon.object.clickable) arc.objects[slot.?] = &icon.object;
            }
            for (&loadout.ship_missiles, 0..) |*object, i| {
                if (object.clickable) fitted.objects[i] = object;
            }
        } else {
            for (loadout.ships, 0..) |*ship, i| arc.objects[i] = &ship.object;
        }

        // Leave out page buttons which would do nothing, and empty rows.
        const horizontal = action == .left or action == .right;
        if (horizontal and selection.row == .button) selection.row = .arc;
        const on_arc = arc.move(&selection.arc, if (selection.row == .arc) focus else .{});
        const on_rack = fitted.move(&selection.fitted, if (selection.row == .fitted) focus else .{});
        const layout: Layout = .{ .missiles = missiles, .guns_open = loadout.guns_open, .has_arc = on_arc != null, .has_racks = on_rack != null };
        selection.row = layout.step(selection.row, focus);
        return switch (selection.row) {
            .arc => on_arc.?,
            .fitted => on_rack.?,
            .button => |button| &loadout.buttons.getPtr(button).object,
        };
    }

    /// Mark the model itself, including a fitted weapon on its hardpoint.
    pub fn draw(selection: Selection, loadout: *const Loadout, target: canvas.Canvas, object: *const i3d.Object) !void {
        const point = loadout.view.view(object.position());
        if (point[2] <= loadout.view.projection.near) return;
        const screen = loadout.view.projection.project(point);
        const x: i32 = @intFromFloat(@round(screen[0]));
        const y: i32 = @intFromFloat(@round(screen[1]));
        const chosen = object == &loadout.ships[loadout.chosen].object;
        const extent: [2]i32 = switch (selection.row) {
            .button => .{ 29, 19 },
            .fitted => .{ 11, 11 },
            .arc => if (chosen) .{ 63, 64 } else .{ 23, 20 },
        };
        const colour = [3]f32{ 1, 0.85, 0.35 };
        for ([_]i32{ -1, 1 }) |dx| {
            for ([_]i32{ -1, 1 }) |dy| {
                const corner = [2]i32{ x + dx * extent[0], y + dy * extent[1] };
                target.line(corner, .{ corner[0] - dx * 7, corner[1] }, colour);
                target.line(corner, .{ corner[0], corner[1] - dy * 7 }, colour);
            }
        }
        const hint = switch (selection.row) {
            .button => "Up / Down   Commands",
            .fitted => "Remove missile",
            .arc => if (selection.full) "Racks full" else if (loadout.page == .missiles) "Fit missile" else if (chosen) "Current ship" else "Select ship",
        };
        try target.text(target.fonts.small, .{ 12, 460 }, hint, colour, .left);
        const other = switch (selection.row) {
            .arc => if (selection.full) "Up   Fitted missiles" else if (loadout.page == .ships) "Down   Exit" else "Back   Ships",
            .fitted => "Down   Missiles",
            .button => if (loadout.page == .ships) "Back   Ships" else "Back   Ship selection",
        };
        try target.text(target.fonts.small, .{ 628, 460 }, other, colour, .right);
    }
};

test "a row wraps over unavailable models and survives removal of the last one" {
    var a = i3d.Object.create(0, "A", true);
    var b = i3d.Object.create(0, "B", true);
    var line: Line = .{};
    var slot: usize = 0;
    try std.testing.expectEqual(null, line.move(&slot, .{}));
    line.objects[2] = &a;
    line.objects[9] = &b;
    try std.testing.expectEqual(&a, line.move(&slot, .{}).?);
    try std.testing.expectEqual(&b, line.move(&slot, .{ .action = .left }).?);
    try std.testing.expectEqual(&a, line.move(&slot, .{ .action = .right }).?);
    line.objects[2] = null;
    try std.testing.expectEqual(&b, line.move(&slot, .{}).?);
}

test "loadout buttons follow the page, omit empty racks and leave exit reachable" {
    const up: Focus = .{ .action = .up };
    const down: Focus = .{ .action = .down };
    var layout: Layout = .{ .missiles = false, .guns_open = false, .has_arc = true, .has_racks = false };
    try std.testing.expectEqual(Button.exit, layout.step(.arc, down).button);
    const guns = layout.step(.arc, up);
    try std.testing.expectEqual(Button.guns, guns.button);
    try std.testing.expectEqual(Button.missiles, layout.step(guns, up).button);
    layout.missiles = true;
    layout.has_racks = true;
    try std.testing.expectEqual(Row.fitted, layout.step(.arc, up));
    try std.testing.expectEqual(Button.remove_all, layout.step(.fitted, up).button);
    layout.has_racks = false;
    try std.testing.expectEqual(Row.arc, layout.step(.fitted, .{}));
    const clear = layout.step(.arc, up);
    try std.testing.expectEqual(Button.remove_all, clear.button);
    try std.testing.expectEqual(Button.default, layout.step(clear, up).button);
    layout.has_arc = false;
    try std.testing.expectEqual(Button.exit, layout.step(clear, down).button);
    try std.testing.expectEqual(Button.ships, layout.step(.{ .button = .exit }, down).button);
}
