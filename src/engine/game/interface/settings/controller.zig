//! The settings screen's CONTROLLER tab (`Controller`), added by OpenReliant
//! ([#491](https://github.com/OpenReliant/openreliant/issues/491)). The original has no screen for
//! these settings.
//!
//! It is a page of the menus' toolkit (`page`) whose parent is the settings screen, so the strip
//! of tabs places it as it places a mod's page. At the top, a panel the tab draws itself
//! (`panel_name`), which takes the room the rows leave: on the left the controllers the game reads,
//! the stick and the others read with it; on the right the axes of the selected one, moving live
//! as SDL reports them, with what the game uses each one for and the buttons held down. Under its
//! axes, SET BY MOVING waits for an axis to move, on any controller, and gives it to the role
//! clicked.
//!
//! Under the panel, the rows set `JoyConfig` in `starlancer.ini`. STICK stands alone, and each
//! axis has one line of a grid: its choice, INVERT and DEAD ZONE.
//!
//! - STICK chooses the controller used as the stick (`Joystick`). It shows only with two
//!   controllers or more.
//! - X AXIS, Y AXIS, THROTTLE AXIS and TWIST AXIS choose the axis of each role (`XAxis`, `YAxis`,
//!   `ThrottleAxis`, `TwistAxis`). The arrows step through AUTOMATIC, NONE and every axis.
//! - INVERT reverses an axis (`XInvert`, `YInvert`, `ThrottleInvert`, `TwistInvert`).
//! - DEAD ZONE sets how far an axis moves from its center before the game uses it (`XDeadZone`,
//!   `YDeadZone`, `ThrottleDeadZone`, `TwistDeadZone`). Without them, the game's `DeadZone`
//!   applies to every axis. The bars show the dead zone of each axis the game uses.
//!
//! On a gamepad the axes are fixed: their rows are dimmed and show the gamepad's axes, and only
//! INVERT and DEAD ZONE apply, to the left stick and the right stick's horizontal axis. The
//! throttle's rows are dimmed too.
//!
//! The settings are written as the screen is left. The driver then opens the controllers again
//! with them (`settings.Own.reconnect`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const Ref = ui.text.Ref;
const Row = ui.page.Row;
const Step = ui.page.Step;
const Value = ui.page.Value;
const Arrow = ui.list.Arrow;
const input = @import("../../../input.zig");
const profile = @import("../../../profile.zig");
const hud = @import("../../hud.zig");
const interface = @import("../../interface.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const menus = @import("../menus.zig");
const mod_options = @import("../mod_options.zig");
const skin = @import("../skin.zig");
const settings = @import("../settings.zig");
const Context = settings.Context;
const video = @import("video.zig");

const joy_section = interface.joy_section;

/// The settings that take an axis: one for each role.
pub const Pick = input.AxisRole;

/// OpenReliant's words on the tab.
pub const named = struct {
    pub const title: Ref = .of("settings.controller.title", "CONTROLLER");
    pub const stick: Ref = .of("settings.controller.stick", "STICK");
    pub const automatic: Ref = .of("settings.controller.automatic", "AUTOMATIC");
    pub const automatic_of: Ref = .of("settings.controller.automatic_of", "AUTO: {1}");
    pub const none: Ref = .of("settings.value.none", "NONE");
    pub const kept: Ref = .of("settings.controller.kept", "AS IN THE FILE");
    pub const no_controller: Ref = .of("settings.controller.no_controller", "NO CONTROLLER");
    pub const axis: Ref = .of("settings.controller.axis", "AXIS {1}");
    pub const buttons_down: Ref = .of("settings.controller.buttons_down", "BUTTONS DOWN: {1}");
    pub const no_button_down: Ref = .of("settings.controller.no_button_down", "NO BUTTON DOWN");
    pub const set_by_moving: Ref = .of("settings.controller.set_by_moving", "SET BY MOVING:");
    pub const move_an_axis: Ref = .of("settings.controller.move_an_axis", "MOVE AN AXIS FOR {1}");
    pub const x: Ref = .of("settings.controller.role.x", "X");
    pub const y: Ref = .of("settings.controller.role.y", "Y");
    pub const throttle: Ref = .of("settings.controller.role.throttle", "THROTTLE");
    pub const twist: Ref = .of("settings.controller.role.twist", "TWIST");
    pub const left_stick_x: Ref = .of("settings.controller.left_stick_x", "LEFT STICK X");
    pub const left_stick_y: Ref = .of("settings.controller.left_stick_y", "LEFT STICK Y");
    pub const right_stick_x: Ref = .of("settings.controller.right_stick_x", "RIGHT STICK X");
    pub const invert: Ref = .of("settings.controller.invert", "INVERT");
    pub const dead_zone: Ref = .of("settings.controller.dead_zone", "DEAD ZONE");
};

/// The name of a role, as the panel and the rows show it.
fn roleRef(pick: Pick) Ref {
    return switch (pick) {
        .x => named.x,
        .y => named.y,
        .throttle => named.throttle,
        .twist => named.twist,
    };
}

/// The keys of a role's rows.
fn axisKey(comptime pick: Pick) []const u8 {
    return @tagName(pick) ++ "_axis";
}
fn invertKey(comptime pick: Pick) []const u8 {
    return @tagName(pick) ++ "_invert";
}
fn zoneKey(comptime pick: Pick) []const u8 {
    return @tagName(pick) ++ "_dead_zone";
}
const stick_key = "stick";

/// The name of the panel the tab draws, at the top of the page.
pub const panel_name = "controllers";

/// How tall the panel is at least, in the page's units: room for four controllers and four axes
/// at a time. It takes the room the rows leave.
const panel_height = 100;

/// The largest dead zone the sliders set, in percent.
const most_dead_zone = 50;
const default_dead_zone: u8 = @intCast(input.default_dead_zone / 100);

/// The value of an axis row: AUTOMATIC, NONE, the value in the file kept as it is, or an axis, as
/// its controller times 256 plus its number.
const automatic_value = -1;
const none_value = -2;
const kept_value = -3;

const rows = rows: {
    var made: []const Row = &[_]Row{.{ .key = stick_key, .label = named.stick, .default = .{ .number = automatic_value }, .control = .stepped, .section = stick_section }};
    for (std.enums.values(Pick)) |pick| {
        const name = @tagName(pick);
        const words = switch (pick) {
            .x => "X AXIS",
            .y => "Y AXIS",
            .throttle => "THROTTLE AXIS",
            .twist => "TWIST AXIS",
        };
        const short = switch (pick) {
            .x => "X AXIS",
            .y => "Y AXIS",
            .throttle => "THROTTLE",
            .twist => "TWIST",
        };
        made = made ++ [_]Row{
            .{ .key = axisKey(pick), .label = .of("settings.controller." ++ name ++ "_axis", words), .default = .{ .number = automatic_value }, .control = .stepped, .section = axes_section },
            .{ .key = invertKey(pick), .label = .of("settings.controller." ++ name ++ "_invert", "INVERT " ++ short), .default = .{ .boolean = false }, .control = .toggle, .section = axes_section, .column = 1 },
            .{
                .key = zoneKey(pick),
                .label = .of("settings.controller." ++ name ++ "_dead_zone", short ++ " DEAD ZONE"),
                .default = .{ .number = default_dead_zone },
                .control = .{ .slider = .{ .min = 0, .max = most_dead_zone, .step = 1 } },
                .section = axes_section,
                .column = 2,
            },
        };
    }
    const final = made;
    break :rows final;
};

/// The page's sections: the panel, STICK, and the axes' grid. In the grid, each axis's choice
/// ends its label at the first column's edge, and its INVERT box and its DEAD ZONE slider stand
/// under their headings, past the longest choice.
const stick_section = 1;
const axes_section = 2;
const sections = [_]ui.page.Section{
    .{ .scrolls = false, .panel = .{ .name = panel_name, .height = panel_height, .fills = true } },
    .{ .scrolls = false },
    .{ .scrolls = false, .grid = .{ .columns = &.{ .{ .edge = 100 }, .{ .edge = 268, .heading = named.invert }, .{ .edge = 316, .heading = named.dead_zone } } } },
};

/// The CONTROLLER tab's page, a tab of the settings screen.
pub const page: ui.page.Page = .{ .title = named.title, .rows = rows, .sections = &sections, .parent = mod_options.settings_parent };

comptime {
    if (page.problem()) |problem| @compileError(problem);
    for (rows) |row| if (row.problem()) |problem| @compileError(row.key ++ ": " ++ problem);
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

    /// Its value on its row.
    fn valueOf(choice: Choice) Value {
        return .{ .number = switch (choice) {
            .automatic => automatic_value,
            .none => none_value,
            .kept => kept_value,
            .axis => |at| @as(f64, @floatFromInt(@as(u32, at.controller) * 256 + at.axis)),
        } };
    }

    /// The choice a row's value stands for.
    fn ofValue(given: Value) Choice {
        const number = ui.fields.into(i32, given) orelse return .automatic;
        return switch (number) {
            automatic_value => .automatic,
            none_value => .none,
            kept_value => .kept,
            else => if (number < 0) .automatic else .{ .axis = .{ .controller = @intCast(@min(@divTrunc(number, 256), 255)), .axis = @intCast(@mod(number, 256)) } },
        };
    }
};

/// The stick: the one the game reads now, chosen by the game (`Joystick` left out), or another
/// controller, by its place among those the joystick reads.
pub const Stick = union(enum) {
    kept,
    automatic,
    controller: u8,
};

/// What the pointer finds on the panel.
pub const PanelItem = union(enum) {
    /// A controller's row, by its place among those the joystick reads.
    controller: u8,
    controllers_arrow: Arrow,
    axes_arrow: Arrow,
    /// A role's word on SET BY MOVING's line.
    pick: Pick,
};

/// The tab's state.
pub const Controller = struct {
    shown: ui.page_screen.PageScreen = .{},
    /// The controller whose axes show.
    selected: u8 = 0,
    stick: Stick = .kept,
    /// Whether `starlancer.ini` names the stick (`Joystick`), without which the game chooses it.
    stick_named: bool = false,
    choices: std.EnumArray(Pick, Choice) = .initFill(.automatic),
    /// The roles whose axis is reversed.
    invert: std.EnumSet(Pick) = .empty,
    /// The dead zones, in percent.
    dead_zones: Zones = .initFill(default_dead_zone),
    /// The settings as `starlancer.ini` has them, which leaving compares with.
    kept: Kept = .{},
    /// The role waiting for an axis to move, and where every axis stood as the wait started.
    picking: ?Picking = null,
    /// The controllers' list and the selected controller's axes, which scroll.
    controllers: ui.list.Held = .of(0, 1, 0, 0),
    axes: ui.list.Held = .of(0, 1, 0, 0),
    /// The panel's item under the pointer, lit.
    lit: ?PanelItem = null,

    const Kept = struct {
        choices: std.EnumArray(Pick, Choice) = .initFill(.automatic),
        invert: std.EnumSet(Pick) = .empty,
        dead_zones: Zones = .initFill(default_dead_zone),
    };

    /// Each role's dead zone, in percent.
    const Zones = std.EnumArray(Pick, u8);

    pub const Picking = struct { pick: Pick, from: input.RawAxes };

    /// Reads the settings from `starlancer.ini`, and the axes that the game uses now, and opens
    /// the page with them.
    pub fn enter(tab: *Controller, context: Context) void {
        const file = context.settings_file.profile;
        const joystick = &context.devices.joystick;
        var kept: Kept = .{ .dead_zones = .initFill(zoneOf(interface.deadZone(file))) };
        for (std.enums.values(Pick)) |pick| {
            if (interface.axisDeadZone(file, pick)) |zone| kept.dead_zones.set(pick, zoneOf(zone));
            kept.choices.set(pick, .of(file.value(joy_section, interface.axisSetting(pick)), joystick.roles.get(pick)));
            kept.invert.setPresent(pick, file.int(joy_section, interface.invertSetting(pick), 0) != 0);
        }
        const skin_list = menus.skin(.settings).list;
        tab.* = .{
            .stick_named = file.value(joy_section, "Joystick") != null,
            .choices = kept.choices,
            .invert = kept.invert,
            .dead_zones = kept.dead_zones,
            .kept = kept,
            .controllers = .of(0, 1, context.ticks, skin_list.scroll_ticks),
            .axes = .of(0, 1, context.ticks, skin_list.scroll_ticks),
        };
        var joy: JoyConfig = .of(tab, context);
        tab.shown.open(menus.pageOf(.controller), joy.store(), context.ticks);
    }

    /// A pass of the tab: the wait for an axis, the page, with `down` whether the pointer's press
    /// is the page's to take, and the panel's lists and items.
    pub fn pass(tab: *Controller, context: Context, down: bool) void {
        const joystick = &context.devices.joystick;
        if (tab.picking) |picking| if (moved(joystick, &picking.from)) |at| {
            tab.choices.set(picking.pick, .{ .axis = at });
            tab.picking = null;
        };
        const placed = video.placing(context.window, context.text);
        const shape = tab.panel(placed, joystick);
        var joy: JoyConfig = .of(tab, context);
        const outcome = tab.shown.pass(.{
            .pointer = context.pointer.at,
            .down = down,
            .wheel = context.pointer.wheel,
            .scroll = canvas_module.heldArrow(&context.devices.keyboard),
            .ticks = context.ticks,
            .typed = .none,
        }, joy.store(), placed, &.{});
        const inside = placed.solved.point(context.pointer.at);
        if (shape.controllers.holds(inside)) tab.controllers.scrollBy(context.pointer.wheel, null, context.ticks);
        if (shape.axes.holds(inside)) tab.axes.scrollBy(context.pointer.wheel, null, context.ticks);
        tab.lit = if (down) null else tab.itemAt(shape, joystick, inside);
        const press = switch (outcome orelse return) {
            .panel => |pressed| pressed,
            .escape, .extra => return,
        };
        const item = tab.itemAt(shape, joystick, press.at) orelse return;
        if (item != .pick) tab.picking = null;
        switch (item) {
            .controller => |row| tab.selected = row,
            .controllers_arrow => |way| tab.controllers.scrollHeld(way, context.ticks),
            .axes_arrow => |way| tab.axes.scrollHeld(way, context.ticks),
            .pick => |pick| tab.picking = if (tab.picking != null and tab.picking.?.pick == pick) null else .{ .pick = pick, .from = joystick.raw },
        }
    }

    /// Whether a press that began on the page is still down: on an item, or holding a knob.
    pub fn holdsPress(tab: *const Controller) bool {
        return tab.shown.held or tab.shown.dragged != null;
    }

    /// Ends the wait for an axis; whether one was waited for.
    pub fn stopPicking(tab: *Controller) bool {
        defer tab.picking = null;
        return tab.picking != null;
    }

    /// RESET DEFAULTS: the automatic axes, none reversed, the default dead zone, and the game
    /// chooses the stick.
    pub fn reset(tab: *Controller, context: Context) void {
        tab.picking = null;
        var joy: JoyConfig = .of(tab, context);
        tab.shown.reset(joy.store());
    }

    /// CANCEL CHANGES: the settings as the screen opened.
    pub fn cancel(tab: *Controller, context: Context) void {
        tab.picking = null;
        var joy: JoyConfig = .of(tab, context);
        tab.shown.cancel(joy.store());
    }

    /// Whether a setting differs from `starlancer.ini`.
    pub fn changed(tab: Controller) bool {
        const stick_changed = switch (tab.stick) {
            .kept => false,
            .automatic => tab.stick_named,
            .controller => true,
        };
        return stick_changed or !tab.invert.eql(tab.kept.invert) or !std.meta.eql(tab.dead_zones, tab.kept.dead_zones) or
            !std.meta.eql(tab.choices, tab.kept.choices);
    }

    /// As the screen is left: writes the settings that changed to `starlancer.ini`, and has the
    /// driver open the controllers again with them. An axis of a controller that `Controllers`
    /// doesn't name yet also names it there, so that the game finds it again.
    ///
    /// When STICK chose another stick, every chosen axis is written again so that it keeps
    /// pointing at the same axis: a number alone is an axis of the stick, so an axis of the new
    /// stick becomes its number alone, and an axis of the old stick takes the old stick's name in
    /// `Controllers`. Where the old stick has no name there, the choice goes back to AUTOMATIC.
    pub fn save(tab: *Controller, context: Context) Allocator.Error!void {
        if (!tab.changed()) return;
        const file = context.settings_file;
        const joystick = &context.devices.joystick;
        const new_stick: ?u8 = switch (tab.stick) {
            .controller => |chosen| if (chosen > 0 and chosen <= joystick.other_count) chosen else null,
            .kept, .automatic => null,
        };
        const stick = new_stick orelse 0;
        for (std.enums.values(Pick)) |pick| {
            const choice = tab.choices.get(pick);
            if (new_stick == null and std.meta.eql(choice, tab.kept.choices.get(pick))) continue;
            const key = interface.axisSetting(pick);
            switch (choice) {
                .automatic => try file.remove(joy_section, key),
                .none => try file.write(joy_section, key, "-1"),
                .kept => {},
                .axis => |at| {
                    var buffer: [input.ControllerName.max_len + 8]u8 = undefined;
                    const value = axisValue(&buffer, joystick, at, stick) orelse {
                        try file.remove(joy_section, key);
                        tab.choices.set(pick, .automatic);
                        continue;
                    };
                    try file.write(joy_section, key, value);
                    if (at.controller != stick and at.controller > 0 and at.controller <= joystick.other_count) {
                        const other = &joystick.others[at.controller - 1];
                        if (other.spec.len > 0) try file.write(interface.controllers_section, other.name.slice(), other.spec.slice());
                    }
                },
            }
        }
        for (std.enums.values(Pick)) |pick| {
            const reversed = tab.invert.contains(pick);
            if (reversed != tab.kept.invert.contains(pick)) try file.writeInt(joy_section, interface.invertSetting(pick), @intFromBool(reversed));
        }
        for (std.enums.values(Pick)) |pick| {
            const zone = tab.dead_zones.get(pick);
            if (zone != tab.kept.dead_zones.get(pick)) try file.writeInt(joy_section, interface.deadZoneSetting(pick), zone);
        }
        if (new_stick) |chosen| {
            try file.write(joy_section, "Joystick", stickSpec(file.profile, joystick, chosen));
            tab.stick_named = true;
        } else if (tab.stick == .automatic and tab.stick_named) {
            try file.remove(joy_section, "Joystick");
            tab.stick_named = false;
        }
        if (context.own) |own| own.reconnect();
        tab.kept = .{ .choices = tab.choices, .invert = tab.invert, .dead_zones = tab.dead_zones };
        tab.stick = .kept;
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

    fn roleOf(tab: Controller, joystick: *const input.Joystick, at: input.AxisAt) ?Pick {
        for (std.enums.values(Pick)) |role| {
            if (tab.shownAxis(joystick, role)) |used| if (std.meta.eql(used, at)) return role;
        }
        return null;
    }

    /// The controller whose axes show: the selected one, while it is attached.
    fn showing(tab: Controller, joystick: *const input.Joystick) u8 {
        return @min(tab.selected, joystick.controllerCount() -| 1);
    }

    /// The panel in `placed`, its lists showing as many rows as it has room for.
    fn panel(tab: *Controller, placed: ui.page_screen.Placing, joystick: *const input.Joystick) PanelShape {
        const shape: PanelShape = .of(tab.shown.panelArea(placed, panel_name).?, menus.skin(.settings));
        tab.controllers.rows.count = if (joystick.attached()) joystick.controllerCount() else 0;
        tab.controllers = tab.controllers.showing(shape.controllerRows());
        tab.axes.rows.count = if (joystick.attached()) joystick.axisCount(tab.showing(joystick)) else 0;
        tab.axes = tab.axes.showing(shape.axisRows());
        return shape;
    }

    /// The panel's item at `at`, in the panel's units.
    fn itemAt(tab: Controller, shape: PanelShape, joystick: *const input.Joystick, at: [2]i32) ?PanelItem {
        if (tab.controllers.scrolls()) if (shape.controllersArrows().itemAt(at)) |way| return .{ .controllers_arrow = way };
        if (tab.axes.scrolls()) if (shape.axesArrows().itemAt(at)) |way| return .{ .axes_arrow = way };
        for (tab.controllers.rows.first..tab.controllers.rows.end()) |row| {
            if (shape.controllerRow(row - tab.controllers.rows.first).holds(at)) return .{ .controller = @intCast(row) };
        }
        if (joystick.attached() and !onGamepad(joystick)) for (std.enums.values(Pick)) |pick| {
            if (shape.pickArea(pick).holds(at)) return .{ .pick = pick };
        };
        return null;
    }

    /// The page, and the panel over it, laid out for a window of `window` and drawn at the
    /// template's share.
    pub fn draw(tab: Controller, canvas: Canvas, art: *hud.Art, devices: *const input.Devices, window: [2]u32) canvas_module.Error!void {
        const placed = video.placing(window, canvas.strings.source());
        const painter: skin.Painter = .{ .canvas = canvas.drawnAt(placed.solved.share), .art = art };
        const surface = painter.surface();
        try tab.shown.paint(surface, placed);
        const shape: PanelShape = .of(tab.shown.panelArea(placed, panel_name).?, placed.skin);
        try tab.paintPanel(surface, shape, devices, placed.text);
    }

    /// The panel: the controllers, the selected one's axes and buttons, and SET BY MOVING.
    fn paintPanel(tab: Controller, surface: ui.draw.Surface, shape: PanelShape, devices: *const input.Devices, text: ui.text.Source) ui.draw.Error!void {
        const joystick = &devices.joystick;
        surface.box(shape.controllers);
        surface.box(shape.axes);
        if (!joystick.attached()) {
            try surface.text(.small, shape.controllerRow(0).insideAt(), text.words(named.no_controller), .plain, .left);
            return;
        }
        for (tab.controllers.rows.first..tab.controllers.rows.end()) |row| {
            const controller: u8 = @intCast(row);
            const cell = shape.controllerRow(row - tab.controllers.rows.first);
            const lit = tab.lit != null and std.meta.eql(tab.lit.?, PanelItem{ .controller = controller });
            const colour: ui.draw.Colour = if (tab.showing(joystick) == controller) .bright else if (lit) .notice else .plain;
            const is_stick = switch (tab.stick) {
                .controller => |chosen| chosen == controller,
                .kept, .automatic => controller == 0,
            };
            const mark = text.words(named.stick);
            const mark_width = if (is_stick) surface.textWidth(.small, mark) + menus.grid else 0;
            var cut: [input.ControllerName.max_len + 4]u8 = undefined;
            const name = surface.cut(.small, &cut, devices.shownName(controller) orelse controllerDevice(joystick, controller), cell.area.width - 2 * cell_inset - mark_width);
            try surface.text(.small, cell.insideAt(), name, colour, .left);
            if (is_stick) try surface.text(.small, .{ cell.right() - cell_inset, cell.insideAt()[1] }, mark, .notice, .right);
        }
        if (tab.controllers.scrolls()) try shape.controllersArrows().paint(surface, litArrow(tab.lit, .controllers_arrow));
        try tab.paintAxes(surface, shape, devices, text);
    }

    /// The selected controller's axes moving, each with what the game uses it for, its buttons
    /// down, and SET BY MOVING's line. The list marks the controller they are of.
    fn paintAxes(tab: Controller, surface: ui.draw.Surface, shape: PanelShape, devices: *const input.Devices, text: ui.text.Source) ui.draw.Error!void {
        const joystick = &devices.joystick;
        const controller = tab.showing(joystick);
        const inner = shape.axesInner();
        for (tab.axes.rows.first..tab.axes.rows.end()) |axis| {
            const at: input.AxisAt = .{ .controller = controller, .axis = @intCast(axis) };
            const line = shape.axisLine(axis - tab.axes.rows.first);
            var number: [4]u8 = undefined;
            var label: [32]u8 = undefined;
            const digits = std.fmt.bufPrint(&number, "{d}", .{axis}) catch unreachable;
            try surface.text(.small, .{ line.label_end, line.y }, text.filled(&label, named.axis, &.{digits}), .plain, .right);
            const role = tab.roleOf(joystick, at);
            paintBar(surface, line.bar, joystick.raw[controller][axis], role != null, if (role) |used| tab.dead_zones.get(used) else null);
            if (role) |used| try surface.fitted(.small, .{ line.role_x, line.y }, line.role_width, text.words(roleRef(used)), .notice, .left);
        }
        if (tab.axes.scrolls()) try shape.axesArrows().paint(surface, litArrow(tab.lit, .axes_arrow));
        var numbers: [160]u8 = undefined;
        var buttons: [192]u8 = undefined;
        const down = buttonsDown(&numbers, joystick, controller);
        const buttons_words = if (down.len == 0) text.words(named.no_button_down) else text.filled(&buttons, named.buttons_down, &.{down});
        try surface.fitted(.small, .{ inner.x, shape.buttonsY() }, inner.width, buttons_words, .plain, .left);
        const pick_y = shape.pickY();
        if (tab.picking) |picking| {
            var waiting: [64]u8 = undefined;
            try surface.fitted(.small, .{ inner.x, pick_y }, inner.width, text.filled(&waiting, named.move_an_axis, &.{text.words(roleRef(picking.pick))}), .bright, .left);
            return;
        }
        const drawn = surface.dimmedUnless(!onGamepad(joystick));
        try drawn.fitted(.small, .{ inner.x, pick_y }, shape.pick_from - inner.x - menus.grid, text.words(named.set_by_moving), .plain, .left);
        for (std.enums.values(Pick)) |pick| {
            const lit = tab.lit != null and std.meta.eql(tab.lit.?, PanelItem{ .pick = pick });
            try drawn.fittedIn(.small, shape.pickArea(pick), text.words(roleRef(pick)), if (lit) .notice else .plain);
        }
    }
};

/// The arrow of `which` lit, where the pointer is on one.
fn litArrow(lit: ?PanelItem, comptime which: std.meta.Tag(PanelItem)) ?Arrow {
    const item = lit orelse return null;
    return if (item == which) @field(item, @tagName(which)) else null;
}

/// How far inside a cell of the controllers' list its name starts.
const cell_inset = 4;

/// Where the panel's parts stand, in the units the page is drawn in: the controllers' list on the
/// left, its arrows right of it, and the axes' frame, with their arrows right of it at the panel's
/// right edge.
const PanelShape = struct {
    skin: *const ui.skin.Skin,
    controllers: Area,
    axes: Area,
    /// Where SET BY MOVING's roles start, across.
    pick_from: i32,

    /// The controllers' list's width, the pitch of its rows, which the pointer chooses, and of the
    /// axes' rows, which it doesn't.
    const list_width = 170;
    const controller_pitch = menus.least_target;
    const axis_pitch = 15;
    /// How far inside the axes' frame its lines start, and the room each of SET BY MOVING's roles
    /// takes.
    const inside = 8;
    const pick_room = 52;
    const bar_height = 7;
    const bar_drop = 4;
    const label_room = 48;
    const role_room = 60;

    fn of(area: Area, look: *const ui.skin.Skin) PanelShape {
        const arrows = look.list.arrows_room;
        const controllers: Area = .{ .x = area.x, .y = area.y, .width = list_width, .height = area.height };
        const axes_x = controllers.right() + arrows;
        const axes: Area = .{ .x = axes_x, .y = area.y, .width = area.right() - arrows - axes_x, .height = area.height };
        return .{ .skin = look, .controllers = controllers, .axes = axes, .pick_from = axes.right() - inside - 4 * pick_room };
    }

    fn controllerRows(shape: PanelShape) u8 {
        return @intCast(@max(1, @divTrunc(shape.controllers.height - 2 * inside, controller_pitch)));
    }

    /// The cell of the controllers' row shown `place`th.
    fn controllerRow(shape: PanelShape, place: usize) Cell {
        return .{ .area = .{ .x = shape.controllers.x + inside / 2, .y = shape.controllers.y + inside / 2 + @as(i32, @intCast(place)) * controller_pitch, .width = list_width - inside, .height = controller_pitch } };
    }

    fn controllersArrows(shape: PanelShape) ui.widgets.ListArrows {
        return ui.widgets.listArrows(shape.skin, .{ shape.controllers.right() + shape.skin.list.arrows_gap, shape.controllers.y });
    }

    fn axesArrows(shape: PanelShape) ui.widgets.ListArrows {
        return ui.widgets.listArrows(shape.skin, .{ shape.axes.right() + shape.skin.list.arrows_gap, shape.axes.y });
    }

    /// The axes' frame less its inside room.
    fn axesInner(shape: PanelShape) Area {
        return .{ .x = shape.axes.x + inside, .y = shape.axes.y + inside, .width = shape.axes.width - 2 * inside, .height = shape.axes.height - 2 * inside };
    }

    /// Where the buttons' line and SET BY MOVING's line stand, at the bottom of the frame.
    fn pickY(shape: PanelShape) i32 {
        const inner = shape.axesInner();
        return inner.bottom() - axis_pitch;
    }

    fn buttonsY(shape: PanelShape) i32 {
        return shape.pickY() - axis_pitch - inside / 2;
    }

    /// Where the axes' rows start, at the top of the frame.
    fn firstAxisY(shape: PanelShape) i32 {
        return shape.axesInner().y;
    }

    fn axisRows(shape: PanelShape) u8 {
        return @intCast(@max(1, @divTrunc(shape.buttonsY() - shape.firstAxisY(), axis_pitch)));
    }

    const AxisLine = struct { y: i32, label_end: i32, bar: Area, role_x: i32, role_width: i32 };

    /// The axis row shown `place`th: its label, its bar, and the role the game uses it for.
    fn axisLine(shape: PanelShape, place: usize) AxisLine {
        const inner = shape.axesInner();
        const y = shape.firstAxisY() + @as(i32, @intCast(place)) * axis_pitch;
        const bar_x = inner.x + label_room + menus.grid;
        const role_x = inner.right() - role_room;
        return .{
            .y = y,
            .label_end = inner.x + label_room,
            .bar = .{ .x = bar_x, .y = y + bar_drop, .width = role_x - menus.grid - bar_x, .height = bar_height },
            .role_x = role_x,
            .role_width = role_room,
        };
    }

    /// Where the pointer finds a role on SET BY MOVING's line.
    fn pickArea(shape: PanelShape, pick: Pick) Area {
        return .{ .x = shape.pick_from + @as(i32, @backingInt(pick)) * pick_room, .y = shape.pickY() - 2, .width = pick_room, .height = menus.least_target };
    }
};

/// A cell of the controllers' list.
const Cell = struct {
    area: Area,

    fn holds(cell: Cell, at: [2]i32) bool {
        return cell.area.holds(at);
    }

    fn insideAt(cell: Cell) [2]i32 {
        return .{ cell.area.x + cell_inset, cell.area.y + 3 };
    }

    fn right(cell: Cell) i32 {
        return cell.area.right();
    }
};

/// The page's store over `JoyConfig`, for a pass: the tab's settings, and the controllers to show
/// them with.
const JoyConfig = struct {
    tab: *Controller,
    joystick: *const input.Joystick,
    devices: *const input.Devices,
    text: ui.text.Source,

    fn of(tab: *Controller, context: Context) JoyConfig {
        return .{ .tab = tab, .joystick = &context.devices.joystick, .devices = context.devices, .text = context.text };
    }

    fn store(joy: *JoyConfig) ui.page.Store {
        return .{ .context = joy, .vtable = &.{ .get = get, .set = set, .state = state, .step = step, .words = words } };
    }

    fn from(context: *anyopaque) *JoyConfig {
        return @ptrCast(@alignCast(context));
    }

    const Part = enum { axis, invert, dead_zone };
    const Key = struct { pick: Pick, part: Part };

    /// The role and the part of `key`; null for STICK's.
    fn keyOf(key: []const u8) ?Key {
        inline for (comptime std.enums.values(Pick)) |pick| {
            if (std.mem.eql(u8, key, axisKey(pick))) return .{ .pick = pick, .part = .axis };
            if (std.mem.eql(u8, key, invertKey(pick))) return .{ .pick = pick, .part = .invert };
            if (std.mem.eql(u8, key, zoneKey(pick))) return .{ .pick = pick, .part = .dead_zone };
        }
        return null;
    }

    fn get(context: *anyopaque, key: []const u8) ?Value {
        const joy = from(context);
        const tab = joy.tab;
        const found = keyOf(key) orelse {
            if (!std.mem.eql(u8, key, stick_key)) return null;
            return .{ .number = switch (tab.stick) {
                .kept => if (tab.stick_named) 0 else automatic_value,
                .automatic => automatic_value,
                .controller => |chosen| @floatFromInt(chosen),
            } };
        };
        return switch (found.part) {
            .axis => tab.choices.get(found.pick).valueOf(),
            .invert => .{ .boolean = tab.invert.contains(found.pick) },
            .dead_zone => .{ .number = @floatFromInt(tab.dead_zones.get(found.pick)) },
        };
    }

    /// A change on a row ends the wait for an axis.
    fn set(context: *anyopaque, key: []const u8, value: Value) void {
        const joy = from(context);
        const tab = joy.tab;
        tab.picking = null;
        const found = keyOf(key) orelse {
            if (!std.mem.eql(u8, key, stick_key)) return;
            const number = ui.fields.into(i32, value) orelse return;
            tab.stick = if (number < 0) .automatic else if (number == 0) .kept else .{ .controller = @intCast(@min(number, 255)) };
            return;
        };
        switch (found.part) {
            .axis => tab.choices.set(found.pick, .ofValue(value)),
            .invert => tab.invert.setPresent(found.pick, ui.fields.into(bool, value) orelse return),
            .dead_zone => tab.dead_zones.set(found.pick, @intCast(std.math.clamp(ui.fields.into(i32, value) orelse return, 0, most_dead_zone))),
        }
    }

    /// STICK shows with two controllers or more. On a gamepad the axes are dimmed, and the
    /// throttle's rows too.
    fn state(context: *anyopaque, key: []const u8) ui.page.State {
        const joy = from(context);
        const found = keyOf(key) orelse return if (joy.joystick.controllerCount() > 1) .usable else .hidden;
        if (!onGamepad(joy.joystick)) return .usable;
        if (found.part == .axis or gamepadAxis(found.pick) == null) return .dimmed;
        return .usable;
    }

    fn step(context: *anyopaque, key: []const u8, current: Value, by: Step) Value {
        const joy = from(context);
        const found = keyOf(key) orelse return .{ .number = @floatFromInt(stepStick(joy.joystick, joy.tab.stick_named, ui.fields.into(i32, current) orelse automatic_value, by)) };
        if (found.part != .axis) return current;
        return stepChoice(joy.joystick, .ofValue(current), by).valueOf();
    }

    fn words(context: *anyopaque, key: []const u8, value: Value, buffer: *[ui.page.text_room]u8) ?Ref {
        const joy = from(context);
        const found = keyOf(key) orelse return .{ .words = joy.stickWords(ui.fields.into(i32, value) orelse automatic_value, buffer) };
        return switch (found.part) {
            .axis => if (onGamepad(joy.joystick))
                @as(Ref, gamepadAxis(found.pick) orelse named.none)
            else
                Ref{ .words = joy.choiceWords(.ofValue(value), joy.tab.shownAxis(joy.joystick, found.pick), buffer) },
            .invert => null,
            .dead_zone => .{ .words = std.fmt.bufPrint(buffer, "{d}%", .{ui.fields.into(i32, value) orelse 0}) catch "" },
        };
    }

    /// An axis as the rows write it: the controller's name and the axis's number, such as
    /// THROTTLE 2.
    fn axisWords(joy: JoyConfig, buffer: []u8, at: input.AxisAt) []const u8 {
        var writer: std.Io.Writer = .fixed(buffer);
        writer.print("{s} {d}", .{ joy.devices.shownName(at.controller) orelse stick_word, at.axis }) catch {};
        return writer.buffered();
    }

    /// The words for a choice: AUTOMATIC with the axis it gives, NONE, or the axis.
    fn choiceWords(joy: JoyConfig, choice: Choice, used: ?input.AxisAt, buffer: []u8) []const u8 {
        var axis: [ui.page.text_room]u8 = undefined;
        return switch (choice) {
            .automatic => joy.text.filled(buffer, named.automatic_of, &.{if (used) |at| joy.axisWords(&axis, at) else joy.text.words(named.none)}),
            .none => joy.text.words(named.none),
            .axis => |at| joy.axisWords(buffer, at),
            .kept => joy.text.words(named.kept),
        };
    }

    /// STICK's words: AUTOMATIC, with the stick the game chose where the file names none, or a
    /// controller's name.
    fn stickWords(joy: JoyConfig, value: i32, buffer: []u8) []const u8 {
        const joystick = joy.joystick;
        if (value < 0) {
            if (joy.tab.stick_named or !joystick.attached()) return joy.text.words(named.automatic);
            return joy.text.filled(buffer, named.automatic_of, &.{joy.devices.shownName(0) orelse joystick.name});
        }
        const controller: u8 = @intCast(@min(value, joystick.controllerCount() -| 1));
        return joy.devices.shownName(controller) orelse controllerDevice(joystick, controller);
    }
};

/// What the tab calls the stick where `Controllers` gives it no name.
const stick_word = "JOY";

/// The device name of `controller`.
fn controllerDevice(joystick: *const input.Joystick, controller: u8) []const u8 {
    return if (controller == 0) joystick.name else joystick.others[controller - 1].device.slice();
}

/// A dead zone in hundredths of a percent, as `starlancer.ini` has it, in whole percent.
fn zoneOf(hundredths: u16) u8 {
    return @intCast(@min(hundredths / 100, 100));
}

/// Whether the game reads a gamepad, whose axes the settings can't choose.
fn onGamepad(joystick: *const input.Joystick) bool {
    return joystick.attached() and joystick.kind == .gamepad;
}

/// The axis of a gamepad that `pick` reads, which the platform fixes
/// (`platform.joystick.gamepad_axes`); null for the throttle, which a gamepad's buttons give.
fn gamepadAxis(pick: Pick) ?Ref {
    return switch (pick) {
        .x => named.left_stick_x,
        .y => named.left_stick_y,
        .throttle => null,
        .twist => named.right_stick_x,
    };
}

/// How far an axis moves from where it was as the wait started before it is taken: a quarter of
/// its travel.
pub const pick_travel = 16384;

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
    var chosen = ui.page.steppedIndex(at, count, step);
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

/// STICK's value a step from `current`: AUTOMATIC, the stick the file names where it names one,
/// then every other controller, round from the last to the first.
fn stepStick(joystick: *const input.Joystick, named_in_file: bool, current: i32, step: Step) i32 {
    var values: [input.max_controllers + 1]i32 = undefined;
    var count: usize = 0;
    values[count] = automatic_value;
    count += 1;
    if (named_in_file) {
        values[count] = 0;
        count += 1;
    }
    for (1..joystick.controllerCount()) |controller| {
        values[count] = @intCast(controller);
        count += 1;
    }
    const at = std.mem.findScalar(i32, values[0..count], current);
    return values[ui.page.steppedIndex(at, count, step)];
}

/// The value of an axis setting, such as `XAxis` or `ThrottleAxis`, for `at`, where controller
/// `stick` is to be the stick: its number alone on that stick, or else the controller's name and
/// its number. Null for an axis of the stick of now, which is to be another, where `Controllers`
/// gives it no name.
fn axisValue(buffer: []u8, joystick: *const input.Joystick, at: input.AxisAt, stick: u8) ?[]const u8 {
    if (at.controller == stick) return std.fmt.bufPrint(buffer, "{d}", .{at.axis}) catch unreachable;
    const name = joystick.shownName(at.controller) orelse return null;
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ name, at.axis }) catch null;
}

