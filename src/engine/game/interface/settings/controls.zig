//! The settings screen's controls (`Controls`): the original's control configuration, screen 16 of
//! the front end (`controls_screen`, `0x0042B690`), with its drawing (`controls_screen_draw`,
//! `0x0042CD30`). The controllers and the check boxes are a page of options (`ui.page`) whose rows
//! stand where the original lays them out, and the list of actions is a list of bindings
//! (`ui.bindings`) in the two panes of the screen's template (`menus.controls`). It changes the
//! input settings and the bindings in `input.Devices`: a setting is written to `starlancer.ini` the
//! moment it changes, as the game writes it, and the bindings as the screen is left (`save`).
//!
//! The list holds `controls_list`'s 80 rows (`controls.list`): an action's name and its binding,
//! or a divider. A click on an action's row clears its binding and waits for a key or a joystick
//! button (`Waiting`); a key or a button another action holds asks first (`Conflict`).
//!
//! **Improvement:** the list shows 12 rows in the smallest window, as the game does, and more in a
//! larger one, where the panes' contents are drawn smaller (`ui.layout.Density`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const ui = @import("../../../ui.zig");
const input = @import("../../../input.zig");
const controls = input.controls;
const Action = controls.Action;
const Binding = controls.Binding;
const Modifier = input.ControlBinding.Modifier;
const profile = @import("../../../profile.zig");
const hud = @import("../../hud.zig");
const language = @import("../../language.zig");
const interface = @import("../../interface.zig");
const canvas_module = @import("../canvas.zig");
const Canvas = canvas_module.Canvas;
const Area = ui.layout.Area;
const Label = ui.sheet.Label;
const Arrow = ui.list.Arrow;
const dialog = @import("../dialog.zig");
const menus = @import("../menus.zig");
const settings = @import("../settings.zig");
const Context = settings.Context;
const skin = @import("../skin.zig");

/// The rows the list shows at full size (`0x0042B665`, `0x0042D177`).
pub const rows = 12;

/// How far above its pane a heading stands, and how far right of the pane's left FUNCTION and
/// CONTROL start (`0x0042CFC0`, `0x0042CFEC`).
const heading_rise = 19;
const heading_insets = [2]i32{ 5, 4 };
const heading_strings = [2]u32{ 0x17B, 0x17C };

/// PRIMARY CONTROLLER, over the controllers (`0x0042CDD6`).
const primary_controller: Label = .string(0x234, .{ 45, 327 }, .left);

/// The list as it lies in a window: the template's two panes (`menus.controls`), the actions' and
/// their bindings', whose contents are drawn at the template's share, so that a large window shows
/// more rows.
const Placed = struct {
    solved: ui.layout.Solved,
    list: ui.bindings.Layout,

    fn in(window: [2]u32) Placed {
        const solved = menus.templateOf(.controls).solve(window, &.{});
        return .{ .solved = solved, .list = .{
            .skin = skin.of(.settings),
            .names = solved.areas[menus.panel(menus.controls, "names")],
            .bound = solved.areas[menus.panel(menus.controls, "bound")],
        } };
    }

    /// The panes' headings, FUNCTION and CONTROL, in the large font.
    fn headings(placed: Placed) [2]Label {
        var made: [2]Label = undefined;
        for (&made, [_]Area{ placed.list.names, placed.list.bound }, heading_insets, heading_strings) |*heading, pane, inset, string| {
            heading.* = Label.string(string, .{ pane.x + inset, pane.y - heading_rise }, .left).in(.large);
        }
        return made;
    }
};

/// Where the page's rows lie: on the settings screen's panel at full size in any window, since
/// each has the place the game's screen gives it.
fn placing(text: ui.text.Source) ui.page_screen.Placing {
    return .{ .skin = skin.of(.settings), .solved = menus.templateOf(.settings).solveAt(canvas_module.size, 1, &.{}), .panel = menus.panel(menus.settings, "page"), .text = text };
}

/// The strings the list and the conflict's question are written with: SHIFT and CONTROL before a
/// key, AND before a button, which `input.ButtonName` names, and the empty binding's
/// ! NOT ASSIGNED ! (`0x0042D22A`, `0x0042D255`, `0x0042D2AC`, `0x0042D2E9`, `0x0042D38B`); CONTROL
/// as the question writes it (`0x0042C0BC`), This Key is already assigned to and Redefine Anyway?
/// (`0x0042C143`).
const shift_string = 0x311;
const control_string = 0x312;
const and_string = 0x545;
const not_assigned = 0x5B1;
const question_control_string = 0x17C;
const assigned_string = 0x5AF;
const anyway_string = 0x5B0;

/// The check boxes, top to bottom: their box at x 349, their label at x 367.
pub const Check = enum {
    force_feedback,
    invert_pitch,
    hat_enable,
    joystick_roll,

    const box_x = 349;
    /// How far left of a box the pointer finds it (`0x0042B70D` on).
    const reach = 4;

    /// Its row of the page: its box, with its label right of it.
    fn row(comptime check: Check) ui.page.Row {
        return .{
            .key = @tagName(check),
            .label = .{ .string = check.string() },
            .default = .{ .boolean = false },
            .control = .toggle,
            .beside = true,
            .at = .{ box_x, check.y() },
            .box = .{ .label_gap = skin.check_gap, .reach = reach },
        };
    }

    /// Its row (`0x0042B70D` on).
    fn y(check: Check) i32 {
        return switch (check) {
            .force_feedback => 325,
            .invert_pitch => 349,
            .hat_enable => 373,
            .joystick_roll => 397,
        };
    }

    fn string(check: Check) u32 {
        return switch (check) {
            .force_feedback => 0x17D,
            .invert_pitch => 0x17E,
            .hat_enable => 0x17F,
            .joystick_roll => 0x233,
        };
    }

    /// The setting it changes.
    fn setting(check: Check) interface.Setting {
        return switch (check) {
            .force_feedback => .force_feedback,
            .invert_pitch => .joystick_invert,
            .hat_enable => .hat_enable,
            .joystick_roll => .twist_enable,
        };
    }

    /// Whether it can be changed, else it is dimmed: FORCE FEEDBACK from a joystick that has it,
    /// steering; HAT ENABLE and JOYSTICK ROLL while the joystick steers (`0x0042BBB4`,
    /// `0x0042BC4F`, `0x0042BE79`), but JOYSTICK ROLL not for a gamepad, whose right stick always
    /// rolls (`input.Devices.twistRolls`).
    fn usable(check: Check, devices: *const input.Devices) bool {
        const steering = devices.controlMode() == .joystick;
        return switch (check) {
            .force_feedback => devices.joystick.rumbles and steering,
            .invert_pitch => true,
            .hat_enable => steering,
            .joystick_roll => steering and devices.joystick.kind != .gamepad,
        };
    }

    /// Whether it is ticked: where it can be changed, and its setting is on (`0x0042D96C` on).
    /// INVERT PITCH is ticked while pitch is as the stick has it, `JoystickInvert` 1; and JOYSTICK
    /// ROLL while the twist rolls and the joystick steers, a gamepad's dimmed.
    fn ticked(check: Check, devices: *const input.Devices) bool {
        const kept = devices.settings;
        return switch (check) {
            .force_feedback => kept.force_feedback and check.usable(devices),
            .invert_pitch => kept.joystick_invert,
            .hat_enable => kept.hat_enabled and check.usable(devices),
            .joystick_roll => devices.twistRolls() and devices.controlMode() == .joystick,
        };
    }

    fn flip(check: Check, kept: *input.Settings) void {
        switch (check) {
            .force_feedback => kept.force_feedback = !kept.force_feedback,
            .invert_pitch => kept.joystick_invert = !kept.joystick_invert,
            .hat_enable => kept.hat_enabled = !kept.hat_enabled,
            .joystick_roll => kept.twist_enabled = !kept.twist_enabled,
        }
    }
};

