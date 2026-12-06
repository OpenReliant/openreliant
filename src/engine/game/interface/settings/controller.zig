//! The settings screen's CONTROLLER tab (`Controller`), added by OpenReliant
//! ([#491](https://github.com/OpenReliant/openreliant/issues/491)). The original has no screen for
//! these settings.
//!
//! On the left, the controllers that the game reads: the stick and the others read with it. On the
//! right, the axes of the selected controller move live, as SDL reports them, with what the game
//! uses each one for, and the buttons held down. Below, the settings of `JoyConfig` in
//! `starlancer.ini`:
//!
//! - USE AS STICK makes the selected controller the stick (`Joystick`).
//! - X AXIS, Y AXIS, THROTTLE AXIS and TWIST AXIS choose the axis of each role (`XAxis`, `YAxis`,
//!   `ThrottleAxis`, `TwistAxis`). The arrows step through AUTOMATIC, NONE and every axis. A
//!   click on the value waits for an axis to move, on any controller, and takes it.
//! - INVERT beside each of them reverses that axis (`XInvert`, `YInvert`, `ThrottleInvert`,
//!   `TwistInvert`).
//! - The slider of each row, under DEAD ZONE, sets how far that axis moves from its center
//!   before the game uses it (`XDeadZone`, `YDeadZone`, `ThrottleDeadZone`, `TwistDeadZone`).
//!   Without them, the game's `DeadZone` applies to every axis. The bars show the dead zone of
//!   each axis that the game uses.
//!
//! The settings are written as the screen is left. The driver then opens the controllers again
//! with them (`settings.Own.reconnect`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const input = @import("../../../input.zig");
const profile = @import("../../../profile.zig");
const hud = @import("../../hud.zig");
const interface = @import("../../interface.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const Rect = canvas_module.Rect;
const settings = @import("../settings.zig");
const Context = settings.Context;
const widgets = @import("widgets.zig");
const Line = widgets.Line;
const Step = widgets.Step;
const Toggle = widgets.Toggle;

const blue = canvas_module.blue;
const gold = canvas_module.gold;
const white = canvas_module.white;

const joy_section = interface.joy_section;

/// The frames of the controllers' list and of the selected controller's axes.
const list_frame: widgets.Frame = .{ .at = .{ 45, 122 }, .extent = .{ 190, 176 } };
const axes_frame: widgets.Frame = .{ .at = .{ 250, 122 }, .extent = .{ 345, 176 } };

/// The controllers' rows: the most shown, where they stand, and where the pointer finds them.
const shown_rows = 10;
const row_x = 52;
const first_row_y = 128;
const row_height = 15;
const row_width = 176;
/// Where a row's STICK mark ends.
const stick_mark_x = 226;

const stick_box: Toggle = .{ .at = .{ 52, 279 }, .gap = Toggle.check_gap };

/// The selected controller's name, its axes' rows and its buttons down.
const heading_at: [2]i32 = .{ 258, 128 };
const heading_width = 330;
const first_axis_y = 147;
const axis_height = 15;
/// The most axes shown.
const shown_axes = 9;
const axis_label_x = 318;
const bar_x = 326;
const bar_width = 190;
const bar_height = 7;
const bar_drop = 3;
const role_x = 524;
const buttons_at: [2]i32 = .{ 258, 281 };

/// The axes' rows, one under the other, each with its INVERT box after its value.
const axis_edge = 150;
const first_line_y = 314;
const line_spacing = 26;
const invert_x = 362;
const invert_drop = 2;

/// Each row's dead zone slider, after its INVERT box, and DEAD ZONE over them.
const zone_x = 440;
const zone_travel = 80;
const dead_zone_label: [2]i32 = .{ zone_x, first_line_y - 14 };

/// The dead zone slider of `pick`'s row.
fn zoneSlider(pick: Pick) widgets.Slider {
    return .{ .from = .{ zone_x, lineOf(pick).y - 1 }, .end = zone_x + zone_travel + widgets.Slider.knob_size[0], .travel = zone_travel };
}

/// Where the pointer finds a pick's value, which a click waits for an axis to move on.
const pick_size: [2]i16 = .{ 130, 18 };
const pick_raise = 2;

/// How far an axis moves from where it was as the wait started before it is taken: a quarter of
/// its travel.
pub const pick_travel = 16384;

/// The largest dead zone the slider sets, in percent.
const most_dead_zone = 50;

/// The settings that take an axis: one for each role.
pub const Pick = input.AxisRole;

/// The row of `pick`, in the order of the roles.
fn lineOf(pick: Pick) Line {
    return .{ .y = first_line_y + @as(i32, @backingInt(pick)) * line_spacing, .edge = axis_edge };
}

/// The INVERT box of `pick`'s row.
fn invertBox(pick: Pick) Toggle {
    return .{ .at = .{ invert_x, lineOf(pick).y + invert_drop }, .gap = Toggle.check_gap };
}

/// The setting in `JoyConfig` that gives the dead zone of `pick`'s axis.
fn zoneKeyOf(pick: Pick) []const u8 {
    return switch (pick) {
        .x => "XDeadZone",
        .y => "YDeadZone",
        .throttle => "ThrottleDeadZone",
        .twist => "TwistDeadZone",
    };
}

/// The setting in `JoyConfig` that reverses the axis of `pick`.
fn invertKeyOf(pick: Pick) []const u8 {
    return switch (pick) {
        .x => "XInvert",
        .y => "YInvert",
        .throttle => "ThrottleInvert",
        .twist => "TwistInvert",
    };
}

/// The setting in `JoyConfig` that gives the axis of `pick`.
fn keyOf(pick: Pick) []const u8 {
    return switch (pick) {
        .x => "XAxis",
        .y => "YAxis",
        .throttle => "ThrottleAxis",
        .twist => "TwistAxis",
    };
}

fn wordsOf(pick: Pick) []const u8 {
    return switch (pick) {
        .x => "X AXIS",
        .y => "Y AXIS",
        .throttle => "THROTTLE AXIS",
        .twist => "TWIST AXIS",
    };
}

/// Where the pointer finds the value of `pick`.
fn valueRect(pick: Pick) Rect {
    const at = lineOf(pick).value(.{ .words = "" }).at;
    return .{ .x = @intCast(at[0]), .y = @intCast(at[1] - pick_raise), .width = pick_size[0], .height = pick_size[1] };
}

/// An axis setting: the automatic choice, none, an axis, or the value in `starlancer.ini` kept as
/// it is, for a controller that isn't attached.
pub const Choice = union(enum) {
    automatic,
    none,
    axis: input.AxisAt,
    kept,

    /// The choice that `value`, from `starlancer.ini`, gives, where the game now reads the role
    /// from `used`.
    fn of(value: ?[]const u8, used: ?input.AxisAt) Choice {
        const text = std.mem.trim(u8, value orelse return .automatic, " \t");
        if (text.len == 0) return .automatic;
        if (std.fmt.parseInt(i16, text, 10)) |number| {
            if (number < 0) return .none;
        } else |_| {}
        return if (used) |at| .{ .axis = at } else .kept;
    }
};

/// What the pointer finds on the tab.
pub const Item = union(enum) {
    /// A controller's row, by its place among those the joystick reads.
    controller: u8,
    stick,
    step: struct { pick: Pick, step: Step },
    pick: Pick,
    invert: Pick,
    dead_zone: Pick,
};

/// The tab's state.
pub const Controller = struct {
    /// The controller whose axes show.
    selected: u8 = 0,
    /// The controller to use as the stick, where it isn't the stick; null keeps the stick.
    stick: ?u8 = null,
    /// Whether RESET DEFAULTS let the game choose the stick again.
    forget_stick: bool = false,
    choices: std.EnumArray(Pick, Choice) = .initFill(.automatic),
    /// The roles whose axis is reversed.
    invert: std.EnumSet(Pick) = .empty,
    /// The dead zone, in percent.
    dead_zones: Zones = .initFill(default_dead_zone),
    /// The settings as the screen opened, which CANCEL CHANGES puts back.
    kept: Kept = .{},
    /// The pick waiting for an axis to move, and where every axis stood as the wait started.
    picking: ?Picking = null,
    /// Whether the pointer holds the dead zone's knob.
    holding: ?Pick = null,
    /// The item under the pointer, lit.
    lit: ?Item = null,

    const default_dead_zone = input.default_dead_zone / 100;

    const Kept = struct {
        choices: std.EnumArray(Pick, Choice) = .initFill(.automatic),
        invert: std.EnumSet(Pick) = .empty,
        dead_zones: Zones = .initFill(default_dead_zone),
    };

    /// Each role's dead zone, in percent.
    const Zones = std.EnumArray(Pick, u8);

    pub const Picking = struct { pick: Pick, from: input.RawAxes };

    /// Reads the settings from `starlancer.ini`, and the axes that the game uses now.
    pub fn enter(tab: *Controller, context: Context) void {
        const file = context.settings_file.profile;
        const joystick = &context.devices.joystick;
        var kept: Kept = .{ .dead_zones = .initFill(@intCast(interface.deadZone(file) / 100)) };
        for (std.enums.values(Pick)) |pick| {
            if (file.value(joy_section, zoneKeyOf(pick))) |text| {
                if (std.fmt.parseInt(u8, std.mem.trim(u8, text, " \t"), 10)) |percent| kept.dead_zones.set(pick, @min(percent, 100)) else |_| {}
            }
            kept.choices.set(pick, .of(file.value(joy_section, keyOf(pick)), joystick.roles.get(pick)));
            kept.invert.setPresent(pick, file.int(joy_section, invertKeyOf(pick), 0) != 0);
        }
        tab.* = .{ .choices = kept.choices, .invert = kept.invert, .dead_zones = kept.dead_zones, .kept = kept };
    }

    /// The item at `at`.
    pub fn itemAt(tab: Controller, devices: *const input.Devices, at: [2]i32) ?Item {
        const count = @min(devices.joystick.controllerCount(), shown_rows);
        if (devices.joystick.attached()) for (0..count) |row| {
            if (rowRect(row).holds(at)) return .{ .controller = @intCast(row) };
        };
        if (count > 1 and stick_box.rect().holds(at)) return .stick;
        for (std.enums.values(Pick)) |pick| {
            if (lineOf(pick).arrowAt(at)) |step| return .{ .step = .{ .pick = pick, .step = step } };
            if (valueRect(pick).holds(at)) return .{ .pick = pick };
            if (invertBox(pick).rect().holds(at)) return .{ .invert = pick };
            if (zoneSlider(pick).knob(tab.knobAlong(pick)).holds(at)) return .{ .dead_zone = pick };
        }
        return null;
    }

    pub fn hover(tab: *Controller, item: Item) void {
        tab.lit = item;
    }

    pub fn unlight(tab: *Controller) void {
        tab.lit = null;
    }

    /// A pass's dead zone knob, which follows the pointer while it holds it, and the wait for an
    /// axis to move.
    pub fn update(tab: *Controller, context: Context) void {
        const pointer = context.pointer;
        if (tab.holding) |pick| if (pointer.down) {
            const along = zoneSlider(pick).held(pointer.at[0]);
            tab.dead_zones.set(pick, @intCast(@divTrunc(along * most_dead_zone + zone_travel / 2, zone_travel)));
        } else {
            tab.holding = null;
        };
        const picking = tab.picking orelse return;
        if (moved(&context.devices.joystick, &picking.from)) |at| {
            tab.choices.set(picking.pick, .{ .axis = at });
            tab.picking = null;
        }
    }

    /// A click on `item`. Any click but one on a pick's value ends the wait for an axis.
    pub fn choose(tab: *Controller, item: Item, context: Context) void {
        const was = tab.picking;
        tab.picking = null;
        switch (item) {
            .controller => |row| tab.selected = row,
            .stick => tab.stick = if (tab.selected == 0) null else tab.selected,
            .step => |stepped| tab.choices.set(stepped.pick, stepChoice(&context.devices.joystick, tab.choices.get(stepped.pick), stepped.step)),
            .pick => |pick| if (was == null or was.?.pick != pick) {
                tab.picking = .{ .pick = pick, .from = context.devices.joystick.raw };
            },
            .invert => |pick| tab.invert.toggle(pick),
            .dead_zone => |pick| tab.holding = pick,
        }
    }

    /// Ends the wait for an axis; whether one was waited for.
    pub fn stopPicking(tab: *Controller) bool {
        defer tab.picking = null;
        return tab.picking != null;
    }

    /// RESET DEFAULTS: the automatic axes, the throttle not reversed, the default dead zone, and
    /// the game chooses the stick.
    pub fn reset(tab: *Controller) void {
        tab.choices = .initFill(.automatic);
        tab.invert = .empty;
        tab.dead_zones = .initFill(default_dead_zone);
        tab.stick = null;
        tab.forget_stick = true;
        tab.picking = null;
    }

    /// CANCEL CHANGES: the settings as the screen opened.
    pub fn cancel(tab: *Controller) void {
        tab.choices = tab.kept.choices;
        tab.invert = tab.kept.invert;
        tab.dead_zones = tab.kept.dead_zones;
        tab.stick = null;
        tab.forget_stick = false;
        tab.picking = null;
    }

    /// Whether a setting differs from `starlancer.ini`.
    pub fn changed(tab: Controller) bool {
        return tab.stick != null or tab.forget_stick or !tab.invert.eql(tab.kept.invert) or !std.meta.eql(tab.dead_zones, tab.kept.dead_zones) or
            !std.meta.eql(tab.choices, tab.kept.choices);
    }

    /// As the screen is left: writes the settings that changed to `starlancer.ini`, and has the
    /// driver open the controllers again with them. An axis of a controller that `Controllers`
    /// doesn't name yet also names it there, so that the game finds it again.
    pub fn save(tab: *Controller, context: Context) Allocator.Error!void {
        if (!tab.changed()) return;
        const file = context.settings_file;
        const devices = context.devices;
        const joystick = &devices.joystick;
        for (std.enums.values(Pick)) |pick| {
            const choice = tab.choices.get(pick);
            if (std.meta.eql(choice, tab.kept.choices.get(pick))) continue;
            switch (choice) {
                .automatic => try file.remove(joy_section, keyOf(pick)),
                .none => try file.write(joy_section, keyOf(pick), "-1"),
                .kept => {},
                .axis => |at| {
                    var buffer: [input.ControllerName.max_len + 8]u8 = undefined;
                    try file.write(joy_section, keyOf(pick), axisValue(&buffer, joystick, at));
                    if (at.controller > 0 and at.controller <= joystick.other_count) {
                        const other = &joystick.others[at.controller - 1];
                        if (other.spec.len > 0) try file.write(interface.controllers_section, other.name.slice(), other.spec.slice());
                    }
                },
            }
        }
        for (std.enums.values(Pick)) |pick| {
            const reversed = tab.invert.contains(pick);
            if (reversed != tab.kept.invert.contains(pick)) try file.writeInt(joy_section, invertKeyOf(pick), @intFromBool(reversed));
        }
        for (std.enums.values(Pick)) |pick| {
            const zone = tab.dead_zones.get(pick);
            if (zone != tab.kept.dead_zones.get(pick)) try file.writeInt(joy_section, zoneKeyOf(pick), zone);
        }
        if (tab.stick) |chosen| {
            if (chosen <= joystick.other_count) try file.write(joy_section, "Joystick", joystick.others[chosen - 1].device.slice());
        } else if (tab.forget_stick) try file.remove(joy_section, "Joystick");
        if (context.own) |own| own.reconnect();
        tab.kept = .{ .choices = tab.choices, .invert = tab.invert, .dead_zones = tab.dead_zones };
        tab.stick = null;
        tab.forget_stick = false;
    }

    /// How far along its travel the knob of `pick`'s dead zone stands.
    fn knobAlong(tab: Controller, pick: Pick) i32 {
        return @divTrunc(@as(i32, @min(tab.dead_zones.get(pick), most_dead_zone)) * zone_travel, most_dead_zone);
    }

    /// The axis that `pick` is read from as the tab shows it: the chosen axis, or the one the game
    /// uses now.
    fn shownAxis(tab: Controller, joystick: *const input.Joystick, pick: Pick) ?input.AxisAt {
        return switch (tab.choices.get(pick)) {
            .axis => |at| at,
            .none => null,
            .automatic, .kept => joystick.roles.get(pick),
        };
    }

    /// The tab: the controllers' list, the selected one's axes and buttons, and the settings.
    pub fn draw(tab: Controller, canvas: Canvas, art: *hud.Art, devices: *const input.Devices) canvas_module.Error!void {
        const small = canvas.fonts.small;
        const joystick = &devices.joystick;
        list_frame.draw(canvas);
        axes_frame.draw(canvas);
        if (!joystick.attached()) {
            try canvas.text(small, .{ row_x, first_row_y }, "NO CONTROLLER", blue, .left);
        } else {
            const count = @min(joystick.controllerCount(), shown_rows);
            for (0..count) |row| {
                const controller: u8 = @intCast(row);
                const colour = if (tab.selected == controller) white else if (tab.lit != null and std.meta.eql(tab.lit.?, Item{ .controller = controller })) gold else blue;
                const y = first_row_y + @as(i32, @intCast(row)) * row_height;
                try canvas.text(small, .{ row_x, y }, devices.shownName(controller) orelse stick_word, colour, .left);
                const is_stick = if (tab.stick) |chosen| chosen == controller else controller == 0;
                if (is_stick) try canvas.text(small, .{ stick_mark_x, y }, "STICK", gold, .right);
            }
            if (count > 1) {
                const ticked = if (tab.stick) |chosen| chosen == tab.selected else tab.selected == 0;
                try stick_box.draw(canvas, art, .{ .words = "USE AS STICK" }, ticked, true);
            }
            try tab.drawAxes(canvas, joystick);
        }
        for (std.enums.values(Pick)) |pick| {
            try tab.drawPick(canvas, art, devices, pick);
            try invertBox(pick).draw(canvas, art, .{ .words = "INVERT" }, tab.invert.contains(pick), true);
        }
        try canvas.text(small, dead_zone_label, "DEAD ZONE", blue, .left);
        for (std.enums.values(Pick)) |pick| {
            const slider = zoneSlider(pick);
            try slider.drawTrack(canvas, art);
            try slider.drawKnob(canvas, art, tab.knobAlong(pick));
            var percent_buffer: [8]u8 = undefined;
            const percent = std.fmt.bufPrint(&percent_buffer, "{d}%", .{tab.dead_zones.get(pick)}) catch unreachable;
            try slider.valueLabel(lineOf(pick).y, .{ .words = percent }).write(canvas, small, blue);
        }
    }

    /// The selected controller's name, its axes moving, each with what the game uses it for, and
    /// its buttons down.
    fn drawAxes(tab: Controller, canvas: Canvas, joystick: *const input.Joystick) canvas_module.Error!void {
        const small = canvas.fonts.small;
        const controller = @min(tab.selected, joystick.controllerCount() - 1);
        const name = if (controller == 0) joystick.name else joystick.others[controller - 1].device.slice();
        try canvas.text(small, heading_at, fitted(small, name, heading_width), white, .left);
        const axes = @min(joystick.axisCount(controller), shown_axes);
        for (0..axes) |axis| {
            const at: input.AxisAt = .{ .controller = controller, .axis = @intCast(axis) };
            const y = first_axis_y + @as(i32, @intCast(axis)) * axis_height;
            var label_buffer: [12]u8 = undefined;
            try canvas.text(small, .{ axis_label_x, y }, std.fmt.bufPrint(&label_buffer, "AXIS {d}", .{axis}) catch unreachable, blue, .right);
            const role = tab.roleOf(joystick, at);
            drawBar(canvas, y + bar_drop, joystick.raw[controller][axis], if (role != null) gold else blue, if (role) |used| tab.dead_zones.get(used) else null);
            if (role) |used| try canvas.text(small, .{ role_x, y }, roleWords(used), gold, .left);
        }
        var buttons_buffer: [160]u8 = undefined;
        try canvas.text(small, buttons_at, fitted(small, buttonsText(&buttons_buffer, joystick, controller), heading_width), blue, .left);
    }

    fn roleOf(tab: Controller, joystick: *const input.Joystick, at: input.AxisAt) ?input.AxisRole {
        for (std.enums.values(input.AxisRole)) |role| {
            if (tab.shownAxis(joystick, role)) |used| if (std.meta.eql(used, at)) return role;
        }
        return null;
    }

    /// A pick's row: its label, its arrows, the one under the pointer lit, and its value, or the
    /// wait for an axis in white.
    fn drawPick(tab: Controller, canvas: Canvas, art: *hud.Art, devices: *const input.Devices, pick: Pick) canvas_module.Error!void {
        const small = canvas.fonts.small;
        const line = lineOf(pick);
        try line.label(.{ .words = wordsOf(pick) }).write(canvas, small, blue);
        try line.drawArrows(canvas, art);
        if (tab.lit) |item| switch (item) {
            .step => |stepped| if (stepped.pick == pick) try line.drawLit(canvas, art, stepped.step),
            else => {},
        };
        const waiting = tab.picking != null and tab.picking.?.pick == pick;
        var buffer: [64]u8 = undefined;
        const words = if (waiting) "MOVE AN AXIS" else choiceText(&buffer, devices, tab.choices.get(pick), tab.shownAxis(&devices.joystick, pick));
        const lit = tab.lit != null and std.meta.eql(tab.lit.?, Item{ .pick = pick });
        try line.value(.{ .words = fitted(small, words, pick_size[0]) }).write(canvas, small, if (waiting) white else if (lit) gold else blue);
    }
};

/// What the tab calls the stick where `Controllers` gives it no name.
const stick_word = "JOY";

/// Where the pointer finds the controllers' row `row`.
fn rowRect(row: usize) Rect {
    return .{ .x = row_x - 3, .y = @intCast(first_row_y - 2 + @as(i32, @intCast(row)) * row_height), .width = row_width, .height = row_height };
}

/// The axis that moved most since `from`, past `pick_travel`, on any controller.
pub fn moved(joystick: *const input.Joystick, from: *const input.RawAxes) ?input.AxisAt {
    var best: ?input.AxisAt = null;
    var most: u32 = pick_travel;
    for (0..joystick.controllerCount()) |controller| {
        const index: u8 = @intCast(controller);
        for (0..joystick.axisCount(index)) |axis| {
            const travel = @abs(@as(i32, joystick.raw[controller][axis]) - from[controller][axis]);
            if (travel > most) {
                most = travel;
                best = .{ .controller = index, .axis = @intCast(axis) };
            }
        }
    }
    return best;
}

/// The choice a step from `current`: AUTOMATIC, NONE, then every axis of every controller, round
/// from the last to the first.
fn stepChoice(joystick: *const input.Joystick, current: Choice, step: Step) Choice {
    var count: usize = 2;
    var at: ?usize = switch (current) {
        .automatic => 0,
        .none => 1,
        .axis, .kept => null,
    };
    for (0..joystick.controllerCount()) |controller| {
        const index: u8 = @intCast(controller);
        for (0..joystick.axisCount(index)) |axis| {
            if (current == .axis and std.meta.eql(current.axis, input.AxisAt{ .controller = index, .axis = @intCast(axis) })) at = count;
            count += 1;
        }
    }
    var chosen = widgets.steppedIndex(at, count, step);
    if (chosen == 0) return .automatic;
    if (chosen == 1) return .none;
    chosen -= 2;
    for (0..joystick.controllerCount()) |controller| {
        const index: u8 = @intCast(controller);
        const axes = joystick.axisCount(index);
        if (chosen < axes) return .{ .axis = .{ .controller = index, .axis = @intCast(chosen) } };
        chosen -= axes;
    }
    return .automatic;
}

/// The value of `ThrottleAxis` or `TwistAxis` for `at`: its number alone on the stick, or the
/// controller's name and its number.
fn axisValue(buffer: []u8, joystick: *const input.Joystick, at: input.AxisAt) []const u8 {
    if (at.controller == 0) return std.fmt.bufPrint(buffer, "{d}", .{at.axis}) catch unreachable;
    const name = joystick.otherName(at.controller) orelse stick_word;
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ name, at.axis }) catch buffer[0..0];
}