/// The value of `Joystick` that chooses controller `chosen` as the stick, written as
/// `Controllers` names it, with its serial number or `#n` where identical controllers need it:
/// what `Controllers` holds for it, or else what it should hold, or else its device's name.
fn stickSpec(file: profile.Profile, joystick: *const input.Joystick, chosen: u8) []const u8 {
    const other = &joystick.others[chosen - 1];
    if (other.spec.len > 0) return other.spec.slice();
    return file.value(interface.controllers_section, other.name.slice()) orelse other.device.slice();
}

/// The numbers of the buttons of `controller` held down, such as 0, 11; empty for none.
fn buttonsDown(buffer: []u8, joystick: *const input.Joystick, controller: u8) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    var any = false;
    for (0..joystick.buttonCount(controller)) |number| {
        if (!joystick.pressed[controller].isSet(number)) continue;
        writer.print("{s}{d}", .{ if (any) ", " else "", number }) catch break;
        any = true;
    }
    return writer.buffered();
}

/// A bar for an axis at `value`: its outline, the part from its middle to where the axis stands,
/// and the edges of the dead zone of `zone` percent, where the game uses the axis.
fn paintBar(surface: ui.draw.Surface, bar: Area, value: i16, used: bool, zone: ?u8) void {
    surface.box(bar);
    const middle = bar.x + @divTrunc(bar.width, 2);
    const at = barPosition(bar, value);
    surface.fill(.{ .x = @min(middle, at), .y = bar.y + 2, .width = @max(1, @as(i32, @intCast(@abs(at - middle)))), .height = bar.height - 4 }, if (used) .progress else .marked);
    if (zone) |percent| {
        const reach = zoneReach(bar, percent);
        for ([_]i32{ middle - reach, middle + reach }) |x| surface.line(.{ x, bar.y - 1 }, .{ x, bar.bottom() });
    }
}