/// PRIMARY CONTROLLER's choices, top to bottom: their box at x 45, their label at x 67.
///
/// **Improvement:** MOUSE, which steers by the mouse (`Controller` 2). The game has its case
/// (`0x0042BF15`) and its string, but neither a place nor a label, so only the file sets it.
pub const Controller = enum {
    joystick,
    mouse,
    keyboard,

    const box_x = 45;
    const label_x = box_x + skin.controller_gap;

    /// Its row of the page: its box, with its label right of it.
    fn row(comptime controller: Controller) ui.page.Row {
        return .{ .key = @tagName(controller), .label = .{ .string = controller.string() }, .default = .{ .boolean = false }, .control = .toggle, .beside = true, .at = .{ box_x, controller.y() } };
    }

    fn y(controller: Controller) i32 {
        return switch (controller) {
            .joystick => 349,
            .mouse => 373,
            .keyboard => 397,
        };
    }

    fn string(controller: Controller) u32 {
        return switch (controller) {
            .joystick => 0x235,
            .mouse => 0x236,
            .keyboard => 0x237,
        };
    }

    /// How far JOYSTICK's label reaches at most: `margin` short of the check boxes.
    const room = Check.box_x - margin - label_x;
    const margin = 8;

    fn mode(controller: Controller) input.ControlMode {
        return switch (controller) {
            .joystick => .joystick,
            .mouse => .mouse,
            .keyboard => .keyboard,
        };
    }

    /// Whether it can be chosen, else it is dimmed: JOYSTICK with a joystick (`0x0042BECF`).
    fn usable(controller: Controller, devices: *const input.Devices) bool {
        return controller != .joystick or devices.joystick.device != null;
    }
};

/// The controllers and the check boxes as a page, each row where the game's screen has it. A
/// controller's box is ticked while it steers, and a click on it chooses it.
const page_rows = made: {
    var made: [std.enums.values(Controller).len + std.enums.values(Check).len]ui.page.Row = undefined;
    var at: usize = 0;
    for (std.enums.values(Controller)) |controller| {
        made[at] = controller.row();
        at += 1;
    }
    for (std.enums.values(Check)) |check| {
        made[at] = check.row();
        at += 1;
    }
    break :made made;
};

pub const page: ui.page.Page = .{ .title = .{ .string = 0x10A }, .rows = &page_rows, .sections = &.{.{ .scrolls = false }} };

comptime {
    if (page.problem()) |problem| @compileError(problem);
}

/// The page's store for one pass of the screen: the input settings, each written to the file as it
/// changes (`flush`).
const Kept = struct {
    devices: *input.Devices,
    changed: ?interface.Setting = null,

    fn store(kept: *Kept) ui.page.Store {
        return .{ .context = kept, .vtable = &.{ .get = get, .set = set, .state = state } };
    }

    fn flush(kept: *Kept, settings_file: *profile.File) Allocator.Error!void {
        if (kept.changed) |setting| try interface.saveSetting(kept.devices.settings, settings_file, setting);
        kept.changed = null;
    }

    fn from(context: *anyopaque) *Kept {
        return @ptrCast(@alignCast(context));
    }

    fn get(context: *anyopaque, key: []const u8) ?ui.page.Value {
        const devices = from(context).devices;
        if (std.meta.stringToEnum(Controller, key)) |controller| return .{ .boolean = devices.controlMode() == controller.mode() };
        const check = std.meta.stringToEnum(Check, key) orelse return null;
        return .{ .boolean = check.ticked(devices) };
    }

    /// A check box that can be changed changes (`0x0042BBAD` on), and a controller that can be
    /// chosen steers.
    fn set(context: *anyopaque, key: []const u8, _: ui.page.Value) void {
        const kept = from(context);
        if (std.meta.stringToEnum(Controller, key)) |controller| {
            kept.devices.settings.control_mode = controller.mode();
            kept.changed = .controller;
        } else if (std.meta.stringToEnum(Check, key)) |check| {
            check.flip(&kept.devices.settings);
            kept.changed = check.setting();
        }
    }

    fn state(context: *anyopaque, key: []const u8) ui.page.State {
        const devices = from(context).devices;
        const usable = if (std.meta.stringToEnum(Controller, key)) |controller|
            controller.usable(devices)
        else if (std.meta.stringToEnum(Check, key)) |check|
            check.usable(devices)
        else
            true;
        return if (usable) .usable else .dimmed;
    }
};

/// The modifiers a key is taken with as a row waits, in the order they are tried: none, Shift and
/// Ctrl (`0x0042C072` on). Alt is never taken.
const taken_modifiers = [_]Modifier{ .none, .shift, .control };

/// A row waiting for a key or a button: its action, and its binding as the wait began, which a
/// wait ended with nothing taken puts back.
const Waiting = struct {
    action: RowAction,
    old: Binding,
    generation: u64 = 0,
};

/// A set of joystick buttons, by their numbers.
const Buttons = std.bit_set.Static(input.JoystickState.max_buttons);

/// What a waiting row has taken that another action holds: a key of `controls.keys`, by its place
/// there, with its modifier, or a joystick button.
const Taken = union(enum) {
    key: struct { index: u8, modifier: Modifier },
    button: u8,
};

/// The question a key or a button another action holds asks (`interface_confirm(-1)`,
/// `0x0042C1D4`, `0x0042C42B`): its words are put together as it is drawn (`question`).
const Conflict = struct {
    taken: Taken,
    holder: RowAction,
    generation: u64 = 0,
    question: dialog.Confirm = .{ .message = .{ .words = "" } },
};

/// The screen uses one binding path for original actions and registry entries.
const RowAction = union(enum) {
    original: Action,
    custom: usize,

    fn binding(action: RowAction, devices: *const input.Devices) *const Binding {
        return switch (action) {
            .original => |original| devices.bindings.getPtrConst(original),
            .custom => |index| &devices.mod_actions.?.entries[index].binding,
        };
    }

    fn mutable(action: RowAction, devices: *input.Devices) *Binding {
        return switch (action) {
            .original => |original| devices.bindings.getPtr(original),
            .custom => |index| &devices.mod_actions.?.entries[index].binding,
        };
    }

    fn label(action: RowAction, devices: *const input.Devices, strings: *const language.Language) []const u8 {
        return switch (action) {
            .original => strings.string(action.binding(devices).string) orelse "",
            .custom => |index| devices.mod_actions.?.entries[index].labelOf(),
        };
    }

    fn generation(action: RowAction, devices: *const input.Devices) u64 {
        return switch (action) {
            .original => 0,
            .custom => |index| if (devices.mod_actions.?.entries[index].owner != null) devices.mod_actions.?.entries[index].generation else 0,
        };
    }
};

fn actionAt(devices: *const input.Devices, row: usize) ?RowAction {
    if (row < controls.list.len) return .{ .original = controls.list[row] orelse return null };
    const registry = devices.mod_actions orelse return null;
    if (row == controls.list.len) return null;
    return .{ .custom = registry.liveIndex(row - controls.list.len - 1) orelse return null };
}

fn conflictAt(devices: *const input.Devices, except: RowAction, control: interface.BindingControl) ?RowAction {
    const excluded: interface.BindingAction = switch (except) {
        .original => |original| .{ .original = original },
        .custom => |index| .{ .custom = index },
    };
    return switch (interface.bindingConflict(devices, excluded, control) orelse return null) {
        .original => |original| .{ .original = original },
        .custom => |index| .{ .custom = index },
    };
}