/// The words for a choice: AUTOMATIC with the axis it gives, NONE, or the axis, such as
/// THROTTLE 2.
fn choiceText(buffer: []u8, devices: *const input.Devices, choice: Choice, used: ?input.AxisAt) []const u8 {
    return switch (choice) {
        .automatic => if (used) |at| std.fmt.bufPrint(buffer, "AUTO: {s} {d}", .{ devices.shownName(at.controller) orelse stick_word, at.axis }) catch "AUTO" else "AUTO: NONE",
        .none => "NONE",
        .axis => |at| std.fmt.bufPrint(buffer, "{s} {d}", .{ devices.shownName(at.controller) orelse stick_word, at.axis }) catch "",
        .kept => "AS IN THE FILE",
    };
}

fn roleWords(role: input.AxisRole) []const u8 {
    return switch (role) {
        .x => "X",
        .y => "Y",
        .throttle => "THROTTLE",
        .twist => "TWIST",
    };
}

/// The buttons of `controller` held down: BUTTONS 0, 11, or NO BUTTON DOWN.
fn buttonsText(buffer: []u8, joystick: *const input.Joystick, controller: u8) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    var any = false;
    for (0..joystick.buttonCount(controller)) |number| {
        if (!joystick.pressed[controller].isSet(number)) continue;
        writer.print("{s}{d}", .{ if (any) ", " else "BUTTONS DOWN: ", number }) catch break;
        any = true;
    }
    return if (any) writer.buffered() else "NO BUTTON DOWN";
}