/// How far from a bar's middle a dead zone of `percent` reaches.
fn zoneReach(bar: Area, percent: u8) i32 {
    return @divTrunc(@as(i32, @min(percent, 100)) * (@divTrunc(bar.width, 2) - 1), 100);
}

/// Where a bar shows an axis at `value`, across.
fn barPosition(bar: Area, value: i16) i32 {
    return bar.x + 1 + @divTrunc((@as(i32, value) + 32768) * (bar.width - 2), 65535);
}

const Recorder = settings.testing.Recorder;

/// The tab in the tests, with what a pass reads.
const Tested = struct {
    arena: std.heap.ArenaAllocator = .init(std.testing.allocator),
    file: profile.File = undefined,
    devices: input.Devices = testDevices(),
    recorder: Recorder = .{},
    window: [2]u32 = menus.smallest_window,
    ticks: u32 = 0,
    tab: Controller = .{},

    fn init(tested: *Tested, text: []const u8) void {
        tested.file = .{ .arena = tested.arena.allocator(), .profile = .{ .text = text } };
        tested.tab.enter(tested.context(.{}));
    }

    fn deinit(tested: *Tested) void {
        tested.arena.deinit();
    }

    fn context(tested: *Tested, pointer: canvas_module.Pointer) Context {
        return .{ .pointer = pointer, .devices = &tested.devices, .settings_file = &tested.file, .ticks = tested.ticks, .own = tested.recorder.own(), .window = tested.window };
    }

    fn placed(tested: *const Tested) ui.page_screen.Placing {
        return video.placing(tested.window, .english);
    }

    fn shape(tested: *const Tested) PanelShape {
        return .of(tested.tab.shown.panelArea(tested.placed(), panel_name).?, menus.skin(.settings));
    }

    /// A click in the middle of `area` of the panel: the pointer there with its button up, then
    /// down, then up again.
    fn click(tested: *Tested, area: Area) void {
        const at = tested.placed().solved.onDesign(area).middle();
        tested.ticks += 10;
        tested.tab.pass(tested.context(.{ .at = at }), false);
        tested.tab.pass(tested.context(.{ .at = at, .down = true }), true);
        tested.tab.pass(tested.context(.{ .at = at }), false);
    }

    fn store(tested: *Tested, joy: *JoyConfig) ui.page.Store {
        joy.* = .of(&tested.tab, tested.context(.{}));
        return joy.store();
    }

    fn save(tested: *Tested) !void {
        try tested.tab.save(tested.context(.{}));
    }

    fn written(tested: *Tested, key: []const u8) ?[]const u8 {
        return tested.file.profile.value(joy_section, key);
    }
};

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
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("");
    try std.testing.expectEqual(Choice.automatic, tested.tab.choices.get(.throttle));
    // THROTTLE on SET BY MOVING's line waits; a small move takes nothing, the lever pushed takes
    // the throttle's axis 2.
    tested.click(tested.shape().pickArea(.throttle));
    try std.testing.expectEqual(Pick.throttle, tested.tab.picking.?.pick);
    tested.devices.joystick.raw[0][0] = 9000;
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(tested.tab.picking != null);
    tested.devices.joystick.raw[1][2] = -32768;
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expectEqual(null, tested.tab.picking);
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 2 } }, tested.tab.choices.get(.throttle));
    // The row shows it at once.
    const row = page.find(axisKey(.throttle)).?;
    try std.testing.expectEqual(Choice.valueOf(.{ .axis = .{ .controller = 1, .axis = 2 } }), tested.tab.shown.valueOf(row));
    // Leaving writes it with the controller's name, names the controller, and opens the
    // controllers again.
    try tested.save();
    try std.testing.expectEqualStrings("THROTTLE 2", tested.written("ThrottleAxis").?);
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", tested.file.profile.value(interface.controllers_section, "THROTTLE").?);
    try std.testing.expectEqual(1, tested.recorder.reconnected);
    // Nothing changed, nothing is written, and the controllers stay as they are.
    try tested.save();
    try std.testing.expectEqual(1, tested.recorder.reconnected);
}

