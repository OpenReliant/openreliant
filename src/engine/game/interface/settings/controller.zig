//! The settings screen's CONTROLLER tab (`Controller`), added by OpenReliant
//! ([#491](https://github.com/OpenReliant/openreliant/issues/491)). The original has no screen for
//! these settings.
//!
//! It is a page of the menus' toolkit (`page`) whose parent is the settings screen, so the strip
//! of tabs places it as it places a mod's page. At the top is a panel that the tab draws itself
//! (`panel_name`). It takes the room the rows leave. On the left it lists the controllers attached,
//! with STICK beside the one the game reads. On the right it shows the stick's axes, which move
//! as SDL reports them, what the game uses each one for, and the buttons held down. Under the axes,
//! SET BY MOVING waits for an axis of the stick to move and gives it to the throttle or the twist.
//!
//! Under the panel, each row sets one setting of `JoyConfig` in `starlancer.ini`. A row shows what
//! the file holds, and leaving the screen writes only the settings that the player changed.
//!
//! - STICK chooses the controller the game uses (`Joystick`): AUTOMATIC, the text in the file, or
//!   an attached controller by its name.
//! - THROTTLE AXIS and TWIST AXIS choose the stick's axis for the throttle and the twist
//!   (`ThrottleAxis`, `TwistAxis`): AUTOMATIC, NONE or an axis.
//! - THROTTLE INVERT reverses the throttle (`ThrottleInvert`).
//! - DEAD ZONE sets how far every axis moves from its centre before the game uses it (`DeadZone`).
//!
//! A gamepad's axes are fixed, so on a gamepad the axis rows and THROTTLE INVERT are dimmed.
//!
//! After the settings are written, the driver opens the controller again with them
//! (`settings.Own.reconnect`).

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

/// The settings that take an axis of the stick.
pub const Pick = enum {
    throttle,
    twist,

    /// What the game uses the axis for.
    fn role(pick: Pick) input.AxisRole {
        return switch (pick) {
            .throttle => .throttle,
            .twist => .twist,
        };
    }

    /// Its setting in `JoyConfig`.
    fn setting(pick: Pick) []const u8 {
        return switch (pick) {
            .throttle => "ThrottleAxis",
            .twist => "TwistAxis",
        };
    }

    /// The key of its row.
    fn key(pick: Pick) []const u8 {
        return switch (pick) {
            .throttle => throttle_axis_key,
            .twist => twist_axis_key,
        };
    }
};

/// OpenReliant's words on the tab.
pub const named = struct {
    pub const title: Ref = .of("settings.controller.title", "CONTROLLER");
    pub const stick: Ref = .of("settings.controller.stick", "STICK");
    pub const automatic: Ref = .of("settings.controller.automatic", "AUTOMATIC");
    pub const automatic_of: Ref = .of("settings.controller.automatic_of", "AUTO: {1}");
    pub const none: Ref = .of("settings.value.none", "NONE");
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
};

/// The name of a role, as the panel shows it.
fn roleRef(role: input.AxisRole) Ref {
    return switch (role) {
        .x => named.x,
        .y => named.y,
        .throttle => named.throttle,
        .twist => named.twist,
    };
}

const stick_key = "stick";
const throttle_axis_key = "throttle_axis";
const twist_axis_key = "twist_axis";
const invert_key = "throttle_invert";
const zone_key = "dead_zone";

/// The name of the panel the tab draws, at the top of the page.
pub const panel_name = "controllers";

/// How tall the panel is at least, in the page's units: room for four controllers and four axes
/// at a time. It also takes the room the rows leave.
const panel_height = 100;

/// The dead zone without `DeadZone`, and the largest the slider sets, in percent.
const default_dead_zone: u8 = @intCast(input.default_dead_zone / 100);
const most_dead_zone = 100;

/// The values of the rows that choose: AUTOMATIC, NONE for an axis, the text of `Joystick` as the
/// file holds it for STICK, or else an axis or a controller by its number.
const automatic_value = -1;
const none_value = -2;
const file_value = -2;

const section = 1;

const rows = [_]Row{
    .{ .key = stick_key, .label = named.stick, .default = .{ .number = automatic_value }, .control = .stepped, .section = section },
    .{ .key = throttle_axis_key, .label = .of("settings.controller.throttle_axis", "THROTTLE AXIS"), .default = .{ .number = automatic_value }, .control = .stepped, .section = section },
    .{ .key = twist_axis_key, .label = .of("settings.controller.twist_axis", "TWIST AXIS"), .default = .{ .number = automatic_value }, .control = .stepped, .section = section },
    .{ .key = invert_key, .label = .of("settings.controller.throttle_invert", "THROTTLE INVERT"), .default = .{ .boolean = false }, .control = .toggle, .section = section },
    .{
        .key = zone_key,
        .label = .of("settings.controller.dead_zone", "DEAD ZONE"),
        .default = .{ .number = default_dead_zone },
        .control = .{ .slider = .{ .min = 0, .max = most_dead_zone, .step = 1 } },
        .section = section,
    },
};

/// The page's sections: the panel, then the rows.
const sections = [_]ui.page.Section{
    .{ .scrolls = false, .panel = .{ .name = panel_name, .height = panel_height, .fills = true } },
    .{ .scrolls = false },
};

/// The CONTROLLER tab's page, a tab of the settings screen.
pub const page: ui.page.Page = .{ .title = named.title, .rows = &rows, .sections = &sections, .parent = mod_options.settings_parent };