/// A bar for an axis at `value`, from its middle to where it stands, in a frame, and the edges of
/// its dead zone of `zone` percent, where the game uses it.
fn drawBar(canvas: Canvas, top: i32, value: i16, colour: [3]f32, zone: ?u8) void {
    const left = bar_x;
    const right = bar_x + bar_width;
    const bottom = top + bar_height;
    canvas.line(.{ left, top }, .{ right, top }, blue);
    canvas.line(.{ left, bottom }, .{ right, bottom }, blue);
    canvas.line(.{ left, top }, .{ left, bottom }, blue);
    canvas.line(.{ right, top }, .{ right, bottom }, blue);
    const middle = bar_x + bar_width / 2;
    const at = barPosition(value);
    canvas.wipe(.{ @min(middle, at), top + 2 }, .{ @max(middle, at), bottom - 2 }, colour);
    if (zone) |percent| {
        const reach = zoneReach(percent);
        for ([_]i32{ middle - reach, middle + reach }) |x| canvas.line(.{ x, top - 1 }, .{ x, bottom + 1 }, white);
    }
}

/// How far from a bar's middle a dead zone of `percent` reaches.
fn zoneReach(percent: u8) i32 {
    return @divTrunc(@as(i32, @min(percent, 100)) * (bar_width / 2 - 1), 100);
}