test "a click on the role waited for, or a change on a row, ends the wait" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("");
    tested.click(tested.shape().pickArea(.x));
    try std.testing.expect(tested.tab.picking != null);
    tested.click(tested.shape().pickArea(.x));
    try std.testing.expectEqual(null, tested.tab.picking);
    tested.click(tested.shape().pickArea(.y));
    var joy: JoyConfig = undefined;
    tested.store(&joy).set(invertKey(.x), .{ .boolean = true });
    try std.testing.expectEqual(null, tested.tab.picking);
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
    // Each choice keeps its value on its row.
    for ([_]Choice{ .automatic, .none, .kept, .{ .axis = .{ .controller = 3, .axis = 15 } } }) |choice| {
        try std.testing.expectEqual(choice, Choice.ofValue(choice.valueOf()));
    }
}

test "STICK steps through AUTOMATIC, the stick the file names, and the others" {
    var devices = testDevices();
    const joystick = &devices.joystick;
    try std.testing.expectEqual(1, stepStick(joystick, false, automatic_value, .on));
    try std.testing.expectEqual(automatic_value, stepStick(joystick, false, 1, .on));
    try std.testing.expectEqual(0, stepStick(joystick, true, automatic_value, .on));
    try std.testing.expectEqual(1, stepStick(joystick, true, automatic_value, .back));
}