comptime {
    if (page.problem()) |problem| @compileError(problem);
    for (rows) |row| if (row.problem()) |problem| @compileError(row.key ++ ": " ++ problem);
}

/// The value of `ThrottleAxis` or `TwistAxis`, read as the driver reads it
/// (`platform.joystick.Choice`): no entry or no number for the automatic choice, a negative
/// number or one past 255 for none, and otherwise an axis of the stick.
pub const Choice = union(enum) {
    automatic,
    none,
    axis: u8,

    fn of(value: ?[]const u8) Choice {
        const text = std.mem.trim(u8, value orelse return .automatic, " \t");
        const number = std.fmt.parseInt(i16, text, 10) catch return .automatic;
        if (number < 0) return .none;
        return .{ .axis = std.math.cast(u8, number) orelse return .none };
    }

    /// Its value on its row.
    fn valueOf(choice: Choice) Value {
        return .{ .number = switch (choice) {
            .automatic => automatic_value,
            .none => none_value,
            .axis => |axis| @floatFromInt(axis),
        } };
    }

    /// The choice a row's value stands for.
    fn ofValue(given: Value) Choice {
        const number = ui.fields.into(i32, given) orelse return .automatic;
        if (number == none_value) return .none;
        return .{ .axis = std.math.cast(u8, number) orelse return .automatic };
    }
};

/// STICK's setting: the automatic choice, the text the file holds, or an attached controller.
pub const Stick = union(enum) {
    automatic,
    file,
    controller: u8,

    fn valueOf(stick: Stick) Value {
        return .{ .number = switch (stick) {
            .automatic => automatic_value,
            .file => file_value,
            .controller => |index| @floatFromInt(index),
        } };
    }

    fn ofValue(given: Value) Stick {
        const number = ui.fields.into(i32, given) orelse return .automatic;
        if (number == file_value) return .file;
        return .{ .controller = std.math.cast(u8, number) orelse return .automatic };
    }
};

/// The tab's settings, as the rows show them.
pub const Setup = struct {
    stick: Stick = .automatic,
    axes: std.EnumArray(Pick, Choice) = .initFill(.automatic),
    throttle_inverted: bool = false,
    /// In percent.
    dead_zone: u8 = default_dead_zone,
};

/// What the pointer finds on the panel.
pub const PanelItem = union(enum) {
    /// An attached controller's row, by its place in the list.
    controller: u8,
    controllers_arrow: Arrow,
    axes_arrow: Arrow,
    /// A role's word on SET BY MOVING's line.
    pick: Pick,
};