/// The tab's state, which the game keeps in globals and on `controls_screen`'s stack.
pub const Controls = struct {
    const cancel_seconds = 3;
    const cancel_ms = cancel_seconds * std.time.ms_per_s;

    /// The input settings and the bindings as the screen opened (`0x0042BA7F` on), which CANCEL
    /// CHANGES puts back.
    kept: struct { settings: input.Settings, bindings: input.Bindings } = .{ .settings = .{}, .bindings = input.defaultBindings(.joystick) },
    /// The controllers and the check boxes, as the page shows them.
    shown: ui.page_screen.PageScreen = .{},
    showing_bindings: bool = false,
    cancel_hold: ?struct { started_ms: u64, session: u32 } = null,
    /// The list: the 80 rows of `controls_list`, 12 shown from the first (`0x00520234`) at full
    /// size.
    focused: ?usize = null,
    list: ui.list.Held = skin.list(controls.list.len, rows, 0),
    /// Whether the press that chose a row is still down.
    held: bool = false,
    /// The row waiting for a key or a button (`0x0051D528`).
    waiting: ?Waiting = null,
    /// Whether a binding has changed since the screen opened or its changes were cancelled, which
    /// Escape asks about (`0x0042C211`, `0x0042C378`).
    changed: bool = false,
    /// The question a key or a button another action holds asks, while it is up.
    conflict: ?Conflict = null,
    /// The joystick buttons a waiting row doesn't take: those down as the wait began or taken since,
    /// each until it comes up (`freshButton`).
    stale: Buttons = .empty,
    /// The arrow under the pointer, lit (`0x0051DA04`).
    arrow: ?Arrow = null,
    kept_mod: [input.actions.max_actions]?Binding = @splat(null),
    kept_generations: [input.actions.max_actions]u64 = @splat(0),

    /// `controls_screen`'s start (`0x0042BA75` on): the bindings read again from `starlancer.ini`,
    /// kept for CANCEL CHANGES, and the list at its top.
    pub fn enter(tab: *Controls, context: Context) void {
        const devices = context.devices;
        interface.loadKeyConfig(devices, context.settings_file.profile);
        tab.* = .{
            .kept = .{ .settings = devices.settings, .bindings = devices.bindings },
            .list = skin.list(controls.list.len, rows, context.ticks),
        };
        if (devices.mod_actions) |registry| {
            tab.list.rows.count = registry.rowCount();
            for (registry.entries[0..registry.count], 0..) |entry, index| {
                tab.kept_mod[index] = entry.binding;
                tab.kept_generations[index] = entry.generation;
            }
        }
        var kept: Kept = .{ .devices = devices };
        tab.shown.open(menus.pageOf(.controls), kept.store(), context.ticks);
    }

    /// Whether the conflict's question holds the frame: the question answered, YES gives the
    /// waiting row what it took, from the action that held it, and NO puts its old binding back,
    /// the row waiting on (`0x0042C1F2`, `0x0042C284`, `0x0042C34D` on).
    ///
    /// **Fix:** after a row takes a joystick button, the game runs a loop of its own until the
    /// button comes up (`0x0042C380` to `0x0042C3B8`), which reads no key and no click. A button
    /// that stays down, such as a switch on the stick's base, holds the screen for good.
    /// OpenReliant has no such loop: a button taken isn't taken again until it has come up
    /// (`freshButton`), so the screen goes on.
    pub fn busy(tab: *Controls, context: Context, escaped: bool) bool {
        const devices = context.devices;
        tab.refresh(devices);
        if (tab.conflict) |*asking| {
            const panel = if (tab.showing_bindings) devices.navigation.panel else null;
            const focus = if (context.selection != null) devices.navigation.native() else null;
            const answer = (if (panel) |p|
                p.question("conflict", "Reassign control?", context.text.words(.{ .string = asking.holder.binding(devices).string }))
            else
                asking.question.respond(context.pointer, escaped, focus)) orelse return true;
            const conflict = asking.*;
            tab.conflict = null;
            const waiting = tab.waiting orelse return true;
            const binding = waiting.action.mutable(devices);
            if (!answer) {
                binding.* = waiting.old;
                return true;
            }
            const holder = conflict.holder.mutable(devices);
            switch (conflict.taken) {
                .key => |key| {
                    binding.key = controls.keys[key.index].code;
                    binding.modifier = key.modifier;
                    holder.key = 0;
                    holder.modifier = .none;
                },
                .button => |button| {
                    binding.button = button;
                    holder.button = null;
                },
            }
            tab.changed = true;
            return true;
        }
        return false;
    }

    /// The lowest joystick button pressed since the row began to wait, which then counts as taken
    /// until it comes up. A button down as the wait began doesn't count until it has come up
    /// (`stale`).
    fn freshButton(tab: *Controls, joystick: input.Joystick) ?u8 {
        var fresh: ?u8 = null;
        for (0..joystick.buttons) |number| {
            if (!joystick.down(@intCast(number))) {
                tab.stale.unset(number);
            } else if (fresh == null and !tab.stale.isSet(number)) {
                fresh = @intCast(number);
            }
        }
        if (fresh) |button| tab.stale.set(button);
        return fresh;
    }

    pub fn presentMenu(tab: *Controls, context: Context, p: *@import("../../../input/menu.zig").Panel) Allocator.Error!void {
        var kept: Kept = .{ .devices = context.devices };
        tab.shown.presentMenu(p, kept.store(), context.text);
        try kept.flush(context.settings_file);
    }

    // A short press binds Back on release. Only a continuous hold on the same
    // pad cancels. Never treat a disconnect or loss of focus as a release.
    pub fn capture(tab: *Controls, context: Context, panel: ?*input.menu.Panel) void {
        const devices = context.devices;
        const nav = &devices.navigation;
        var progress: f32 = 0;
        defer {
            if (panel) |p| {
                p.hold_seconds = cancel_seconds;
                p.progress = progress;
            } else {
                nav.hint = .{ .label = "Cancel", .hold_seconds = cancel_seconds, .progress = progress };
            }
        }
        if (devices.keyboard.down[input.scan.escape] or (panel != null and panel.?.back) or (nav.owner == .mouse and nav.action == .back)) {
            tab.endWait(devices);
            return;
        }
        if (nav.context == .suspended or (tab.cancel_hold != null and tab.cancel_hold.?.session != nav.session)) {
            tab.endWait(devices);
            return;
        }
        if (tab.held) {
            if (nav.pad) |pad| if (pad.buttons != 0) return;
            for (devices.keyboard.down) |down| if (down) return;
            for (devices.joystick.state.buttons) |down| if (down != 0) return;
            tab.held = false;
            tab.stale = .empty;
        }
        const back = input.navigation.position(nav.config, .back);
        const down = if (nav.pad) |pad| pad.buttons & input.navigation.mask(back) != 0 else false;
        if (down and tab.cancel_hold == null) tab.cancel_hold = .{ .started_ms = nav.now_ms, .session = nav.session };
        if (tab.cancel_hold) |hold| {
            const elapsed = nav.now_ms -| hold.started_ms;
            if (elapsed >= cancel_ms) {
                progress = 1;
                tab.endWait(devices);
                return;
            }
            if (down) {
                progress = @as(f32, @floatFromInt(elapsed)) / cancel_ms;
                return;
            }
            tab.cancel_hold = null;
            tab.assignButton(devices, @backingInt(back));
        } else tab.wait(context);
        const bound = (tab.waiting orelse return).action.binding(devices);
        if (tab.conflict == null and (bound.key != 0 or bound.button != null)) tab.finishCapture(devices);
    }

    /// Capture owns the face buttons and shoulders until it finishes.
    pub fn listBindings(tab: *Controls, context: Context, p: *input.menu.Panel) void {
        const devices = context.devices;
        tab.refresh(devices);
        if (tab.conflict != null) {
            _ = tab.busy(context, false);
            if (tab.conflict == null) tab.finishCapture(devices);
            return;
        }
        if (tab.waiting) |waiting| {
            p.begin("capture", "Set control", "Press a key or button. Escape cancels.");
            _ = p.row("waiting", waiting.action.binding(devices).name, "Waiting", "Press a key or button. Escape cancels.", .capture);
            tab.capture(context, p);
            return;
        }
        p.begin("bindings", "Set Controls", "Choose an action to bind a key or gamepad button");
        for (0..tab.list.rows.count) |i| {
            const action = actionAt(devices, i) orelse continue;
            const binding = action.binding(devices);
            const name = switch (action) {
                .original => |a| @tagName(a),
                .custom => |idx| devices.mod_actions.?.entries[idx].nameOf(),
            };
            const label = switch (action) {
                .original => context.text.words(.{ .string = binding.string }),
                .custom => |idx| devices.mod_actions.?.entries[idx].labelOf(),
            };
            const mapping = input.prompts.mapping(devices, binding.*);
            const resolved = if (devices.navigation.owner == .pad) mapping.pad orelse mapping.key else mapping.key;
            if (p.row(name, if (label.len == 0) name else label, resolved.text(), "Select to assign a button or key", .binding)) {
                tab.list.rows.first = 0;
                tab.begin(@intCast(i), devices);
                tab.held = true;
            }
        }
        if (p.button("back", "Back", "Return to controls") or p.back) tab.showing_bindings = false;
    }

    pub fn finishCapture(tab: *Controls, devices: *input.Devices) void {
        const waiting = tab.waiting orelse return;
        const binding = waiting.action.mutable(devices);
        if (binding.key == 0) {
            binding.key = waiting.old.key;
            binding.modifier = waiting.old.modifier;
        }
        if (binding.button == null) binding.button = waiting.old.button;
        tab.waiting = null;
        tab.held = false;
    }

    pub fn hasBinding(devices: *const input.Devices, at: usize) bool {
        return actionAt(devices, at) != null;
    }

    pub fn selectBinding(tab: *Controls, context: Context, at: usize, bind: bool) void {
        const placed: Placed = .in(context.window);
        tab.list = tab.list.showing(placed.list.shown());
        tab.list.rows.reveal(@intCast(at));
        tab.focused = at;
        tab.arrow = null;
        tab.shown.lit = null;
        tab.shown.focused = null;
        if (bind) {
            tab.begin(@intCast(at - tab.list.rows.first), context.devices);
            tab.held = true;
        }
    }

    /// Whether a press that began on the tab is still down.
    pub fn holdsPress(tab: *const Controls) bool {
        return tab.shown.held or tab.held;
    }

    /// A pass of the tab (`0x0042BBAD` on, `0x0042BFB8`), with `down` whether the pointer's press
    /// is the tab's to take. The keys and the wheel scroll the list. A check box that can be
    /// changed changes, and a controller that can be chosen steers, each written at once. An
    /// arrow under the pointer lights, and pressed, scrolls the list a row, and again each
    /// `scroll_ticks` while it is held. A press on a row begins its wait (`begin`), and one on
    /// nothing ends the wait. Then the waiting row takes what is pressed (`wait`).
    pub fn pass(tab: *Controls, context: Context, down: bool) Allocator.Error!void {
        const devices = context.devices;
        tab.refresh(devices);
        const placed: Placed = .in(context.window);
        tab.list = tab.list.showing(placed.list.shown());
        tab.focused = null;
        if (context.selection == null) tab.scrollKeys(context);
        var kept: Kept = .{ .devices = devices };
        _ = tab.shown.pass(.{ .selection = context.selection, .pointer = context.pointer.at, .down = down, .ticks = context.ticks, .typed = .none }, kept.store(), placing(context.text), &.{});
        try kept.flush(context.settings_file);
        tab.arrow = null;
        if (context.selection != null) return;
        var pressed = down;
        if (pressed and tab.held) pressed = false else tab.held = false;
        if (placed.list.itemAt(tab.list.rows.end() - tab.list.rows.first, placed.solved.point(context.pointer.at))) |item| switch (item) {
            .arrow => |arrow| if (pressed) tab.list.scrollHeld(arrow, context.ticks) else {
                tab.arrow = arrow;
            },
            .row => |row| if (pressed) {
                tab.held = true;
                tab.begin(row, devices);
            },
        } else if (pressed and !tab.shown.held) tab.endWait(devices);
        tab.wait(context);
    }

    /// A press on the row shown `row`th (`0x0042BD3C` on): the waiting row's old binding goes back
    /// where it took nothing, and an action's row clears its binding and waits in its place, where
    /// a divider leaves the waiting row waiting.
    fn begin(tab: *Controls, row: u8, devices: *input.Devices) void {
        tab.restore(devices);
        tab.cancel_hold = null;
        const action = actionAt(devices, tab.list.rows.first + row) orelse return;
        const binding = action.mutable(devices);
        tab.waiting = .{ .action = action, .old = binding.*, .generation = action.generation(devices) };
        tab.stale = .empty;
        for (0..devices.joystick.buttons) |number| tab.stale.setValue(number, devices.joystick.down(@intCast(number)));
        binding.key = 0;
        binding.button = null;
        binding.modifier = .none;
    }

    /// The mouse's wheel scrolls the list as it turns, and Up and Down, held, as its arrows do
    /// (`ui.list.Held.scrollBy`), while no row waits, which then binds them.
    fn scrollKeys(tab: *Controls, context: Context) void {
        if (tab.waiting == null) {
            tab.list.scrollBy(context.pointer.wheel, canvas_module.heldArrow(&context.devices.keyboard), context.ticks);
        } else tab.list.rows.wheel(context.pointer.wheel);
    }

    /// Ends the wait, as a click on nothing does (`0x0042BFDE`), the waiting row's old binding back
    /// where it has taken nothing.
    pub fn endWait(tab: *Controls, devices: *input.Devices) void {
        tab.restore(devices);
        tab.cancel_hold = null;
        tab.held = false;
        tab.waiting = null;
    }

    /// The waiting row's old binding back, where it has taken nothing: no key, button or modifier
    /// (`0x0042BD3C`).
    fn restore(tab: *Controls, devices: *input.Devices) void {
        tab.refresh(devices);
        const waiting = tab.waiting orelse return;
        const binding = waiting.action.mutable(devices);
        if (binding.key == 0 and binding.button == null and binding.modifier == .none) binding.* = waiting.old;
    }

    /// A frame's wait, while a row waits (`0x0042C072` on): the first of `controls.keys` pressed
    /// alone, with Shift or with Ctrl, then the lowest joystick button pressed. Either is taken,
    /// and the row waits on, a later key in place of the first; one another action holds asks first
    /// (`Conflict`).
    ///
    /// **Fix:** the game takes the lowest button that is down (`0x0042C317` to `0x0042C344`), so a
    /// button that was down before the click on the row, such as a switch that stays on, is taken
    /// at once, before any key. OpenReliant takes only a button pressed since the row began to wait
    /// (`freshButton`). A switch that stays on is bound by turning it off and on again.
    ///
    /// **Fix:** the game leaves out the action at the key's place in `key_names` as it looks for
    /// the key's holder (`0x0042C119`), so pressing again the key a row has just taken asks whether
    /// to take it from the row itself, and YES leaves the row without it. OpenReliant leaves out the
    /// waiting row's action.
    ///
    /// **Fix:** a key taken without a question counts as a change, which Escape asks about, as a
    /// button and a key taken from another action do.
    pub fn wait(tab: *Controls, context: Context) void {
        tab.refresh(context.devices);
        const waiting = tab.waiting orelse return;
        const devices = context.devices;
        const binding = waiting.action.mutable(devices);
        keys: for (controls.keys, 0..) |key, index| {
            for (taken_modifiers) |modifier| {
                if (!devices.keyboard.pressed(key.code, modifier, true)) continue;
                if (conflictAt(devices, waiting.action, .{ .key = .{ .code = key.code, .modifier = modifier } })) |holder| {
                    tab.conflict = .{ .taken = .{ .key = .{ .index = @intCast(index), .modifier = modifier } }, .holder = holder, .generation = holder.generation(devices) };
                    return;
                }
                binding.key = key.code;
                binding.modifier = modifier;
                tab.changed = true;
                break :keys;
            }
        }
        const joystick = &devices.joystick;
        if (joystick.device == null) return;
        const button = tab.freshButton(joystick.*) orelse return;
        tab.assignButton(devices, button);
    }

    fn assignButton(tab: *Controls, devices: *input.Devices, button: u8) void {
        const waiting = tab.waiting orelse return;
        const binding = waiting.action.mutable(devices);
        if (conflictAt(devices, waiting.action, .{ .button = button })) |holder| {
            tab.conflict = .{ .taken = .{ .button = button }, .holder = holder, .generation = holder.generation(devices) };
            return;
        }
        binding.button = button;
        tab.changed = true;
    }

    /// CANCEL CHANGES (`0x0042BC9C`): the settings and the bindings as the screen opened.
    pub fn cancel(tab: *Controls, devices: *input.Devices) void {
        devices.settings = tab.kept.settings;
        devices.bindings = tab.kept.bindings;
        if (devices.mod_actions) |registry| for (registry.entries[0..registry.count], 0..) |*entry, index| {
            if (entry.owner != null and entry.generation == tab.kept_generations[index]) {
                if (tab.kept_mod[index]) |binding| entry.binding = binding;
            }
        };
        tab.changed = false;
    }

    /// A reload can remove actions while the tab is open. Cancel a stale wait before using it.
    pub fn refresh(tab: *Controls, devices: *const input.Devices) void {
        if (devices.mod_actions) |registry| {
            tab.list.rows.count = registry.rowCount();
            tab.list.rows.first = @min(tab.list.rows.first, tab.list.rows.count -| tab.list.rows.shown);
            if (tab.conflict) |conflict| {
                if (conflict.holder.generation(devices) != conflict.generation) tab.conflict = null;
            }
            if (tab.waiting) |waiting| {
                if (waiting.action.generation(devices) != waiting.generation) {
                    tab.waiting = null;
                    tab.conflict = null;
                }
            }
        }
    }

    /// RESET DEFAULTS (`0x0042BE6A`): the defaults, written at once.
    pub fn reset(_: *Controls, devices: *input.Devices, settings_file: *profile.File) Allocator.Error!void {
        interface.keyConfigDefaults(devices);
        interface.loadModBindings(devices, .empty);
        try interface.saveKeyConfig(devices, settings_file);
    }

    /// Escape's question answered NO: the settings and the bindings read again from the file
    /// (`0x0042C4C8`).
    pub fn reload(_: *Controls, devices: *input.Devices, settings_file: profile.Profile) void {
        interface.loadKeyConfig(devices, settings_file);
    }

    /// As the screen is left: the settings and the bindings written (`save_key_config`,
    /// `0x0042C4CD`, `0x0042C517`, `0x0042C537`), where they are not what the file gives already.
    ///
    /// **Fix:** the game writes them all as its controls screen is left, and OpenReliant's one
    /// screen is left from any tab, so that a visit to another wrote the defaults of the controller
    /// attached, or of none, as though they had been chosen.
    pub fn save(_: *Controls, devices: *const input.Devices, settings_file: *profile.File) Allocator.Error!void {
        try interface.saveModBindings(devices, settings_file);
        var filed: input.Devices = .{ .joystick = devices.joystick };
        interface.loadKeyConfig(&filed, settings_file.profile);
        if (std.meta.eql(filed.settings, devices.settings) and std.meta.eql(filed.bindings, devices.bindings)) return;
        try interface.saveKeyConfig(devices, settings_file);
    }

    /// `controls_screen_draw`'s part (`0x0042CD30`): the panes with their headings, the list's
    /// rows and its arrows, the one under the pointer lit, drawn at the template's share; the
    /// controllers and the check boxes with their labels, each dimmed where it can't be used; and
    /// the conflict's question where it is up.
    pub fn draw(given: Controls, canvas: Canvas, art: *hud.Art, dialog_art: *hud.Art, devices: *const input.Devices) canvas_module.Error!void {
        var tab = given;
        tab.refresh(devices);
        const placed: Placed = .in(canvas.window);
        tab.list = tab.list.showing(placed.list.shown());
        const source = canvas.strings.source();
        const inside = (skin.Painter{ .canvas = canvas.drawnAt(placed.solved.share), .art = art }).surface();
        for (placed.headings()) |heading| try heading.paint(inside, source, false);
        const listed: Listed = .{ .tab = &tab, .devices = devices, .strings = canvas.strings };
        try placed.list.paint(inside, tab.list, .{ .context = &listed, .row = Listed.row }, tab.arrow);
        const surface = (skin.Painter{ .canvas = canvas, .art = art }).surface();
        try primary_controller.paint(surface, source, false);
        try tab.shown.paint(surface, placing(source));
        var name_buffer: [96]u8 = undefined;
        const label = source.words(.{ .string = Controller.joystick.string() });
        const named = joystickLabel(&name_buffer, &devices.joystick, canvas.strings, canvas.fonts.small);
        if (named.len > label.len) try surface.text(.small, .{ Controller.label_x + surface.textWidth(.small, label), Controller.joystick.y() }, named[label.len..], .plain, .left);
        if (tab.conflict) |conflict| {
            var buffer: [256]u8 = undefined;
            var asked = conflict.question;
            asked.message = .{ .words = question(&buffer, conflict, canvas.strings, devices) };
            try asked.draw(canvas, dialog_art);
        }
    }

    /// The list's rows as the toolkit draws them (`0x0042D171` on): a divider, or an action's name
    /// and its binding, white while the row waits, and ! NOT ASSIGNED ! in yellow for an action
    /// bound to nothing, but the waiting one's.
    ///
    /// **Improvement:** a row waiting with nothing taken shows PRESS, where the game leaves it
    /// blank.
    const Listed = struct {
        tab: *const Controls,
        devices: *const input.Devices,
        strings: *const language.Language,

        fn row(context: *const anyopaque, at: usize, name: *[ui.bindings.name_room]u8, bound: *[ui.bindings.bound_room]u8) ui.bindings.Row {
            const listed: *const Listed = @ptrCast(@alignCast(context));
            const devices = listed.devices;
            const source = listed.strings.source();
            const action = actionAt(devices, at) orelse return .divider;
            const waiting = if (listed.tab.waiting) |waits| std.meta.eql(waits.action, action) else false;
            const binding = action.binding(devices).*;
            const written = bindingText(bound, binding, listed.strings, devices);
            return .{ .entry = .{
                .name = switch (action) {
                    .original => source.words(.{ .string = binding.string }),
                    .custom => language.encode(name, action.label(devices, listed.strings)),
                },
                .focused = listed.tab.focused == at,
                .bound = if (written.len != 0) written else source.words(.{ .string = if (waiting) input.press_string else not_assigned }),
                .state = if (waiting) .waiting else if (written.len != 0) .bound else .unbound,
            } };
        }
    };
};