test "the settings read from starlancer.ini, and written back" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("[JoyConfig]\nThrottleAxis=THROTTLE 0\nTwistAxis=-1\nDeadZone=5\nThrottleDeadZone=0\nThrottleInvert=1\n");
    const tab = &tested.tab;
    try std.testing.expectEqual(Choice{ .axis = .{ .controller = 1, .axis = 0 } }, tab.choices.get(.throttle));
    try std.testing.expectEqual(Choice.none, tab.choices.get(.twist));
    // DeadZone for every axis but the throttle, which has its own.
    try std.testing.expectEqual(5, tab.dead_zones.get(.x));
    try std.testing.expectEqual(0, tab.dead_zones.get(.throttle));
    try std.testing.expect(tab.invert.eql(.initOne(.throttle)));
    var buffer: [ui.page.text_room]u8 = undefined;
    var joy: JoyConfig = undefined;
    const store = tested.store(&joy);
    try std.testing.expectEqualStrings("THROTTLE 0", store.words(axisKey(.throttle), store.get(axisKey(.throttle)).?, &buffer).?.words);
    try std.testing.expectEqualStrings("AUTO: JOY 0", store.words(axisKey(.x), store.get(axisKey(.x)).?, &buffer).?.words);
    try std.testing.expectEqualStrings("5%", store.words(zoneKey(.x), store.get(zoneKey(.x)).?, &buffer).?.words);
    // The throttle's controller made the stick, the twist automatic, the throttle not reversed and
    // the dead zone moved: each is written.
    store.set(stick_key, .{ .number = 1 });
    store.set(axisKey(.twist), store.step(axisKey(.twist), store.get(axisKey(.twist)).?, .back));
    try std.testing.expectEqual(Choice.automatic, tab.choices.get(.twist));
    store.set(invertKey(.throttle), .{ .boolean = false });
    store.set(invertKey(.x), .{ .boolean = true });
    store.set(zoneKey(.twist), .{ .number = 80 });
    try std.testing.expectEqual(most_dead_zone, tab.dead_zones.get(.twist));
    try std.testing.expect(tab.changed());
    try tested.save();
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", tested.written("Joystick").?);
    try std.testing.expectEqual(null, tested.written("TwistAxis"));
    try std.testing.expectEqualStrings("0", tested.written("ThrottleInvert").?);
    try std.testing.expectEqualStrings("1", tested.written("XInvert").?);
    try std.testing.expectEqual(null, tested.written("YInvert"));
    try std.testing.expectEqualStrings("50", tested.written("TwistDeadZone").?);
    try std.testing.expectEqual(null, tested.written("XDeadZone"));
    // The throttle's lever is now an axis of the stick.
    try std.testing.expectEqualStrings("0", tested.written("ThrottleAxis").?);
    // CANCEL CHANGES puts back what the screen opened with; RESET DEFAULTS lets the game choose
    // the stick again.
    tested.tab.enter(tested.context(.{}));
    const again = tested.store(&joy);
    again.set(invertKey(.twist), .{ .boolean = true });
    tab.pass(tested.context(.{}), false);
    try std.testing.expect(tab.changed());
    tab.cancel(tested.context(.{}));
    try std.testing.expect(!tab.changed());
    tab.reset(tested.context(.{}));
    try tested.save();
    try std.testing.expectEqual(null, tested.written("Joystick"));
    try std.testing.expectEqual(null, tested.written("ThrottleAxis"));
}