/// Where a bar shows an axis at `value`, across.
fn barPosition(value: i16) i32 {
    return bar_x + 1 + @divTrunc((@as(i32, value) + 32768) * (bar_width - 2), 65535);
}

/// The start of `words` that fits in `width` in `font`.
fn fitted(font: *hud.Opened, words: []const u8, width: u32) []const u8 {
    var end = words.len;
    while (end > 0 and font.textWidth(words[0..end]) > width) end -= 1;
    return words[0..end];
}

const Recorder = settings.testing.Recorder;

fn testContext(devices: *input.Devices, file: *profile.File, recorder: *Recorder) Context {
    return .{ .pointer = .{}, .devices = devices, .settings_file = file, .ticks = 0, .own = recorder.own() };
}

fn testDevices() input.Devices {
    var devices: input.Devices = .{};
    devices.joystick.handed = .{ .state = std.mem.zeroes(input.JoystickState), .pressed = input.no_presses };
    devices.joystick.name = "VKB-Sim Gladiator NXT R";
    devices.joystick.axis_count = 8;
    devices.joystick.others[0] = .{ .name = .of("THROTTLE"), .device = .of("Thrustmaster TWCS Throttle"), .spec = .of("Thrustmaster TWCS Throttle"), .buttons = 14, .axes = 8 };
    devices.joystick.other_count = 1;
    devices.joystick.roles = .init(.{ .x = .{ .axis = 0 }, .y = .{ .axis = 1 }, .throttle = .{ .controller = 1, .axis = 0 }, .twist = .{ .axis = 5 } });
    return devices;
}