/// JOYSTICK's label, followed by the joystick's name where there is one, in capitals, cut short
/// with "..." where it would reach the check boxes.
///
/// **Improvement:** the game writes JOYSTICK alone.
fn joystickLabel(buffer: []u8, joystick: *const input.Joystick, strings: *const language.Language, font: *hud.Opened) []const u8 {
    const label = strings.string(Controller.joystick.string()) orelse "";
    if (joystick.device == null) return label;
    var name_buffer: [64]u8 = undefined;
    const name = capitals(&name_buffer, joystick.name);
    if (name.len == 0) return label;
    var kept = name.len;
    while (true) : (kept -= 1) {
        const cut = if (kept < name.len) "..." else "";
        const shown = std.mem.print(buffer, "{s} ({s}{s})", .{ label, name[0..kept], cut }) catch return label;
        if (kept == 0 or font.textWidth(shown) <= Controller.room) return shown;
    }
}

/// `text`, UTF-8, in capitals, in the game's code page (`language.encode`), as much of it as
/// `buffer` holds; empty where it isn't UTF-8.
fn capitals(buffer: []u8, text: []const u8) []const u8 {
    const encoded = language.encode(buffer, text);
    for (encoded) |*character| character.* = std.ascii.toUpper(character.*);
    return encoded;
}

