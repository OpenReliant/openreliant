//! **Improvement:** one semantic menu event per displayed frame. The directional repeat and
//! release rule follow StarLancer Recommissioned, with the author's permission. The platform
//! supplies physical positions, independent of both flight calibration and printed labels.

const std = @import("std");
const input = @import("../input.zig");
const Button = input.GamepadButton;
const page = @import("../ui/page.zig");
const Key = input.Key;

pub const Action = enum {
    up,
    down,
    left,
    right,
    accept,
    back,
    previous_page,
    next_page,
    pub const script_name = "MenuAction";
};
pub const Context = enum {
    off,
    menu,
    flight,
    pause,
    settings,
    suspended,
    rooms,
    pub const script_name = "MenuContext";
};
pub const Family = enum {
    keyboard,
    mouse,
    generic,
    xbox,
    playstation,
    nintendo,
    pub const script_name = "PromptFamily";
};
pub const Confirm = enum { south, east };
pub const Config = struct {
    enabled: bool = false,
    family: ?Family = null,
    confirm: Confirm = .south,
};

// Signed SDL stick travel. A smaller release threshold keeps the direction steady near the edge.
const engage = 18000;
const release = 12000;
const diagonal_margin = release / 2;
const first_ms = 350;
const repeat_ms = 140;

pub const Pad = struct {
    id: u32,
    family: Family,
    x: i16 = 0,
    y: i16 = 0,
    right_x: i16 = 0,
    right_y: i16 = 0,
    buttons: u32 = 0,
};

pub fn mask(button: Button) u32 {
    return @as(u32, 1) << @backingInt(button);
}

pub fn position(config: Config, action: Action) Button {
    return switch (action) {
        .accept => if (config.confirm == .south) .south else .east,
        .back => if (config.confirm == .south) .east else .south,
        .up => .dpad_up,
        .down => .dpad_down,
        .left => .dpad_left,
        .right => .dpad_right,
        .previous_page => .left_shoulder,
        .next_page => .right_shoulder,
    };
}

pub fn keyOf(action: Action) Key {
    return switch (action) {
        .accept => .enter,
        .back => .escape,
        .up => .up,
        .down => .down,
        .left => .left,
        .right => .right,
        .previous_page => .page_up,
        .next_page => .page_down,
    };
}

fn stickDirection(pad: Pad, previous: ?Action, context: Context) ?Action {
    // In the rooms either stick can look around. Take both axes from the same stick.
    const right = context == .rooms and @max(@abs(pad.right_x), @abs(pad.right_y)) > @max(@abs(pad.x), @abs(pad.y));
    const dx = if (right) pad.right_x else pad.x;
    const dy = if (right) pad.right_y else pad.y;
    const x = @abs(dx);
    const y = @abs(dy);
    const threshold: u16 = if (previous == null) engage else release;
    if (@max(x, y) < threshold) return null;
    // Keep the current axis near diagonals. Cross directly to the other side only above engage.
    const horizontal = if (previous == .right or previous == .left)
        x >= release and y < x + diagonal_margin
    else if (previous == .up or previous == .down)
        !(y >= release and x < y + diagonal_margin)
    else
        x > y;
    const dir: Action = if (horizontal) (if (dx > 0) .right else .left) else (if (dy > 0) .down else .up);
    if (dir != previous and @max(x, y) < engage) return null;
    return dir;
}

/// Native menus pass a choice to the same handler as a click. Keeping the
/// current item on the screen also preserves focus while a dialog is open.
pub const Focus = struct {
    action: ?Action = null,

    pub fn index(f: Focus, at: usize, count: usize) usize {
        if (count == 0) return 0;
        const place = @min(at, count - 1);
        const step: page.Step = switch (f.action orelse return place) {
            .left, .up => .back,
            .right, .down => .on,
            else => return place,
        };
        return page.steppedIndex(place, count, step);
    }

    /// Right enters the actions beside a list. Left returns to its selection.
    /// Track the item itself as controls can appear or disappear on a refresh.
    pub fn toolbar(f: Focus, comptime Item: type, current: ?Item, actions: []const Item, has_rows: bool) ?Item {
        if (actions.len == 0 or (has_rows and f.action == .left)) return null;
        if (current) |item| {
            for (actions, 0..) |candidate, at| {
                if (!std.meta.eql(item, candidate)) continue;
                return switch (f.action orelse return candidate) {
                    .up, .down => actions[f.index(at, actions.len)],
                    else => candidate,
                };
            }
        }
        return if (!has_rows or f.action == .right) actions[0] else null;
    }

    pub fn change(f: Focus) ?page.Step {
        return switch (f.action orelse return null) {
            .left => .back,
            .right, .accept => .on,
            else => null,
        };
    }

    pub fn choose(f: Focus, comptime Item: type, current: ?Item, order: []const Item) Item {
        const at = if (current) |item| std.mem.findScalar(Item, order, item) orelse 0 else 0;
        return order[f.index(at, order.len)];
    }
};