test "an axis that moves is taken, on any controller" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices = testDevices();
    var recorder: Recorder = .{};
    var context = testContext(&devices, &file, &recorder);
    var tab: Controller = .{};
    tab.enter(context);
    try std.testing.expectEqual(Choice.automatic, tab.choices.get(.throttle));
    // A click on the throttle's value waits; a small move takes nothing, the lever pushed takes
    // the throttle's axis 2.
    const value = valueRect(.throttle);
    try std.testing.expectEqual(Item{ .pick = .throttle }, tab.itemAt(&devices, .{ value.x + 5, value.y + 5 }).?);
    tab.choose(.{ .pick = .throttle }, context);
    devices.joystick.raw[0][0] = 9000;
    tab.update(context);
    try std.testing.expect(tab.picking != null);
    devices.joystick.raw[1][2] = -32768;
    tab.update(context);
    try std.testing.expectEqual(null, tab.picking);
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 2 } }, tab.choices.get(.throttle));
    // Leaving writes it with the controller's name, names the controller, and opens the
    // controllers again.
    context.pointer = .{};
    try tab.save(context);
    try std.testing.expectEqualStrings("THROTTLE 2", file.profile.value(joy_section, "ThrottleAxis").?);
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", file.profile.value(interface.controllers_section, "THROTTLE").?);
    try std.testing.expectEqual(1, recorder.reconnected);
    // Nothing changed, nothing is written, and the controllers stay as they are.
    try tab.save(context);
    try std.testing.expectEqual(1, recorder.reconnected);
}