/// A mapped pad has a stable position and a family-specific legend. Keep
/// the original numbered button for raw joysticks and the original UI.
fn writeButton(writer: *std.Io.Writer, devices: *const input.Devices, strings: *const language.Language, button: u8) void {
    const nav = &devices.navigation;
    if (nav.config.enabled and devices.joystick.kind == .gamepad and button < input.JoystickState.max_buttons) {
        if (nav.pad) |pad| {
            writer.writeAll(input.prompts.buttonLabel(nav.config.family orelse pad.family, @fromBackingInt(@intCast(button)))) catch {};
            return;
        }
    }
    writer.print("{f}", .{input.ButtonName{ .strings = strings, .button = button }}) catch {};
}

/// A binding as the list writes it (`0x0042D214` on): SHIFT + K, CONTROL + K or K, the key by its
/// name in `names`, then AND JOY n for a button, n as the file numbers it; empty for none. Alt
/// isn't written. A binding without a key has no name, as the loaders leave it none
/// (`0x0042CA2B`).
fn bindingText(buffer: []u8, binding: Binding, strings: *const language.Language, devices: *const input.Devices) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    const name = devices.key_names.ofBound(binding.key);
    const modifier: ?u32 = switch (binding.modifier) {
        .shift => shift_string,
        .control => control_string,
        else => null,
    };
    if (modifier) |id| {
        writer.print("{s} + {s}", .{ strings.string(id) orelse "", name }) catch {};
    } else {
        writer.writeAll(name) catch {};
    }
    if (binding.button) |button| {
        if (writer.end != 0) writer.writeAll(strings.string(and_string) orelse if (devices.navigation.config.enabled) " / " else "") catch {};
        writeButton(&writer, devices, strings, button);
    }
    return writer.buffered();
}