/// A prompt-only mod can report native focus without claiming the renderer.
pub const Hint = struct {
    pub const script_name = "MenuHint";
    label: []const u8 = "Select",
    tabs: bool = false,
    hold_seconds: u32 = 0,
    progress: f32 = 0,
};

const Owner = enum { keyboard, mouse, pad };
pub const State = struct {
    config: Config = .{},
    context: Context = .off,
    action: ?Action = null,
    pause_pressed: bool = false,
    now_ms: u64 = 0,
    // A capture cannot carry a held button across focus or device changes.
    session: u32 = 0,
    hint: ?Hint = null,
    owner: Owner = .keyboard,
    pad: ?Pad = null,
    keys: [256]bool = @splat(false),
    pointer: input.Mouse.Buttons = .{},
    clicked: bool = false,
    stick: ?Action = null,
    direction: ?Action = null,
    next_ms: u64 = 0,
    // The simulation tests continuous fire independently of one-shot latches. Quarantine the
    // physical controls that were down in menus until each is released, even across load time.
    held_pad: u32 = 0,
    held_keys: [256]bool = @splat(false),
    held_mouse: input.Mouse.Buttons = .{},
    wait_stick: bool = false,
    wait_direction: bool = false,

    /// Retire a page before another event loop can draw or activate it.
    /// Keep the physical state so a held control must come up first.
    pub fn leavePage(state: *State) void {
        state.hint = null;
        state.action = null;
        state.clicked = false;
        state.pause_pressed = false;
        if (state.config.enabled) state.context = .suspended;
    }

    pub fn native(state: *const State) ?Focus {
        if (!state.config.enabled or state.owner == .mouse) return null;
        return switch (state.context) {
            .menu, .pause, .settings => .{ .action = state.action },
            else => null,
        };
    }

    pub fn acceptDown(state: *const State) bool {
        const pad = state.pad orelse return false;
        return state.owner == .pad and pad.buttons & mask(position(state.config, .accept)) != 0;
    }

    pub fn pointerVisible(state: *const State) bool {
        return !state.config.enabled or state.owner == .mouse;
    }

    pub fn family(state: *const State) Family {
        return switch (state.owner) {
            .keyboard => .keyboard,
            .mouse => .mouse,
            .pad => state.config.family orelse if (state.pad) |pad| pad.family else .generic,
        };
    }

    pub fn update(state: *State, devices: *const input.Devices, context: Context, now: u64, incoming: ?Pad, moved: bool) void {
        const old = state.context;
        state.context = context;
        state.now_ms = now;
        if (context != old or context == .menu) state.hint = null;
        state.action = null;
        state.pause_pressed = false;
        const connected = if (incoming) |pad| state.pad == null or state.pad.?.id != pad.id else false;
        if (old != context or connected or (incoming == null and state.pad != null)) state.session +%= 1;
        const buttons = if (incoming) |pad| pad.buttons else 0;
        const before = if (state.pad) |pad| pad.buttons else 0;
        const pressed = if (connected) 0 else buttons & ~before;
        const stick = if (incoming) |pad| stickDirection(pad, if (connected) null else state.stick, context) else null;
        if (connected or incoming == null) {
            state.wait_stick = stick != null;
            state.held_pad = buttons;
            if (connected) state.owner = .pad else if (state.owner == .pad) state.owner = .keyboard;
        }
        if (stick == null) state.wait_stick = false;
        const mouse = devices.mouse.buttons;
        state.clicked = mouse.left and !state.pointer.left;
        const right_click = mouse.right and !state.pointer.right;
        const pointer_press = state.clicked or right_click;
        const tracks_pointer = switch (context) {
            .menu, .pause, .settings, .rooms => true,
            else => state.owner != .pad or devices.controlMode() == .mouse,
        };
        if ((moved and !connected and tracks_pointer) or pointer_press or devices.mouse.wheel != 0)
            state.owner = .mouse;
        for (devices.keyboard.down, state.keys) |down, was| {
            if (down and !was) state.owner = .keyboard;
        }
        if (pressed != 0 or (stick != null and stick != state.stick and !state.wait_stick)) state.owner = .pad;
        state.stick = stick;
        state.pad = incoming;
        state.pointer = mouse;
        defer state.keys = devices.keyboard.down;

        const guard = context != .flight or old != .flight;
        state.held_pad = if (guard) buttons else state.held_pad & buttons;
        state.held_mouse.left = mouse.left and (guard or state.held_mouse.left);
        state.held_mouse.right = mouse.right and (guard or state.held_mouse.right);
        for (&state.held_keys, devices.keyboard.down) |*held, down| held.* = down and (guard or held.*);
        // A D-pad or arrow held while changing context must come up before repeat can start.
        const directions = [_]Action{ .up, .down, .left, .right };
        const moving = for (directions) |action| {
            if (devices.keyboard.down[@backingInt(keyOf(action))] or buttons & mask(position(state.config, action)) != 0) break true;
        } else false;
        if (!moving) state.wait_direction = false;
        if (old != context or connected) {
            state.wait_direction = moving;
            state.direction = null;
            state.wait_stick = stick != null;
            state.clicked = false;
            return;
        }
        if (context == .flight) {
            state.pause_pressed = pressed & mask(.start) != 0 and startAvailable(devices);
            return;
        }
        if (context == .suspended or context == .off) return;
        if (context == .rooms) state.pause_pressed = pressed & mask(.start) != 0;
        if ((context == .pause and pressed & mask(.start) != 0) or right_click) state.action = .back;
        for ([_]Action{ .back, .accept, .previous_page, .next_page }) |action| {
            const key = @backingInt(keyOf(action));
            if ((devices.keyboard.down[key] and !state.keys[key]) or pressed & mask(position(state.config, action)) != 0) {
                state.action = action;
                break;
            }
        }
        if (state.action != null) {
            state.direction = null;
            state.wait_stick = stick != null;
            state.wait_direction = moving;
            return;
        }
        if (state.wait_direction) return;
        const direction: ?Action = for (directions) |action| {
            const key = @backingInt(keyOf(action));
            if ((state.owner == .keyboard and devices.keyboard.down[key]) or
                (state.owner == .pad and buttons & mask(position(state.config, action)) != 0)) break action;
        } else if (state.owner == .pad and !state.wait_stick) stick else null;
        // A turn is a journey to another view, even when transitions are off.
        // Never repeat it or carry the tilt through a movie or into a close-up.
        if (context == .rooms and direction != null) {
            state.wait_stick = stick != null;
            state.wait_direction = moving;
            state.action = direction;
            return;
        }
        if (direction != state.direction) {
            state.direction = direction;
            state.action = direction;
            state.next_ms = now + first_ms;
        } else if (direction != null and now >= state.next_ms) {
            state.action = direction;
            state.next_ms = now + repeat_ms;
        }
    }

    pub fn filter(state: *const State, reading: *input.Reading) void {
        for (state.held_keys, &reading.keyboard.down) |held, *down| if (held) {
            down.* = false;
        };
        if (state.held_mouse.left) reading.buttons.left = false;
        if (state.held_mouse.right) reading.buttons.right = false;
        if (reading.joystick.handed) |*joystick| state.filterPad(joystick);
    }

    pub fn filterPad(state: *const State, joystick: *input.JoystickState) void {
        for (&joystick.buttons, 0..) |*down, index| {
            if ((state.held_pad & (@as(u32, 1) << @intCast(index))) != 0) down.* = 0;
        }
    }
};