test "the arrows step through AUTOMATIC, NONE and every axis" {
    var devices = testDevices();
    const joystick = &devices.joystick;
    try std.testing.expectEqual(Choice.none, stepChoice(joystick, .automatic, .on));
    try std.testing.expectEqual(Choice{ .axis = .{ .axis = 0 } }, stepChoice(joystick, .none, .on));
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 0 } }, stepChoice(joystick, .{ .axis = .{ .axis = 7 } }, .on));
    try std.testing.expectEqual(Choice.automatic, stepChoice(joystick, .{ .axis = .{ .controller = 1, .axis = 7 } }, .on));
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 7 } }, stepChoice(joystick, .automatic, .back));
    // A value kept from the file steps on to AUTOMATIC.
    try std.testing.expectEqual(Choice.automatic, stepChoice(joystick, .kept, .on));
}

test "the settings read from starlancer.ini, and written back" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .{ .text = "[JoyConfig]\nThrottleAxis=THROTTLE 0\nTwistAxis=-1\nDeadZone=5\nThrottleDeadZone=0\nThrottleInvert=1\n" } };
    var devices = testDevices();
    var recorder: Recorder = .{};
    const context = testContext(&devices, &file, &recorder);
    var tab: Controller = .{};
    tab.enter(context);
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 0 } }, tab.choices.get(.throttle));
    try std.testing.expectEqual(Choice.none, tab.choices.get(.twist));
    // DeadZone for every axis but the throttle, which has its own.
    try std.testing.expectEqual(5, tab.dead_zones.get(.x));
    try std.testing.expectEqual(0, tab.dead_zones.get(.throttle));
    try std.testing.expect(tab.invert.eql(.initOne(.throttle)));
    // The throttle's controller made the stick, the twist automatic, the throttle not reversed and
    // the dead zone moved: each is written.
    tab.choose(.{ .controller = 1 }, context);
    tab.choose(.stick, context);
    tab.choose(.{ .step = .{ .pick = .twist, .step = .back } }, context);
    tab.choose(.{ .invert = .throttle }, context);
    tab.choose(.{ .invert = .x }, context);
    const knob = zoneSlider(.twist).knob(tab.knobAlong(.twist));
    try std.testing.expectEqual(Item{ .dead_zone = .twist }, tab.itemAt(&devices, .{ knob.x + 2, knob.y + 5 }).?);
    tab.choose(.{ .dead_zone = .twist }, context);
    var held = context;
    held.pointer = .{ .at = .{ zone_x + 4 + zone_travel, knob.y + 5 }, .down = true };
    tab.update(held);
    try std.testing.expectEqual(most_dead_zone, tab.dead_zones.get(.twist));
    held.pointer.down = false;
    tab.update(held);
    try std.testing.expectEqual(null, tab.holding);
    try std.testing.expect(tab.changed());
    try tab.save(context);
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", file.profile.value(joy_section, "Joystick").?);
    try std.testing.expectEqual(null, file.profile.value(joy_section, "TwistAxis"));
    try std.testing.expectEqualStrings("0", file.profile.value(joy_section, "ThrottleInvert").?);
    try std.testing.expectEqualStrings("1", file.profile.value(joy_section, "XInvert").?);
    try std.testing.expectEqual(null, file.profile.value(joy_section, "YInvert"));
    try std.testing.expectEqualStrings("50", file.profile.value(joy_section, "TwistDeadZone").?);
    try std.testing.expectEqual(null, file.profile.value(joy_section, "XDeadZone"));
    try std.testing.expectEqualStrings("5", file.profile.value(joy_section, "DeadZone").?);
    try std.testing.expectEqualStrings("THROTTLE 0", file.profile.value(joy_section, "ThrottleAxis").?);
    // CANCEL CHANGES puts back what the screen opened with; RESET DEFAULTS lets the game choose
    // the stick again.
    tab.choose(.{ .invert = .twist }, context);
    tab.cancel();
    try std.testing.expect(!tab.changed());
    tab.reset();
    try tab.save(context);
    try std.testing.expectEqual(null, file.profile.value(joy_section, "Joystick"));
    try std.testing.expectEqual(null, file.profile.value(joy_section, "ThrottleAxis"));
}