/// The conflict's question (`0x0042C143` on, `0x0042C3E0` on): what was taken, in quotes, the key
/// by its name in `key_names`, then This Key is already assigned to, the action that holds it, and
/// Redefine Anyway?, a line each.
fn question(buffer: []u8, conflict: Conflict, strings: *const language.Language, devices: *const input.Devices) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    switch (conflict.taken) {
        .key => |key| {
            const name = devices.key_names.of(controls.keys[key.index].code);
            const modifier: ?u32 = switch (key.modifier) {
                .shift => shift_string,
                .control => question_control_string,
                else => null,
            };
            if (modifier) |id| {
                writer.print("\"{s} + {s}\"", .{ strings.string(id) orelse "", name }) catch {};
            } else {
                writer.print("\"{s}\"", .{name}) catch {};
            }
        },
        .button => |button| {
            writer.writeByte('"') catch {};
            writeButton(&writer, devices, strings, button);
            writer.writeByte('"') catch {};
        },
    }
    const holder = conflict.holder.label(devices, strings);
    writer.print("\n{s} {s}\n{s}", .{ strings.string(assigned_string) orelse "", holder, strings.string(anyway_string) orelse "" }) catch {};
    return writer.buffered();
}

/// What the tests run the tab with.
const Fixture = struct {
    devices: input.Devices = .{},
    arena: std.heap.ArenaAllocator,
    file: profile.File,
    tab: Controls = .{},
    ticks: u32 = 100,

    fn init() Fixture {
        return .{ .arena = .init(std.testing.allocator), .file = undefined };
    }

    fn deinit(fixture: *Fixture) void {
        fixture.arena.deinit();
    }

    fn context(fixture: *Fixture, pointer: canvas_module.Pointer) Context {
        return .{ .pointer = pointer, .devices = &fixture.devices, .settings_file = &fixture.file, .ticks = fixture.ticks };
    }

    fn enter(fixture: *Fixture) void {
        fixture.file = .{ .arena = fixture.arena.allocator(), .profile = .empty };
        fixture.tab.enter(fixture.context(.{}));
    }

    /// A press at `at`, held for a pass.
    fn hold(fixture: *Fixture, at: [2]i32) !void {
        try fixture.tab.pass(fixture.context(.{ .at = at, .down = true }), true);
    }

    /// A press at `at` and its letting go.
    fn click(fixture: *Fixture, at: [2]i32) !void {
        try fixture.hold(at);
        try fixture.tab.pass(fixture.context(.{ .at = at }), false);
    }

    /// Presses `code` with `modifier`'s key held, and runs the wait.
    fn press(fixture: *Fixture, code: u8, modifier: Modifier) void {
        const keyboard = &fixture.devices.keyboard;
        keyboard.down = @splat(false);
        keyboard.read();
        keyboard.down[code] = true;
        switch (modifier) {
            .shift => keyboard.down[input.scan.left_shift] = true,
            .control => keyboard.down[input.scan.left_control] = true,
            else => {},
        }
        fixture.tab.wait(fixture.context(.{}));
    }
};

test "a row waits for a key, and a click on nothing ends the wait" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const devices = &fixture.devices;
    // The first row is COCKPIT CAMERA's: a click clears its binding and waits.
    try fixture.click(.{ 100, 143 });
    try std.testing.expectEqual(.cockpit_camera, fixture.tab.waiting.?.action.original);
    try std.testing.expectEqual(0, devices.bindings.get(.cockpit_camera).key);
    // A click on nothing with nothing taken puts the old binding back.
    fixture.tab.endWait(devices);
    try std.testing.expectEqual(null, fixture.tab.waiting);
    try std.testing.expectEqual(controls.binding(.cockpit_camera).key, devices.bindings.get(.cockpit_camera).key);
    // A key no other action holds is taken, Shift with it, and the row waits on.
    fixture.tab.begin(0, &fixture.devices);
    const k = @backingInt(input.Key.k);
    const cloak = controls.binding(.cloak_ship);
    try std.testing.expectEqual(k, cloak.key);
    fixture.press(k, .shift);
    try std.testing.expectEqual(k, devices.bindings.get(.cockpit_camera).key);
    try std.testing.expectEqual(Modifier.shift, devices.bindings.get(.cockpit_camera).modifier);
    try std.testing.expect(fixture.tab.changed and fixture.tab.conflict == null);
    try std.testing.expectEqual(.cockpit_camera, fixture.tab.waiting.?.action.original);
    // Pressed again, the row's own key asks nothing (a fix).
    fixture.press(k, .shift);
    try std.testing.expectEqual(null, fixture.tab.conflict);
    // A click on nothing ends the wait, keeping what was taken.
    fixture.tab.endWait(devices);
    try std.testing.expectEqual(k, devices.bindings.get(.cockpit_camera).key);
}

test "a mod row rebinds through original conflicts and cancel restores its binding" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    var registry: input.actions.Registry = .{};
    var owner: u8 = 0;
    const index = try registry.add(&owner, "a:pulse", "Pulse", .{ .name = "", .string = 0, .key = 0, .modifier = .none, .button = null });
    fixture.devices.mod_actions = &registry;
    fixture.enter();
    fixture.tab.list.rows.first = fixture.tab.list.rows.count - rows;
    fixture.tab.begin(rows - 1, &fixture.devices);
    try std.testing.expectEqual(index, fixture.tab.waiting.?.action.custom);
    fixture.press(@backingInt(input.Key.k), .none);
    try std.testing.expectEqual(.cloak_ship, fixture.tab.conflict.?.holder.original);
    _ = fixture.tab.busy(fixture.context(.{ .at = .{ 295, 275 }, .down = true }), false);
    _ = fixture.tab.busy(fixture.context(.{ .at = .{ 295, 275 } }), false);
    try std.testing.expectEqual(@backingInt(input.Key.k), registry.entries[index].binding.key);
    try std.testing.expectEqual(0, fixture.devices.bindings.get(.cloak_ship).key);
    fixture.press(@backingInt(input.Key.k), .shift);
    try std.testing.expectEqual(Modifier.shift, registry.entries[index].binding.modifier);
    try fixture.tab.save(&fixture.devices, &fixture.file);
    try std.testing.expect(fixture.file.profile.value(interface.mod_key_section, "a:pulse") != null);
    fixture.tab.cancel(&fixture.devices);
    try std.testing.expectEqual(0, registry.entries[index].binding.key);
    try fixture.tab.reset(&fixture.devices, &fixture.file);
    try std.testing.expectEqual(0, registry.entries[index].binding.key);
    registry.removeOwner(&owner);
    fixture.tab.refresh(&fixture.devices);
    try std.testing.expectEqual(controls.list.len, fixture.tab.list.rows.count);
}

test "reused mod action slots cannot receive stale conflicts or cancelled bindings" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    var registry: input.actions.Registry = .{};
    var owner: u8 = 0;
    const empty: Binding = .{ .name = "", .string = 0, .key = 0, .modifier = .none, .button = null };
    const index = try registry.add(&owner, "a:old", "Old", empty);
    fixture.devices.mod_actions = &registry;
    fixture.enter();
    fixture.tab.waiting = .{ .action = .{ .original = .cockpit_camera }, .old = fixture.devices.bindings.get(.cockpit_camera) };
    fixture.tab.conflict = .{ .holder = .{ .custom = index }, .generation = registry.entries[index].generation, .taken = .{ .button = 3 } };
    registry.removeOwner(&owner);
    var replacement = empty;
    replacement.key = @backingInt(input.Key.f12);
    try std.testing.expectEqual(index, try registry.add(&owner, "a:new", "New", replacement));
    fixture.tab.refresh(&fixture.devices);
    try std.testing.expectEqual(null, fixture.tab.conflict);
    fixture.tab.cancel(&fixture.devices);
    try std.testing.expectEqual(replacement.key, registry.entries[index].binding.key);
    fixture.tab.waiting = .{ .action = .{ .custom = index }, .old = replacement, .generation = registry.entries[index].generation };
    registry.removeOwner(&owner);
    _ = try registry.add(&owner, "a:new", "New again", empty);
    fixture.tab.refresh(&fixture.devices);
    try std.testing.expectEqual(null, fixture.tab.waiting);
}