test "a new stick keeps the chosen axes" {
    const text = "[JoyConfig]\nYAxis=3\nThrottleAxis=THROTTLE 2\nTwistAxis=-1\n";
    var tested: Tested = .{};
    defer tested.deinit();
    tested.devices.joystick.stick_name = .of("VKB");
    tested.devices.joystick.roles = .init(.{ .x = .{ .axis = 0 }, .y = .{ .axis = 3 }, .throttle = .{ .controller = 1, .axis = 2 }, .twist = null });
    tested.init(text);
    var joy: JoyConfig = undefined;
    tested.store(&joy).set(stick_key, .{ .number = 1 });
    try tested.save();
    // Y stays on the old stick, by its name, and the throttle's lever is now an axis of the stick.
    try std.testing.expectEqualStrings("VKB 3", tested.written("YAxis").?);
    try std.testing.expectEqualStrings("2", tested.written("ThrottleAxis").?);
    try std.testing.expectEqualStrings("-1", tested.written("TwistAxis").?);
    try std.testing.expectEqual(null, tested.written("XAxis"));
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", tested.written("Joystick").?);
    // The new stick isn't named in Controllers for its axis.
    try std.testing.expectEqual(null, tested.file.profile.value(interface.controllers_section, "THROTTLE"));

    // Without a name for the old stick, its axis can't be written: Y goes back to AUTOMATIC.
    tested.file = .{ .arena = tested.arena.allocator(), .profile = .{ .text = text } };
    tested.devices.joystick.stick_name = .{};
    tested.tab.enter(tested.context(.{}));
    tested.store(&joy).set(stick_key, .{ .number = 1 });
    try tested.save();
    try std.testing.expectEqual(null, tested.written("YAxis"));
    try std.testing.expectEqual(Choice.automatic, tested.tab.choices.get(.y));
    try std.testing.expectEqualStrings("2", tested.written("ThrottleAxis").?);
}