/// Start is a shortcut only when a flight binding has no claim on it.
pub fn startAvailable(devices: *const input.Devices) bool {
    for (devices.bindings.values) |binding| if (binding.button == @backingInt(Button.start)) return false;
    if (devices.mod_actions) |mods| {
        for (mods.entries[0..mods.count]) |entry| if (entry.owner != null and entry.binding.button == @backingInt(Button.start)) return false;
    }
    return true;
}

test "stick hysteresis, no drift, timed repeat and no catch-up burst" {
    const devices: input.Devices = .{};
    var state: State = .{};
    var pad: Pad = .{ .id = 1, .family = .xbox, .x = 5000 };
    state.update(&devices, .menu, 0, pad, false);
    state.update(&devices, .menu, 1, pad, false);
    try std.testing.expectEqual(Family.xbox, state.family());
    pad.x = -32768;
    state.update(&devices, .menu, 2, pad, false);
    try std.testing.expectEqual(Action.left, state.action.?);
    pad.x = -13000;
    state.update(&devices, .menu, 351, pad, false);
    try std.testing.expectEqual(null, state.action);
    state.update(&devices, .menu, 352, pad, false);
    try std.testing.expectEqual(Action.left, state.action.?);
    state.update(&devices, .menu, 491, pad, false);
    try std.testing.expectEqual(null, state.action);
    state.update(&devices, .menu, 492, pad, false);
    try std.testing.expectEqual(Action.left, state.action.?);
    pad.x = -11999;
    state.update(&devices, .menu, 700, pad, false);
    try std.testing.expectEqual(null, state.action);
    state.update(&devices, .menu, 702, pad, true);
    try std.testing.expectEqual(Family.mouse, state.family());
}