/// The tab's state.
pub const Controller = struct {
    shown: ui.page_screen.PageScreen = .{},
    settings: Setup = .{},
    /// The settings as `starlancer.ini` holds them, which leaving compares with.
    kept: Setup = .{},
    /// The text of `Joystick` in `starlancer.ini`, which STICK shows as it is.
    file_stick: input.ControllerName = .{},
    /// The role waiting for an axis to move, and where each axis stood as the wait started.
    picking: ?Picking = null,
    /// The controllers' list and the stick's axes, which scroll.
    controllers: ui.list.Held = .of(0, 1, 0, 0),
    axes: ui.list.Held = .of(0, 1, 0, 0),
    /// The panel's item under the pointer, lit.
    lit: ?PanelItem = null,

    pub const Picking = struct { pick: Pick, from: input.RawAxes };

    /// Reads the settings from `starlancer.ini` and opens the page with them.
    pub fn enter(tab: *Controller, context: Context) void {
        const file = context.settings_file.profile;
        var kept: Setup = .{
            .throttle_inverted = file.int(joy_section, "ThrottleInvert", 0) != 0,
            .dead_zone = zoneOf(interface.deadZone(file)),
        };
        for (std.enums.values(Pick)) |pick| kept.axes.set(pick, .of(file.value(joy_section, pick.setting())));
        const stick_text = std.mem.trim(u8, file.value(joy_section, "Joystick") orelse "", " \t");
        if (stick_text.len > 0) kept.stick = .file;
        const skin_list = menus.skin(.settings).list;
        tab.* = .{
            .settings = kept,
            .kept = kept,
            .file_stick = .of(stick_text),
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
        if (tab.picking) |picking| if (moved(joystick, &picking.from)) |axis| {
            tab.settings.axes.set(picking.pick, .{ .axis = axis });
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
            .controller => |index| tab.settings.stick = tab.stickOf(joystick, index),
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

    /// RESET DEFAULTS: the game chooses the stick and its axes, the throttle isn't reversed, and
    /// the dead zone is the game's.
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
        return !std.meta.eql(tab.settings, tab.kept);
    }

    /// As the screen is left: writes each setting that changed to `starlancer.ini`, and has the
    /// driver open the controller again with them. AUTOMATIC removes its setting from the file.
    pub fn save(tab: *Controller, context: Context) Allocator.Error!void {
        if (!tab.changed()) return;
        const file = context.settings_file;
        const chosen = tab.settings;
        if (!std.meta.eql(chosen.stick, tab.kept.stick)) switch (chosen.stick) {
            .automatic => try file.remove(joy_section, "Joystick"),
            .file => {},
            .controller => |index| {
                const attached = &context.devices.joystick.controllers;
                if (index < attached.count) try file.write(joy_section, "Joystick", attached.name(index));
            },
        };
        for (std.enums.values(Pick)) |pick| {
            const choice = chosen.axes.get(pick);
            if (std.meta.eql(choice, tab.kept.axes.get(pick))) continue;
            switch (choice) {
                .automatic => try file.remove(joy_section, pick.setting()),
                .none => try file.write(joy_section, pick.setting(), "-1"),
                .axis => |axis| try file.writeInt(joy_section, pick.setting(), axis),
            }
        }
        if (chosen.throttle_inverted != tab.kept.throttle_inverted) try file.writeInt(joy_section, "ThrottleInvert", @intFromBool(chosen.throttle_inverted));
        if (chosen.dead_zone != tab.kept.dead_zone) try file.writeInt(joy_section, "DeadZone", chosen.dead_zone);
        if (context.own) |own| own.reconnect();
        tab.kept = chosen;
    }

    /// The STICK setting that chooses attached controller `index`: the file's text where that is
    /// the controller's name, so that the file stays as it is.
    fn stickOf(tab: *const Controller, joystick: *const input.Joystick, index: u8) Stick {
        const text = tab.file_stick.slice();
        if (text.len > 0 and std.ascii.eqlIgnoreCase(text, joystick.controllers.name(index))) return .file;
        return .{ .controller = index };
    }

    /// The stick's axis that `pick` is read from as the tab shows it: the chosen axis, or the one
    /// the automatic choice gives.
    fn shownAxis(tab: Controller, joystick: *const input.Joystick, pick: Pick) ?u8 {
        return switch (tab.settings.axes.get(pick)) {
            .axis => |axis| if (axis < joystick.axis_count) axis else null,
            .none => null,
            .automatic => joystick.guessed.get(pick.role()),
        };
    }

    /// What the game uses the stick's axis `axis` for, as the tab shows it.
    fn roleOf(tab: Controller, joystick: *const input.Joystick, axis: u8) ?input.AxisRole {
        if (onGamepad(joystick)) return null;
        for ([_]input.AxisRole{ .x, .y }) |role| if (joystick.roles.get(role) == axis) return role;
        for (std.enums.values(Pick)) |pick| if (tab.shownAxis(joystick, pick) == axis) return pick.role();
        return null;
    }

    /// The panel in `placed`, its lists showing as many rows as it has room for.
    fn panel(tab: *Controller, placed: ui.page_screen.Placing, joystick: *const input.Joystick) PanelShape {
        const shape: PanelShape = .of(tab.shown.panelArea(placed, panel_name).?, menus.skin(.settings));
        tab.controllers.rows.count = if (joystick.attached()) joystick.controllers.count else 0;
        tab.controllers = tab.controllers.showing(shape.controllerRows());
        tab.axes.rows.count = if (joystick.attached()) joystick.axis_count else 0;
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
        try tab.paintPanel(surface, shape, &devices.joystick, placed.text);
    }

    /// The panel: the controllers attached, the stick's axes and buttons, and SET BY MOVING.
    fn paintPanel(tab: Controller, surface: ui.draw.Surface, shape: PanelShape, joystick: *const input.Joystick, text: ui.text.Source) ui.draw.Error!void {
        surface.box(shape.controllers);
        surface.box(shape.axes);
        if (!joystick.attached()) {
            try surface.text(.small, shape.controllerRow(0).insideAt(), text.words(named.no_controller), .plain, .left);
            return;
        }
        const attached = &joystick.controllers;
        for (tab.controllers.rows.first..tab.controllers.rows.end()) |row| {
            const index: u8 = @intCast(row);
            const cell = shape.controllerRow(row - tab.controllers.rows.first);
            const lit = tab.lit != null and std.meta.eql(tab.lit.?, PanelItem{ .controller = index });
            const is_stick = attached.stick == index;
            const mark = text.words(named.stick);
            const mark_width = if (is_stick) surface.textWidth(.small, mark) + menus.grid else 0;
            var cut: [input.ControllerName.max_len + 4]u8 = undefined;
            const name = surface.cut(.small, &cut, attached.name(index), cell.area.width - 2 * cell_inset - mark_width);
            try surface.text(.small, cell.insideAt(), name, if (lit) .notice else .plain, .left);
            if (is_stick) try surface.text(.small, .{ cell.right() - cell_inset, cell.insideAt()[1] }, mark, .notice, .right);
        }
        if (tab.controllers.scrolls()) try shape.controllersArrows().paint(surface, litArrow(tab.lit, .controllers_arrow));
        try tab.paintAxes(surface, shape, joystick, text);
    }

    /// The stick's axes as they move, each with what the game uses it for, its buttons down, and
    /// SET BY MOVING's line.
    fn paintAxes(tab: Controller, surface: ui.draw.Surface, shape: PanelShape, joystick: *const input.Joystick, text: ui.text.Source) ui.draw.Error!void {
        const inner = shape.axesInner();
        for (tab.axes.rows.first..tab.axes.rows.end()) |row| {
            const axis: u8 = @intCast(row);
            const line = shape.axisLine(row - tab.axes.rows.first);
            var number: [4]u8 = undefined;
            var label: [32]u8 = undefined;
            const digits = std.fmt.bufPrint(&number, "{d}", .{axis}) catch unreachable;
            try surface.text(.small, .{ line.label_end, line.y }, text.filled(&label, named.axis, &.{digits}), .plain, .right);
            const role = tab.roleOf(joystick, axis);
            paintBar(surface, line.bar, joystick.raw[axis], role != null, if (role != null) tab.settings.dead_zone else null);
            if (role) |used| try surface.fitted(.small, .{ line.role_x, line.y }, line.role_width, text.words(roleRef(used)), .notice, .left);
        }
        if (tab.axes.scrolls()) try shape.axesArrows().paint(surface, litArrow(tab.lit, .axes_arrow));
        var numbers: [160]u8 = undefined;
        var buttons: [192]u8 = undefined;
        const down = buttonsDown(&numbers, joystick);
        const buttons_words = if (down.len == 0) text.words(named.no_button_down) else text.filled(&buttons, named.buttons_down, &.{down});
        try surface.fitted(.small, .{ inner.x, shape.buttonsY() }, inner.width, buttons_words, .plain, .left);
        const pick_y = shape.pickY();
        if (tab.picking) |picking| {
            var waiting: [64]u8 = undefined;
            try surface.fitted(.small, .{ inner.x, pick_y }, inner.width, text.filled(&waiting, named.move_an_axis, &.{text.words(roleRef(picking.pick.role()))}), .bright, .left);
            return;
        }
        const drawn = surface.dimmedUnless(!onGamepad(joystick));
        try drawn.fitted(.small, .{ inner.x, pick_y }, shape.pick_from - inner.x - menus.grid, text.words(named.set_by_moving), .plain, .left);
        for (std.enums.values(Pick)) |pick| {
            const lit = tab.lit != null and std.meta.eql(tab.lit.?, PanelItem{ .pick = pick });
            try drawn.fittedIn(.small, shape.pickArea(pick), text.words(roleRef(pick.role())), if (lit) .notice else .plain);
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
/// left, its arrows right of it, and the axes' frame, with its arrows right of it at the panel's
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
    const pick_room = 60;
    const bar_height = 7;
    const bar_drop = 4;
    const label_room = 48;
    const role_room = 60;

    fn of(area: Area, look: *const ui.skin.Skin) PanelShape {
        const arrows = look.list.arrows_room;
        const controllers: Area = .{ .x = area.x, .y = area.y, .width = list_width, .height = area.height };
        const axes_x = controllers.right() + arrows;
        const axes: Area = .{ .x = axes_x, .y = area.y, .width = area.right() - arrows - axes_x, .height = area.height };
        const picks: i32 = @intCast(std.enums.values(Pick).len);
        return .{ .skin = look, .controllers = controllers, .axes = axes, .pick_from = axes.right() - inside - picks * pick_room };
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

    /// Where SET BY MOVING's line and the buttons' line stand, at the bottom of the frame.
    fn pickY(shape: PanelShape) i32 {
        return shape.axesInner().bottom() - axis_pitch;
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

/// The page's store over `JoyConfig`, for a pass: the tab's settings, and the controller to show
/// them with.
const JoyConfig = struct {
    tab: *Controller,
    joystick: *const input.Joystick,
    text: ui.text.Source,

    fn of(tab: *Controller, context: Context) JoyConfig {
        return .{ .tab = tab, .joystick = &context.devices.joystick, .text = context.text };
    }

    fn store(joy: *JoyConfig) ui.page.Store {
        return .{ .context = joy, .vtable = &.{ .get = get, .set = set, .state = state, .step = step, .words = words } };
    }

    fn from(context: *anyopaque) *JoyConfig {
        return @ptrCast(@alignCast(context));
    }

    /// The setting that `key` names.
    const Key = union(enum) { stick, axis: Pick, invert, dead_zone };

    fn keyOf(key: []const u8) ?Key {
        if (std.mem.eql(u8, key, stick_key)) return .stick;
        if (std.mem.eql(u8, key, invert_key)) return .invert;
        if (std.mem.eql(u8, key, zone_key)) return .dead_zone;
        for (std.enums.values(Pick)) |pick| if (std.mem.eql(u8, key, pick.key())) return .{ .axis = pick };
        return null;
    }

    fn get(context: *anyopaque, key: []const u8) ?Value {
        const chosen = &from(context).tab.settings;
        return switch (keyOf(key) orelse return null) {
            .stick => chosen.stick.valueOf(),
            .axis => |pick| chosen.axes.get(pick).valueOf(),
            .invert => .{ .boolean = chosen.throttle_inverted },
            .dead_zone => .{ .number = @floatFromInt(chosen.dead_zone) },
        };
    }

    /// A change on a row ends the wait for an axis.
    fn set(context: *anyopaque, key: []const u8, value: Value) void {
        const tab = from(context).tab;
        tab.picking = null;
        const chosen = &tab.settings;
        switch (keyOf(key) orelse return) {
            .stick => chosen.stick = .ofValue(value),
            .axis => |pick| chosen.axes.set(pick, .ofValue(value)),
            .invert => chosen.throttle_inverted = ui.fields.into(bool, value) orelse return,
            .dead_zone => chosen.dead_zone = @intCast(std.math.clamp(ui.fields.into(i32, value) orelse return, 0, most_dead_zone)),
        }
    }

    /// On a gamepad, whose axes are fixed, the axis rows and THROTTLE INVERT are dimmed.
    fn state(context: *anyopaque, key: []const u8) ui.page.State {
        const joy = from(context);
        return switch (keyOf(key) orelse return .usable) {
            .stick, .dead_zone => .usable,
            .axis, .invert => if (onGamepad(joy.joystick)) .dimmed else .usable,
        };
    }

    fn step(context: *anyopaque, key: []const u8, current: Value, by: Step) Value {
        const joy = from(context);
        return switch (keyOf(key) orelse return current) {
            .stick => joy.stepStick(.ofValue(current), by).valueOf(),
            .axis => stepChoice(joy.joystick.axis_count, .ofValue(current), by).valueOf(),
            .invert, .dead_zone => current,
        };
    }

    fn words(context: *anyopaque, key: []const u8, value: Value, buffer: *[ui.page.text_room]u8) ?Ref {
        const joy = from(context);
        return switch (keyOf(key) orelse return null) {
            .stick => .{ .words = joy.stickWords(.ofValue(value), buffer) },
            .axis => |pick| .{ .words = joy.choiceWords(.ofValue(value), joy.joystick.guessed.get(pick.role()), buffer) },
            .invert => null,
            .dead_zone => .{ .words = std.fmt.bufPrint(buffer, "{d}%", .{ui.fields.into(i32, value) orelse 0}) catch "" },
        };
    }

    /// The words for an axis: AXIS and its number.
    fn axisWords(joy: JoyConfig, buffer: []u8, axis: u8) []const u8 {
        var number: [4]u8 = undefined;
        return joy.text.filled(buffer, named.axis, &.{std.fmt.bufPrint(&number, "{d}", .{axis}) catch unreachable});
    }

    /// The words for a choice: AUTOMATIC with the axis it gives while a controller is attached,
    /// NONE, or the axis.
    fn choiceWords(joy: JoyConfig, choice: Choice, guessed: ?u8, buffer: []u8) []const u8 {
        return switch (choice) {
            .automatic => {
                if (!joy.joystick.attached()) return joy.text.words(named.automatic);
                var axis: [ui.page.text_room]u8 = undefined;
                return joy.text.filled(buffer, named.automatic_of, &.{if (guessed) |used| joy.axisWords(&axis, used) else joy.text.words(named.none)});
            },
            .none => joy.text.words(named.none),
            .axis => |axis| joy.axisWords(buffer, axis),
        };
    }

    /// STICK's words: AUTOMATIC with the controller it gives, the file's text, or a controller's
    /// name, cut short with "..." past the room a row keeps for them.
    fn stickWords(joy: JoyConfig, stick: Stick, buffer: *[ui.page.text_room]u8) []const u8 {
        const attached = &joy.joystick.controllers;
        var whole: [input.ControllerName.max_len + 16]u8 = undefined;
        const whole_words = switch (stick) {
            .automatic => if (attached.automatic) |index|
                joy.text.filled(&whole, named.automatic_of, &.{attached.name(index)})
            else
                joy.text.words(named.automatic),
            .file => joy.tab.file_stick.slice(),
            .controller => |index| if (index < attached.count) attached.name(index) else joy.text.words(named.automatic),
        };
        return cutShort(buffer, whole_words);
    }

    /// STICK's setting a step from `current`: AUTOMATIC, the file's text where it has one, then
    /// each attached controller that the file doesn't name, round from the last to the first.
    fn stepStick(joy: JoyConfig, current: Stick, by: Step) Stick {
        var choices: [input.Attached.max_attached + 2]Stick = undefined;
        var count: usize = 0;
        choices[count] = .automatic;
        count += 1;
        if (joy.tab.file_stick.len > 0) {
            choices[count] = .file;
            count += 1;
        }
        for (0..joy.joystick.controllers.count) |index| {
            const each = joy.tab.stickOf(joy.joystick, @intCast(index));
            if (each == .file) continue;
            choices[count] = each;
            count += 1;
        }
        const at = for (choices[0..count], 0..) |each, index| {
            if (std.meta.eql(each, current)) break index;
        } else null;
        return choices[ui.page.steppedIndex(at, count, by)];
    }
};

/// `words` whole where they fit in `buffer`, or else cut short and ended with "...".
fn cutShort(buffer: []u8, words: []const u8) []const u8 {
    if (words.len <= buffer.len) return words;
    const ellipsis = "...";
    const kept = std.mem.trimEnd(u8, words[0 .. buffer.len - ellipsis.len], " ");
    @memcpy(buffer[0..kept.len], kept);
    @memcpy(buffer[kept.len..][0..ellipsis.len], ellipsis);
    return buffer[0 .. kept.len + ellipsis.len];
}

test cutShort {
    var buffer: [12]u8 = undefined;
    try std.testing.expectEqualStrings("Short", cutShort(&buffer, "Short"));
    try std.testing.expectEqualStrings("Logitech...", cutShort(&buffer, "Logitech Extreme 3D Pro"));
}

/// A dead zone in hundredths of a percent, as `interface.deadZone` gives it, in whole percent.
fn zoneOf(hundredths: u16) u8 {
    return @intCast(@min(hundredths / 100, most_dead_zone));
}

/// Whether the game reads a gamepad, whose axes the settings can't choose.
fn onGamepad(joystick: *const input.Joystick) bool {
    return joystick.attached() and joystick.kind == .gamepad;
}

/// How far an axis moves from where it was as the wait started before it is taken: a quarter of
/// its travel.
pub const pick_travel = 16384;

/// The stick's axis that moved most since `from`, past `pick_travel`.
pub fn moved(joystick: *const input.Joystick, from: *const input.RawAxes) ?u8 {
    var best: ?u8 = null;
    var most: u32 = pick_travel;
    for (joystick.raw[0..joystick.axis_count], from[0..joystick.axis_count], 0..) |now, before, axis| {
        const travel = @abs(@as(i32, now) - before);
        if (travel > most) {
            most = travel;
            best = @intCast(axis);
        }
    }
    return best;
}

/// The choice a step from `current`: AUTOMATIC, NONE, then each of the stick's `axes` axes, round
/// from the last to the first. From an axis the stick doesn't have, the arrows go to AUTOMATIC or
/// to the last axis.
fn stepChoice(axes: u8, current: Choice, by: Step) Choice {
    const count = 2 + @as(usize, axes);
    const at: ?usize = switch (current) {
        .automatic => 0,
        .none => 1,
        .axis => |axis| if (axis < axes) 2 + @as(usize, axis) else null,
    };
    return switch (ui.page.steppedIndex(at, count, by)) {
        0 => .automatic,
        1 => .none,
        else => |index| .{ .axis = @intCast(index - 2) },
    };
}

/// The numbers of the stick's buttons held down, such as 0, 11; empty for none.
fn buttonsDown(buffer: []u8, joystick: *const input.Joystick) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    var any = false;
    for (0..joystick.buttons) |number| {
        if (!joystick.down(@intCast(number))) continue;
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

    /// The words of the row `key`, as it shows now.
    fn shown(tested: *Tested, key: []const u8, buffer: *[ui.page.text_room]u8) []const u8 {
        var joy: JoyConfig = undefined;
        const kept = tested.store(&joy);
        return kept.words(key, kept.get(key).?, buffer).?.words;
    }

    fn save(tested: *Tested) !void {
        try tested.tab.save(tested.context(.{}));
    }

    fn written(tested: *Tested, key: []const u8) ?[]const u8 {
        return tested.file.profile.value(joy_section, key);
    }
};

/// A six-axis stick, with a throttle attached beside it.
fn testDevices() input.Devices {
    var devices: input.Devices = .{};
    const joystick = &devices.joystick;
    joystick.handed = .{ .state = std.mem.zeroes(input.JoystickState) };
    joystick.name = "Logitech Extreme 3D Pro";
    joystick.buttons = 12;
    joystick.axis_count = 6;
    joystick.roles = .init(.{ .x = 0, .y = 1, .throttle = 2, .twist = 5 });
    joystick.guessed = joystick.roles;
    joystick.controllers.add("Logitech Extreme 3D Pro");
    joystick.controllers.add("Thrustmaster TWCS Throttle");
    joystick.controllers.stick = 0;
    joystick.controllers.automatic = 0;
    return devices;
}

test "the rows show what starlancer.ini holds" {
    var tested: Tested = .{};
    defer tested.deinit();
    var buffer: [ui.page.text_room]u8 = undefined;
    // Without the settings, the automatic choices, and what they give.
    tested.init("");
    // A name past a row's room is cut short.
    try std.testing.expectEqualStrings("AUTO: Logitech Extrem...", tested.shown(stick_key, &buffer));
    try std.testing.expectEqualStrings("AUTO: AXIS 2", tested.shown(throttle_axis_key, &buffer));
    try std.testing.expectEqualStrings("AUTO: AXIS 5", tested.shown(twist_axis_key, &buffer));
    try std.testing.expectEqualStrings("10%", tested.shown(zone_key, &buffer));
    // With them, the file's values, even an axis the stick doesn't have and a name that is only
    // part of a controller's.
    tested.init("[JoyConfig]\nJoystick=extreme\nThrottleAxis=7\nTwistAxis=-1\nThrottleInvert=1\nDeadZone=250\n");
    try std.testing.expectEqualStrings("extreme", tested.shown(stick_key, &buffer));
    try std.testing.expectEqualStrings("AXIS 7", tested.shown(throttle_axis_key, &buffer));
    try std.testing.expectEqualStrings("NONE", tested.shown(twist_axis_key, &buffer));
    try std.testing.expectEqualStrings("100%", tested.shown(zone_key, &buffer));
    try std.testing.expect(tested.tab.settings.throttle_inverted);
    // A value that isn't a number is the automatic choice, as the driver reads it.
    tested.init("[JoyConfig]\nThrottleAxis=lever\n");
    try std.testing.expectEqualStrings("AUTO: AXIS 2", tested.shown(throttle_axis_key, &buffer));
    // Without a controller, AUTOMATIC alone.
    tested.devices = .{};
    tested.init("");
    try std.testing.expectEqualStrings("AUTOMATIC", tested.shown(stick_key, &buffer));
    try std.testing.expectEqualStrings("AUTOMATIC", tested.shown(twist_axis_key, &buffer));
}

test "leaving writes only the settings that changed" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("[JoyConfig]\nJoystick=extreme\nThrottleAxis=7\nTwistAxis=-1\nDeadZone=5\n");
    // Nothing changed: nothing is written, and the controller stays as it is.
    try tested.save();
    try std.testing.expectEqual(0, tested.recorder.reconnected);
    var joy: JoyConfig = undefined;
    const store = tested.store(&joy);
    // The twist back to AUTOMATIC, the throttle reversed.
    store.set(twist_axis_key, store.step(twist_axis_key, store.get(twist_axis_key).?, .back));
    try std.testing.expectEqual(Choice.automatic, tested.tab.settings.axes.get(.twist));
    store.set(invert_key, .{ .boolean = true });
    try std.testing.expect(tested.tab.changed());
    try tested.save();
    try std.testing.expectEqual(null, tested.written("TwistAxis"));
    try std.testing.expectEqualStrings("1", tested.written("ThrottleInvert").?);
    // The rest stays as the file has it.
    try std.testing.expectEqualStrings("extreme", tested.written("Joystick").?);
    try std.testing.expectEqualStrings("7", tested.written("ThrottleAxis").?);
    try std.testing.expectEqualStrings("5", tested.written("DeadZone").?);
    try std.testing.expectEqual(1, tested.recorder.reconnected);
    // The throttle on axis 3, NONE for the twist, another stick and dead zone.
    store.set(throttle_axis_key, .{ .number = 3 });
    store.set(twist_axis_key, .{ .number = none_value });
    store.set(stick_key, .{ .number = 1 });
    store.set(zone_key, .{ .number = 250 });
    try std.testing.expectEqual(most_dead_zone, tested.tab.settings.dead_zone);
    try tested.save();
    try std.testing.expectEqualStrings("3", tested.written("ThrottleAxis").?);
    try std.testing.expectEqualStrings("-1", tested.written("TwistAxis").?);
    try std.testing.expectEqualStrings("Thrustmaster TWCS Throttle", tested.written("Joystick").?);
    try std.testing.expectEqualStrings("100", tested.written("DeadZone").?);
    try std.testing.expectEqual(2, tested.recorder.reconnected);
}

test "CANCEL CHANGES and RESET DEFAULTS" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("[JoyConfig]\nJoystick=extreme\nThrottleAxis=3\nThrottleInvert=1\n");
    var joy: JoyConfig = undefined;
    tested.store(&joy).set(throttle_axis_key, .{ .number = 4 });
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(tested.tab.changed());
    tested.tab.cancel(tested.context(.{}));
    try std.testing.expect(!tested.tab.changed());
    // RESET DEFAULTS leaves every choice to the game: leaving removes the settings.
    tested.tab.reset(tested.context(.{}));
    try tested.save();
    try std.testing.expectEqual(null, tested.written("Joystick"));
    try std.testing.expectEqual(null, tested.written("ThrottleAxis"));
    try std.testing.expectEqualStrings("0", tested.written("ThrottleInvert").?);
    // The dead zone was the default: it isn't written.
    try std.testing.expectEqual(null, tested.written("DeadZone"));
}

test "the arrows step through AUTOMATIC, NONE and each axis" {
    try std.testing.expectEqual(Choice.none, stepChoice(6, .automatic, .on));
    try std.testing.expectEqual(Choice{ .axis = 0 }, stepChoice(6, .none, .on));
    try std.testing.expectEqual(Choice.automatic, stepChoice(6, .{ .axis = 5 }, .on));
    try std.testing.expectEqual(Choice{ .axis = 5 }, stepChoice(6, .automatic, .back));
    // From an axis the stick doesn't have, to AUTOMATIC or to the last axis.
    try std.testing.expectEqual(Choice.automatic, stepChoice(6, .{ .axis = 7 }, .on));
    try std.testing.expectEqual(Choice{ .axis = 5 }, stepChoice(6, .{ .axis = 7 }, .back));
    // Each choice keeps its value on its row.
    for ([_]Choice{ .automatic, .none, .{ .axis = 0 }, .{ .axis = 255 } }) |choice| {
        try std.testing.expectEqual(choice, Choice.ofValue(choice.valueOf()));
    }
    for ([_]Stick{ .automatic, .file, .{ .controller = 0 }, .{ .controller = 15 } }) |stick| {
        try std.testing.expectEqual(stick, Stick.ofValue(stick.valueOf()));
    }
}

test "STICK steps through AUTOMATIC, the file's text, and the controllers" {
    var tested: Tested = .{};
    defer tested.deinit();
    var joy: JoyConfig = undefined;
    tested.init("");
    _ = tested.store(&joy);
    try std.testing.expectEqual(Stick{ .controller = 0 }, joy.stepStick(.automatic, .on));
    try std.testing.expectEqual(Stick{ .controller = 1 }, joy.stepStick(.automatic, .back));
    // The file's text comes after AUTOMATIC. Where it is a controller's whole name, that controller
    // isn't listed again.
    tested.init("[JoyConfig]\nJoystick=thrustmaster twcs throttle\n");
    _ = tested.store(&joy);
    try std.testing.expectEqual(Stick.file, joy.stepStick(.automatic, .on));
    try std.testing.expectEqual(Stick{ .controller = 0 }, joy.stepStick(.file, .on));
    try std.testing.expectEqual(Stick.automatic, joy.stepStick(.{ .controller = 0 }, .on));
}

test "a click on a controller makes it the stick" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("[JoyConfig]\nJoystick=Logitech Extreme 3D Pro\n");
    tested.tab.pass(tested.context(.{}), false);
    tested.click(tested.shape().controllerRow(1).area);
    try std.testing.expectEqual(Stick{ .controller = 1 }, tested.tab.settings.stick);
    // The controller the file names keeps the file as it is.
    tested.click(tested.shape().controllerRow(0).area);
    try std.testing.expectEqual(Stick.file, tested.tab.settings.stick);
    try std.testing.expect(!tested.tab.changed());
}

test "an axis that moves is taken" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("");
    // THROTTLE on SET BY MOVING's line waits; a small move takes nothing, the lever pushed takes
    // axis 3.
    tested.click(tested.shape().pickArea(.throttle));
    try std.testing.expectEqual(Pick.throttle, tested.tab.picking.?.pick);
    tested.devices.joystick.raw[0] = 9000;
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expect(tested.tab.picking != null);
    tested.devices.joystick.raw[3] = -32768;
    tested.tab.pass(tested.context(.{}), false);
    try std.testing.expectEqual(null, tested.tab.picking);
    try std.testing.expectEqual(Choice{ .axis = 3 }, tested.tab.settings.axes.get(.throttle));
    // The row shows it at once, and leaving writes it.
    const row = page.find(throttle_axis_key).?;
    try std.testing.expectEqual(Value{ .number = 3 }, tested.tab.shown.valueOf(row));
    try tested.save();
    try std.testing.expectEqualStrings("3", tested.written("ThrottleAxis").?);
}

test "a click on the role waited for, or a change on a row, ends the wait" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.init("");
    tested.click(tested.shape().pickArea(.twist));
    try std.testing.expect(tested.tab.picking != null);
    tested.click(tested.shape().pickArea(.twist));
    try std.testing.expectEqual(null, tested.tab.picking);
    tested.click(tested.shape().pickArea(.throttle));
    var joy: JoyConfig = undefined;
    tested.store(&joy).set(invert_key, .{ .boolean = true });
    try std.testing.expectEqual(null, tested.tab.picking);
}

test "on a gamepad, only STICK and DEAD ZONE apply" {
    var tested: Tested = .{};
    defer tested.deinit();
    tested.devices.joystick.kind = .gamepad;
    tested.init("");
    var joy: JoyConfig = undefined;
    const store = tested.store(&joy);
    try std.testing.expectEqual(ui.page.State.dimmed, store.state(throttle_axis_key));
    try std.testing.expectEqual(ui.page.State.dimmed, store.state(invert_key));
    try std.testing.expectEqual(ui.page.State.usable, store.state(zone_key));
    try std.testing.expectEqual(ui.page.State.usable, store.state(stick_key));
    // SET BY MOVING takes nothing, and no axis shows a role.
    tested.click(tested.shape().pickArea(.throttle));
    try std.testing.expectEqual(null, tested.tab.picking);
    try std.testing.expectEqual(null, tested.tab.roleOf(&tested.devices.joystick, 0));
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
        const whole = placed.solved.areas[placed.panel];
        // The panel at the top, the rows under it, both within the page, above the buttons.
        try std.testing.expectEqual(whole.y, area.y);
        try std.testing.expect(placed.solved.onDesign(whole).bottom() <= settings.Button.ok.rect().y);
        const shape = tested.shape();
        try std.testing.expect(shape.axesArrows().pair.at[0] + shape.skin.list.arrows_size[0] <= area.right() + shape.skin.list.arrows_room);
        try std.testing.expect(shape.pickArea(.twist).right() <= shape.axes.right());
        try std.testing.expect(shape.pickArea(.throttle).x >= shape.axesInner().x + 80);
        try std.testing.expect(shape.axisRows() >= 4);
        try std.testing.expect(shape.controllerRows() >= 4);
        // The rows show whole, under the panel. A fixed section's rows stand the arrows' raise
        // lower than its top.
        for (0..rows.len) |at| {
            const line = tested.tab.shown.lineOf(placed, at).?;
            try std.testing.expect(line.y + shape.skin.row.height <= whole.bottom() + shape.skin.arrows.raise);
            try std.testing.expect(line.y > area.bottom());
        }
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
    // No controller's row, nor SET BY MOVING; the rows stay.
    try std.testing.expectEqual(null, tested.tab.itemAt(tested.shape(), &tested.devices.joystick, tested.shape().controllerRow(0).area.middle()));
    try std.testing.expectEqual(null, tested.tab.itemAt(tested.shape(), &tested.devices.joystick, tested.shape().pickArea(.throttle).middle()));
    try std.testing.expect(tested.tab.shown.lineOf(tested.placed(), page.find(twist_axis_key).?) != null);
    try tested.tab.draw(drawn, &art, &tested.devices, tested.window);
    try std.testing.expect(recorder.draws.items.len > 0);
    // With controllers, the panel draws them, the stick's axes and SET BY MOVING.
    recorder.draws.clearRetainingCapacity();
    tested.devices = testDevices();
    tested.devices.joystick.state.buttons[3] = input.JoystickState.pressed;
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

test buttonsDown {
    var devices = testDevices();
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("", buttonsDown(&buffer, &devices.joystick));
    devices.joystick.state.buttons[0] = input.JoystickState.pressed;
    devices.joystick.state.buttons[11] = input.JoystickState.pressed;
    try std.testing.expectEqualStrings("0, 11", buttonsDown(&buffer, &devices.joystick));
}

test zoneReach {
    const bar: Area = .{ .x = 10, .y = 0, .width = 190, .height = 7 };
    try std.testing.expectEqual(0, zoneReach(bar, 0));
    try std.testing.expectEqual(190 / 2 - 1, zoneReach(bar, 100));
    try std.testing.expectEqual(bar.x + 1, barPosition(bar, -32768));
    try std.testing.expectEqual(bar.x + bar.width - 1, barPosition(bar, 32767));
}