test "a key another action holds asks, and YES takes it from that action" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const devices = &fixture.devices;
    fixture.tab.begin(0, &fixture.devices);
    const k = @backingInt(input.Key.k);
    fixture.press(k, .none);
    const conflict = fixture.tab.conflict.?;
    try std.testing.expectEqual(.cloak_ship, conflict.holder.original);
    // Its words: the key, whose action holds it, and the question.
    const strings: language.Language = .{ .strings = &.{} };
    var buffer: [128]u8 = undefined;
    try std.testing.expectEqualStrings("\"K\"\n \n", question(&buffer, conflict, &strings, devices));
    // The question takes the frames until it is answered: NO puts the old binding back.
    try std.testing.expect(fixture.tab.busy(fixture.context(.{ .at = .{ 340, 275 }, .down = true }), false));
    try std.testing.expect(fixture.tab.busy(fixture.context(.{ .at = .{ 340, 275 } }), false));
    try std.testing.expectEqual(null, fixture.tab.conflict);
    try std.testing.expectEqual(controls.binding(.cockpit_camera).key, devices.bindings.get(.cockpit_camera).key);
    try std.testing.expectEqual(k, devices.bindings.get(.cloak_ship).key);
    try std.testing.expect(!fixture.tab.busy(fixture.context(.{}), false));
    // YES takes the key from CLOAK SHIP, which is left with none.
    fixture.press(k, .none);
    _ = fixture.tab.busy(fixture.context(.{ .at = .{ 295, 275 }, .down = true }), false);
    _ = fixture.tab.busy(fixture.context(.{ .at = .{ 295, 275 } }), false);
    try std.testing.expectEqual(k, devices.bindings.get(.cockpit_camera).key);
    try std.testing.expectEqual(0, devices.bindings.get(.cloak_ship).key);
    try std.testing.expect(fixture.tab.changed);
    // CANCEL CHANGES puts both back.
    fixture.tab.cancel(devices);
    try std.testing.expectEqual(k, devices.bindings.get(.cloak_ship).key);
    try std.testing.expect(!fixture.tab.changed);
}

test "a joystick button is taken as it is pressed, and held, holds nothing" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const devices = &fixture.devices;
    var stick = input.testing.stick();
    devices.joystick.open(stick.device(), input.default_dead_zone);
    const buttons = &devices.joystick.state.buttons;
    const row = for (controls.list, 0..) |entry, at| {
        if (entry == .countermeasures) break at;
    } else unreachable;
    fixture.tab.list.rows.first = @intCast(row);
    // Button 8 is down before the click on COUNTERMEASURES' row, as a switch that stays on is: the
    // row doesn't take it, and takes a key.
    buttons[8] = input.JoystickState.pressed;
    fixture.tab.begin(0, &fixture.devices);
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(null, devices.bindings.get(.countermeasures).button);
    try std.testing.expect(!fixture.tab.busy(fixture.context(.{}), false));
    const free: u8 = for (controls.keys) |key| {
        for (devices.bindings.values) |binding| {
            if (binding.key == key.code) break;
        } else break @intCast(key.code);
    } else unreachable;
    fixture.press(free, .none);
    try std.testing.expectEqual(free, devices.bindings.get(.countermeasures).key);
    try std.testing.expectEqual(null, devices.bindings.get(.countermeasures).button);
    // Button 6, pressed, is taken, which no action holds. Held, it holds nothing: the screen goes
    // on, and the row doesn't take it again.
    buttons[6] = input.JoystickState.pressed;
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(6, devices.bindings.get(.countermeasures).button.?);
    try std.testing.expect(!fixture.tab.busy(fixture.context(.{}), false));
    devices.bindings.getPtr(.countermeasures).button = null;
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(null, devices.bindings.get(.countermeasures).button);
    // Button 8, up and down again, is taken.
    buttons[8] = 0;
    fixture.tab.wait(fixture.context(.{}));
    buttons[8] = input.JoystickState.pressed;
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(8, devices.bindings.get(.countermeasures).button.?);
    // FIRE LASERS' button 0 asks first. NO, with the button still down, doesn't ask again.
    buttons[0] = input.JoystickState.pressed;
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(.fire_lasers, fixture.tab.conflict.?.holder.original);
    try std.testing.expect(fixture.tab.busy(fixture.context(.{ .at = .{ 340, 275 }, .down = true }), false));
    try std.testing.expect(fixture.tab.busy(fixture.context(.{ .at = .{ 340, 275 } }), false));
    try std.testing.expect(!fixture.tab.busy(fixture.context(.{}), false));
    fixture.tab.wait(fixture.context(.{}));
    try std.testing.expectEqual(null, fixture.tab.conflict);
    try std.testing.expectEqual(0, devices.bindings.get(.fire_lasers).button.?);
}

test "the check boxes and the controllers" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const devices = &fixture.devices;
    // Without a joystick the keyboard steers: HAT ENABLE can't change, INVERT PITCH can, and is
    // written at once.
    try std.testing.expectEqual(input.ControlMode.keyboard, devices.controlMode());
    const placed = placing(.english);
    try std.testing.expectEqual(Area{ .x = 345, .y = 373, .width = 16, .height = 16 }, fixture.tab.shown.lineOf(placed, page.find("hat_enable").?).?.besideAs(page_rows[page.find("hat_enable").?].box).area());
    try fixture.click(.{ 350, 380 });
    try std.testing.expect(devices.settings.hat_enabled);
    try fixture.click(.{ 350, 356 });
    try std.testing.expect(!devices.settings.joystick_invert);
    try std.testing.expectEqualStrings("0", fixture.file.profile.value("KeyConfig", "JoystickInvert").?);
    // JOYSTICK can't be chosen without one, and stays the choice; MOUSE can.
    try fixture.click(.{ 50, 356 });
    try std.testing.expectEqual(input.ControlMode.joystick, devices.settings.control_mode);
    try std.testing.expectEqual(input.ControlMode.keyboard, devices.controlMode());
    try std.testing.expectEqual(Area{ .x = 45, .y = 373, .width = 16, .height = 16 }, fixture.tab.shown.lineOf(placed, page.find("mouse").?).?.beside().area());
    try fixture.click(.{ 50, 380 });
    try std.testing.expectEqual(input.ControlMode.mouse, devices.controlMode());
    try std.testing.expect(fixture.tab.shown.valueOf(page.find("mouse").?).boolean and !fixture.tab.shown.valueOf(page.find("keyboard").?).boolean);
    try std.testing.expectEqualStrings("2", fixture.file.profile.value("KeyConfig", "Controller").?);
}

test "leaving writes the controls where they are not what the file gives" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const devices = &fixture.devices;
    // Unchanged, nothing is written, the defaults of no joystick among it.
    try fixture.tab.save(devices, &fixture.file);
    try std.testing.expectEqual(null, fixture.file.profile.value("KeyConfig", "Controller"));
    try std.testing.expectEqual(null, fixture.file.profile.value("JoyConfig", "FIRE LASERS"));
    // A binding changed, they are.
    devices.bindings.getPtr(.eject).key = 0x2D;
    try fixture.tab.save(devices, &fixture.file);
    try std.testing.expectEqualStrings("45", fixture.file.profile.value("KeyConfig", "EJECT").?);
}

test "the arrows scroll a row each 5 ticks while held" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    // The arrows lie over the first two rows, and win.
    const list = Placed.in(menus.smallest_window).list;
    try std.testing.expectEqual(ui.bindings.Item{ .arrow = .up }, list.itemAt(rows, .{ 380, 143 }).?);
    const down = list.arrows().area(.down).middle();
    fixture.ticks += 1;
    try fixture.hold(down);
    try std.testing.expectEqual(1, fixture.tab.list.rows.first);
    fixture.ticks += skin.settings.list.scroll_ticks;
    try fixture.hold(down);
    try std.testing.expectEqual(1, fixture.tab.list.rows.first);
    fixture.ticks += 1;
    try fixture.hold(down);
    try std.testing.expectEqual(2, fixture.tab.list.rows.first);
    // No further than the last row.
    fixture.tab.list.rows.first = controls.list.len - rows;
    fixture.ticks += 10;
    try fixture.hold(down);
    try std.testing.expectEqual(controls.list.len - rows, fixture.tab.list.rows.first);
    // A divider's row waits for nothing.
    const divider = for (controls.list, 0..) |entry, at| {
        if (entry == null) break at;
    } else unreachable;
    fixture.tab.list.rows.first = @intCast(divider);
    fixture.tab.begin(0, &fixture.devices);
    try std.testing.expectEqual(null, fixture.tab.waiting);
}