test "a held activator cannot cross a page, reconnect or fire in flight" {
    var devices: input.Devices = .{};
    var state: State = .{};
    var pad: Pad = .{ .id = 1, .family = .nintendo };
    state.update(&devices, .pause, 0, pad, false);
    pad.buttons = mask(.south) | mask(.right_trigger);
    devices.mouse.buttons.left = true;
    devices.keyboard.down[@backingInt(Key.enter)] = true;
    state.update(&devices, .pause, 1, pad, false);
    try std.testing.expectEqual(Action.accept, state.action.?);
    state.update(&devices, .pause, 500, pad, false);
    try std.testing.expectEqual(null, state.action);
    state.update(&devices, .flight, 501, pad, false);
    var reading: input.Reading = .{};
    reading.keyboard = devices.keyboard;
    reading.buttons = devices.mouse.buttons;
    reading.joystick.handed = std.mem.zeroes(input.JoystickState);
    reading.joystick.handed.?.buttons[@backingInt(Button.right_trigger)] = 128;
    state.filter(&reading);
    try std.testing.expect(!reading.keyboard.down[@backingInt(Key.enter)] and !reading.buttons.left);
    try std.testing.expectEqual(0, reading.joystick.handed.?.buttons[@backingInt(Button.right_trigger)]);
    state.update(&devices, .flight, 502, null, false);
    try std.testing.expectEqual(Family.keyboard, state.family());
    pad.buttons = mask(.start);
    state.update(&devices, .flight, 503, pad, false);
    try std.testing.expectEqual(Family.nintendo, state.family());
    try std.testing.expect(!state.pause_pressed);
    pad.buttons = 0;
    state.update(&devices, .flight, 504, pad, false);
    pad.buttons = mask(.start);
    state.update(&devices, .flight, 505, pad, false);
    try std.testing.expect(state.pause_pressed);
}

test "Back skips one movie per press and cannot carry into the menu" {
    const devices: input.Devices = .{};
    for ([_]Family{ .xbox, .playstation }) |family| {
        var state: State = .{ .config = .{ .enabled = true } };
        var pad: Pad = .{ .id = 1, .family = family };
        state.update(&devices, .menu, 0, pad, false);
        for (1..4) |movie| {
            const now = movie * 1000;
            pad.buttons = mask(.east);
            state.update(&devices, .menu, now, pad, false);
            try std.testing.expectEqual(Action.back, state.action.?);
            state.leavePage();
            try std.testing.expectEqual(null, state.action);
            state.update(&devices, .menu, now + 1, pad, false);
            try std.testing.expectEqual(null, state.action);
            state.update(&devices, .menu, now + 500, pad, false);
            try std.testing.expectEqual(null, state.action);
            pad.buttons = 0;
            state.update(&devices, .menu, now + 600, pad, false);
            try std.testing.expectEqual(null, state.action);
        }
    }
}