test "X and Y are chosen like the throttle" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var file: profile.File = .{ .arena = arena.allocator(), .profile = .empty };
    var devices = testDevices();
    var recorder: Recorder = .{};
    const context = testContext(&devices, &file, &recorder);
    var tab: Controller = .{};
    tab.enter(context);
    const value = valueRect(.y);
    try std.testing.expectEqual(Item{ .pick = .y }, tab.itemAt(&devices, .{ value.x + 5, value.y + 5 }).?);
    tab.choose(.{ .pick = .y }, context);
    devices.joystick.raw[0][3] = 30000;
    tab.update(context);
    tab.choose(.{ .step = .{ .pick = .x, .step = .back } }, context);
    try tab.save(context);
    try std.testing.expectEqualStrings("3", file.profile.value(joy_section, "YAxis").?);
    try std.testing.expectEqualStrings("THROTTLE 7", file.profile.value(joy_section, "XAxis").?);
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 7 } }, tab.choices.get(.x));
    try std.testing.expectEqual(1, recorder.reconnected);
}

test "the rows don't overlap" {
    // Each INVERT box stands right of the longest value, and DEAD ZONE right of the boxes'
    // labels.
    try std.testing.expect(valueRect(.throttle).x + pick_size[0] <= invert_x);
    try std.testing.expect(invert_x + 70 <= zone_x);
    try std.testing.expect(zoneSlider(.x).end + 40 <= 640);
    try std.testing.expect(dead_zone_label[1] > list_frame.at[1] + list_frame.extent[1]);
    try std.testing.expect(stick_box.at[1] > first_row_y + (shown_rows - 1) * row_height + 10);
    try std.testing.expect(lineOf(.twist).y + Line.arrows_height < settings.Button.ok.rect().y);
}

test zoneReach {
    try std.testing.expectEqual(0, zoneReach(0));
    try std.testing.expectEqual(bar_width / 2 - 1, zoneReach(100));
}

test barPosition {
    try std.testing.expectEqual(bar_x + 1, barPosition(-32768));
    try std.testing.expectEqual(bar_x + bar_width - 1, barPosition(32767));
}