test "the list stands as the game has it, and a large window shows more rows" {
    const list = Placed.in(menus.smallest_window).list;
    try std.testing.expectEqual(rows, list.shown());
    // A row's name at (50, 139) and 15 apart, found 550 wide and 10 tall; the arrows at (374, 136).
    try std.testing.expectEqual(Area{ .x = 50, .y = 139 + 15, .width = 550, .height = 10 }, list.rowArea(1));
    try std.testing.expectEqual([2]i32{ 374, 136 }, list.arrows().corner(.up));
    const headings = Placed.in(menus.smallest_window).headings();
    try std.testing.expectEqual([2]i32{ 50, 117 }, headings[0].at);
    try std.testing.expectEqual([2]i32{ 405, 117 }, headings[1].at);
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    var context = fixture.context(.{});
    context.window = .{ 1920, 1080 };
    try fixture.tab.pass(context, false);
    try std.testing.expect(fixture.tab.list.rows.shown > rows);
    // A press on the last row shown there begins its wait.
    const large: Placed = .in(context.window);
    const last = large.solved.onDesign(large.list.rowArea(fixture.tab.list.rows.shown - 1)).middle();
    context.pointer = .{ .at = last, .down = true };
    try fixture.tab.pass(context, true);
    try std.testing.expectEqual(actionAt(&fixture.devices, fixture.tab.list.rows.shown - 1).?, fixture.tab.waiting.?.action);
}

test "Up, Down and the wheel scroll the list while no row waits" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    const keyboard = &fixture.devices.keyboard;
    keyboard.down[@backingInt(input.Key.down)] = true;
    fixture.ticks += 1;
    fixture.tab.scrollKeys(fixture.context(.{}));
    try std.testing.expectEqual(1, fixture.tab.list.rows.first);
    // A notch of the wheel down, three rows more.
    fixture.tab.scrollKeys(fixture.context(.{ .wheel = -1 }));
    try std.testing.expectEqual(4, fixture.tab.list.rows.first);
    // While a row waits, Down binds rather than scrolls.
    fixture.tab.begin(0, &fixture.devices);
    fixture.ticks += 10;
    fixture.tab.scrollKeys(fixture.context(.{}));
    try std.testing.expectEqual(4, fixture.tab.list.rows.first);
}

test joystickLabel {
    const gpa = std.testing.allocator;
    const fnt = @import("../../../../formats/fnt.zig");
    var font: hud.Opened = .open(try fnt.Font.parse(comptime fnt.testing.font(true)), null);
    defer font.deinit(gpa);
    font.widths = @splat(6);
    const string_list = @as([0x235 - 1][]const u8, @splat("")) ++ [_][]const u8{"JOYSTICK"};
    const strings: language.Language = .{ .strings = &string_list };
    var buffer: [96]u8 = undefined;
    var joystick: input.Joystick = .{};
    // Without a joystick, JOYSTICK alone.
    try std.testing.expectEqualStrings("JOYSTICK", joystickLabel(&buffer, &joystick, &strings, &font));
    var stick = input.testing.stick();
    joystick.open(stick.device(), input.default_dead_zone);
    joystick.name = "Logitech Extreme 3D Pro";
    try std.testing.expectEqualStrings("JOYSTICK (LOGITECH EXTREME 3D PRO)", joystickLabel(&buffer, &joystick, &strings, &font));
    // A name too long for the room is cut short.
    joystick.name = "Thrustmaster T.16000M FCS Hands On Throttle And Stick";
    const shown = joystickLabel(&buffer, &joystick, &strings, &font);
    try std.testing.expect(std.mem.endsWith(u8, shown, "...)"));
    try std.testing.expect(font.textWidth(shown) <= Controller.room);
}

test bindingText {
    const strings: language.Language = .{ .strings = &.{} };
    var devices: input.Devices = .{};
    var buffer: [64]u8 = undefined;
    const fire = controls.binding(.fire_lasers);
    // Without the game's strings, the key's name, then the button.
    try std.testing.expectEqualStrings("SPACE 0", bindingText(&buffer, fire, &strings, &devices));
    try std.testing.expectEqualStrings(" + E", bindingText(&buffer, controls.binding(.previous_enemy_target), &strings, &devices));
    try std.testing.expectEqualStrings("", bindingText(&buffer, .{ .name = "", .string = 0, .key = 0, .modifier = .none, .button = null }, &strings, &devices));
    try std.testing.expectEqualStrings("Unknown", bindingText(&buffer, .{ .name = "", .string = 0, .key = 250, .modifier = .none, .button = null }, &strings, &devices));
    // A key by the name the keyboard's layout gives it.
    devices.key_names.set(0x39, "Leertaste");
    try std.testing.expectEqualStrings("Leertaste 0", bindingText(&buffer, fire, &strings, &devices));
    devices.navigation = .{ .config = .{ .enabled = true }, .pad = .{ .id = 1, .family = .playstation } };
    devices.joystick.kind = .gamepad;
    try std.testing.expectEqualStrings("Leertaste / Cross", bindingText(&buffer, fire, &strings, &devices));
}

test "a three second Back hold cancels capture, a shorter press binds on release" {
    var fixture: Fixture = .init();
    defer fixture.deinit();
    fixture.enter();
    var panel: input.menu.Panel = .{ .allocator = std.testing.allocator };
    defer panel.reset();
    const tab = &fixture.tab;
    const devices = &fixture.devices;
    const nav = &devices.navigation;
    nav.panel = &panel;
    nav.context = .menu;
    nav.pad = .{ .id = 1, .family = .xbox };
    devices.joystick.kind = .gamepad;
    devices.bindings = input.defaultBindings(.gamepad);
    for (&devices.bindings.values) |*binding| binding.button = null;
    const binding = devices.bindings.getPtr(.cockpit_camera);
    binding.button = @backingInt(input.GamepadButton.north);
    const initial = binding.*;
    tab.showing_bindings = true;
    const context = fixture.context(.{});
    tab.begin(0, devices);
    tab.held = true;
    nav.pad.?.buttons = input.navigation.mask(.south);
    tab.listBindings(context, &panel);
    try std.testing.expect(tab.held);
    nav.pad.?.buttons = 0;
    tab.listBindings(context, &panel);
    try std.testing.expect(!tab.held);

    nav.now_ms = 100;
    nav.pad.?.buttons = input.navigation.mask(.east);
    tab.listBindings(context, &panel);
    try std.testing.expectEqual(3, panel.hold_seconds);
    try std.testing.expectEqual(0, panel.progress);
    nav.now_ms = 1600;
    tab.listBindings(context, &panel);
    try std.testing.expectEqual(0.5, panel.progress);
    nav.now_ms = 3099;
    tab.listBindings(context, &panel);
    try std.testing.expect(tab.waiting != null);
    nav.now_ms = 3100;
    tab.listBindings(context, &panel);
    try std.testing.expectEqual(1, panel.progress);
    try std.testing.expect(tab.waiting == null and !tab.changed and tab.conflict == null);
    try std.testing.expectEqualDeep(initial, binding.*);

    tab.begin(0, devices);
    tab.listBindings(context, &panel);
    nav.now_ms += 2999;
    nav.pad.?.buttons = 0;
    tab.listBindings(context, &panel);
    try std.testing.expect(tab.waiting == null and tab.changed);
    try std.testing.expectEqual(@backingInt(input.GamepadButton.east), binding.button.?);
    try std.testing.expectEqual(initial.key, binding.key);

    // Swapping confirm and back also swaps the hold button. Losing the
    // controller or window focus must never commit an interrupted press.
    nav.config.confirm = .east;
    tab.begin(0, devices);
    nav.pad.?.buttons = input.navigation.mask(.south);
    tab.listBindings(context, &panel);
    try std.testing.expect(tab.cancel_hold != null);
    nav.session += 1;
    nav.pad = null;
    tab.listBindings(context, &panel);
    try std.testing.expect(tab.waiting == null and tab.cancel_hold == null);
    try std.testing.expectEqual(@backingInt(input.GamepadButton.east), binding.button.?);
}