test "STICK names one of two identical controllers as Controllers does" {
    var tested: Tested = .{};
    defer tested.deinit();
    const joystick = &tested.devices.joystick;
    joystick.others[0] = .{ .name = .of("LEFT"), .device = .of("VKB-Sim Gladiator NXT L"), .buttons = 30, .axes = 6 };
    joystick.others[1] = .{ .name = .of("GLADIATOR"), .device = .of("VKB-Sim Gladiator NXT L"), .spec = .of("VKB-Sim Gladiator NXT L #2"), .buttons = 30, .axes = 6 };
    joystick.other_count = 2;
    tested.init("[Controllers]\nLEFT=Gladiator #1\n");
    var joy: JoyConfig = undefined;
    // The second, which Controllers doesn't name, by the line that would name it.
    tested.store(&joy).set(stick_key, .{ .number = 2 });
    try tested.save();
    try std.testing.expectEqualStrings("VKB-Sim Gladiator NXT L #2", tested.written("Joystick").?);
    // The first, by what Controllers holds for it.
    tested.store(&joy).set(stick_key, .{ .number = 1 });
    try tested.save();
    try std.testing.expectEqualStrings("Gladiator #1", tested.written("Joystick").?);
}

test "on a gamepad, the axes are fixed and only INVERT and DEAD ZONE apply" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.devices.joystick.kind = .gamepad;
    tested.devices.joystick.other_count = 0;
    tested.init("");
    var joy: JoyConfig = undefined;
    const store = tested.store(&joy);
    try std.testing.expectEqual(ui.page.State.dimmed, store.state(axisKey(.x)));
    try std.testing.expectEqual(ui.page.State.usable, store.state(invertKey(.x)));
    try std.testing.expectEqual(ui.page.State.usable, store.state(zoneKey(.twist)));
    // The throttle, which a gamepad's buttons give, has nothing to set.
    try std.testing.expectEqual(ui.page.State.dimmed, store.state(invertKey(.throttle)));
    try std.testing.expectEqual(ui.page.State.dimmed, store.state(zoneKey(.throttle)));
    // One controller: no STICK row.
    try std.testing.expectEqual(ui.page.State.hidden, store.state(stick_key));
    var buffer: [ui.page.text_room]u8 = undefined;
    try std.testing.expectEqual(named.left_stick_x, store.words(axisKey(.x), store.get(axisKey(.x)).?, &buffer).?);
    // SET BY MOVING takes nothing.
    tested.click(tested.shape().pickArea(.x));
    try std.testing.expectEqual(null, tested.tab.picking);
}