test "a reconnect cannot auto-select, a page change stops repeat, and east can confirm" {
    var state: State = .{ .config = .{ .confirm = .east } };
    const devices: input.Devices = .{};
    var pad: Pad = .{ .id = 1, .family = .nintendo, .buttons = mask(.east) | mask(.dpad_up) };
    state.update(&devices, .menu, 0, pad, false);
    state.update(&devices, .menu, 550, pad, false);
    try std.testing.expectEqual(null, state.action);
    pad.buttons = 0;
    state.update(&devices, .menu, 560, pad, false);
    pad.buttons = mask(.east);
    state.update(&devices, .menu, 570, pad, false);
    try std.testing.expectEqual(Action.accept, state.action.?);
    pad.buttons = mask(.dpad_down);
    state.update(&devices, .menu, 580, pad, false);
    try std.testing.expectEqual(Action.down, state.action.?);
    state.update(&devices, .settings, 600, pad, false);
    state.update(&devices, .settings, 1100, pad, false);
    try std.testing.expectEqual(null, state.action);
}

test "only deliberate mouse input restores a menu pointer after controller use" {
    var devices: input.Devices = .{};
    var state: State = .{ .config = .{ .enabled = true } };
    var pad: Pad = .{ .id = 1, .family = .xbox };
    devices.mouse.at = .{ 0.45, 0.75 };
    const position_before = devices.mouse.at;
    state.update(&devices, .menu, 0, pad, false);
    state.update(&devices, .menu, 1, pad, true);
    try std.testing.expect(state.pointerVisible() and !state.clicked);
    pad.buttons = mask(.south);
    state.update(&devices, .menu, 2, pad, false);
    try std.testing.expectEqual(Action.accept, state.action.?);
    try std.testing.expect(!state.pointerVisible() and !state.clicked);
    pad.buttons = 0;
    state.update(&devices, .menu, 3, pad, false);
    try std.testing.expect(!state.pointerVisible());
    devices.mouse.buttons.left = true;
    state.update(&devices, .menu, 4, pad, false);
    try std.testing.expect(state.pointerVisible() and state.clicked);
    try std.testing.expectEqualDeep(position_before, devices.mouse.at);
}

test "toolbar focus follows its action when optional controls disappear" {
    const Item = enum { install, reload, back };
    const actions = [_]Item{ .install, .reload, .back };
    const right: Focus = .{ .action = .right };
    const left: Focus = .{ .action = .left };
    const accept: Focus = .{ .action = .accept };
    try std.testing.expectEqual(Item.install, right.toolbar(Item, null, &actions, true).?);
    try std.testing.expectEqual(null, left.toolbar(Item, .install, &actions, true));
    try std.testing.expectEqual(null, accept.toolbar(Item, .install, actions[1..], true));
    try std.testing.expectEqual(Item.back, accept.toolbar(Item, .back, actions[1..], true).?);
    try std.testing.expectEqual(Item.reload, left.toolbar(Item, null, actions[1..], false).?);
}

test "either stick turns once per tilt in rooms, including through a skip" {
    var devices: input.Devices = .{};
    var nav: State = .{ .config = .{ .enabled = true } };
    var pad: Pad = .{ .id = 7, .family = .playstation };
    nav.update(&devices, .rooms, 0, pad, false);
    pad.right_x = -24000;
    nav.update(&devices, .rooms, 1, pad, false);
    try std.testing.expectEqual(Action.left, nav.action.?);
    try std.testing.expect(!nav.pointerVisible());
    nav.update(&devices, .rooms, 1000, pad, false);
    try std.testing.expectEqual(null, nav.action);
    pad.buttons = mask(.east);
    nav.update(&devices, .rooms, 1001, pad, false);
    try std.testing.expectEqual(Action.back, nav.action.?);
    pad.buttons = 0;
    nav.update(&devices, .rooms, 2000, pad, false);
    try std.testing.expectEqual(null, nav.action);
    pad.right_x = -5000;
    nav.update(&devices, .rooms, 2010, pad, true);
    try std.testing.expect(nav.pointerVisible());
    pad.x = 21000;
    nav.update(&devices, .rooms, 2020, pad, false);
    try std.testing.expectEqual(Action.right, nav.action.?);
    nav.update(&devices, .suspended, 2030, pad, false);
    nav.update(&devices, .rooms, 2040, pad, false);
    nav.update(&devices, .rooms, 2050, pad, false);
    try std.testing.expectEqual(null, nav.action);
    pad.x = 0;
    nav.update(&devices, .menu, 2060, pad, false);
    pad.right_y = 26000;
    nav.update(&devices, .menu, 2070, pad, false);
    try std.testing.expectEqual(null, nav.action);
}