test "the panel and the rows fit the page, at 800 by 600 and in a large window" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("");
    for ([_][2]u32{ menus.smallest_window, .{ 1920, 1080 } }) |window| {
        tested.window = window;
        tested.tab.pass(tested.context(.{}), false);
        const placed = tested.placed();
        const area = tested.tab.shown.panelArea(placed, panel_name).?;
        const layout = tested.tab.shown.layoutIn(placed);
        const whole = placed.solved.areas[placed.panel];
        // The panel at the top, the list of rows under it, both within the page, above the
        // buttons.
        try std.testing.expectEqual(whole.y, area.y);
        _ = layout;
        try std.testing.expect(placed.solved.onDesign(whole).bottom() <= settings.Button.ok.rect().y);
        const shape = tested.shape();
        try std.testing.expect(shape.axesArrows().pair.at[0] + shape.skin.list.arrows_size[0] <= area.right() + shape.skin.list.arrows_room);
        try std.testing.expect(shape.pickArea(.twist).right() <= shape.axes.right());
        try std.testing.expect(shape.pickArea(.x).x >= shape.axesInner().x + 80);
        try std.testing.expect(shape.axisRows() >= 4);
        try std.testing.expect(shape.controllerRows() >= 4);
        // The rows show whole, each axis on one line, and the panel takes the rest.
        for (rows, 0..) |row, at| {
            const line = tested.tab.shown.lineOf(placed, at) orelse continue;
            // A fixed section's rows stand the arrows' raise lower than its top.
            try std.testing.expect(line.y + shape.skin.row.height <= whole.bottom() + shape.skin.arrows.raise);
            if (row.column == 0) try std.testing.expect(line.y > area.bottom());
        }
        try std.testing.expectEqual(tested.tab.shown.lineOf(placed, page.find(axisKey(.y)).?).?.y, tested.tab.shown.lineOf(placed, page.find(zoneKey(.y)).?).?.y);
    }
    // A large window gives the panel more room.
    tested.window = menus.smallest_window;
    const few = tested.shape().axisRows();
    tested.window = .{ 1920, 1080 };
    try std.testing.expect(tested.shape().axisRows() > few);
}

test "the axes past those shown scroll into view" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.devices.joystick.axis_count = 12;
    tested.init("");
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(tested.tab.axes.scrolls());
    const shape = tested.shape();
    for (0..12) |_| tested.click(shape.axesArrows().area(.down));
    try std.testing.expectEqual(12, tested.tab.axes.rows.end());
    // The wheel over the axes scrolls them back.
    var wheeled: canvas_module.Pointer = .{ .at = tested.placed().solved.onDesign(shape.axes).middle() };
    wheeled.wheel = 5;
    tested.tab.pass(tested.context(wheeled), false);
    try std.testing.expectEqual(0, tested.tab.axes.rows.first);
    // A click on the throttle's row shows its axes.
    tested.click(shape.controllerRow(1).area);
    try std.testing.expectEqual(1, tested.tab.selected);
}

test "without a controller, the tab lists none and still draws its settings" {
    const gpa = std.testing.allocator;
    const device = @import("../../../surrender/srd3d/device.zig");
    const language = @import("../../language.zig");
    const spr = @import("../../../../formats/spr.zig");
    const fnt = @import("../../../../formats/fnt.zig");
    var recorder: device.testing.Recorder = .{ .gpa = gpa };
    defer recorder.deinit();
    const strings: language.Language = .{ .strings = &.{} };
    var font: hud.Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    defer font.deinit(gpa);
    const drawn: Canvas = .{ .gpa = gpa, .target = recorder.interface(), .window = .{ 640, 480 }, .fonts = .{ .large = &font, .small = &font }, .strings = &strings };
    const bytes = try spr.testing.paletteAndShapes(gpa, 0x80);
    defer gpa.free(bytes);
    var art: hud.Art = try .init(gpa, try .parse(bytes), null, null);
    defer art.deinit(gpa);
    var tested: Tested = .{};
    defer tested.deinit();
    tested.devices = .{};
    tested.init("");
    tested.tab.pass(tested.context(.{}), false);
    // No controller's row, nor SET BY MOVING; the rows stay, without STICK.
    try std.testing.expectEqual(null, tested.tab.itemAt(tested.shape(), &tested.devices.joystick, tested.shape().controllerRow(0).area.middle()));
    try std.testing.expectEqual(null, tested.tab.itemAt(tested.shape(), &tested.devices.joystick, tested.shape().pickArea(.x).middle()));
    try std.testing.expect(tested.tab.shown.lineOf(tested.placed(), page.find(axisKey(.twist)).?) != null);
    try std.testing.expectEqual(null, tested.tab.shown.lineOf(tested.placed(), page.find(stick_key).?));
    try tested.tab.draw(drawn, &art, &tested.devices, tested.window);
    try std.testing.expect(recorder.draws.items.len > 0);
    // With controllers, the panel draws them, their axes and SET BY MOVING.
    recorder.draws.clearRetainingCapacity();
    tested.devices = testDevices();
    tested.devices.joystick.pressed[0].set(3);
    tested.tab.pass(tested.context(.{}), false);
    try tested.tab.draw(drawn, &art, &tested.devices, tested.window);
    try std.testing.expect(recorder.draws.items.len > 0);
}

test "the tab's words are named" {
    const refs = comptime page.refs();
    for (refs) |ref| if (!ref.isNone()) try std.testing.expect(ref == .named);
    const all = comptime ui.text.namedOf(refs ++ ui.text.refsIn(named));
    try std.testing.expect(all.len > rows.len);
}

test zoneReach {
    const bar: Area = .{ .x = 10, .y = 0, .width = 190, .height = 7 };
    try std.testing.expectEqual(0, zoneReach(bar, 0));
    try std.testing.expectEqual(190 / 2 - 1, zoneReach(bar, 100));
    try std.testing.expectEqual(bar.x + 1, barPosition(bar, -32768));
    try std.testing.expectEqual(bar.x + bar.width - 1, barPosition(bar, 32767));
}
