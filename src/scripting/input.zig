//! The `openreliant.input` package ([#498](https://github.com/OpenReliant/openreliant/issues/498)),
//! for player and menu scripts: whether keys are held, and the controls bound to actions
//! (`package`). `on_key_press`, `on_key_release` and `on_action` tell them as they change
//! (`presentation.zig`).

const openreliant = @import("openreliant");
const engine_input = openreliant.engine.input;
const controls = engine_input.controls;
const api = @import("api.zig");
const Call = api.Call;
const Presentation = @import("presentation.zig").Presentation;
const std = @import("std");
const values = @import("values.zig");
const runtime_module = @import("runtime.zig");
const interface = openreliant.engine.game.interface;
const Modifier = engine_input.ControlBinding.Modifier;

pub const Identifier = union(enum) { name: []const u8, number: u32 };

/// An action, as a script registers it: its label, and the key or buttons bound to it until the
/// player binds others.
const Definition = struct {
    pub const script_name = "ActionDefinition";

    label: []const u8,
    key: ?engine_input.Key = null,
    modifier: Modifier = .none,
    button: ?u8 = null,
    gamepad_button: ?engine_input.GamepadButton = null,
};

fn registerAction(call: Call, name: []const u8, definition: Definition) []const u8 {
    if (call.context.family != .menu) call.raise("only menu scripts can register actions", .{});
    const scripts = call.runtime();
    if (!openreliant.dte.source.validId(name)) call.raise("action name must be an identifier", .{});
    switch (definition.modifier) {
        .none, .shift, .control => {},
        else => call.raise("action modifier must be none, shift or control", .{}),
    }
    if (definition.button) |button| if (button >= engine_input.JoystickState.max_buttons) call.raise("action button is out of range", .{});
    var buffer: [engine_input.actions.name_size]u8 = undefined;
    const qualified = std.mem.print(&buffer, "{s}:{s}", .{ call.context.modOf().qualifier(), name }) catch call.raise("qualified action name is too long", .{});
    const index = scripts.input_actions.add(call.context, qualified, definition.label, .{ .name = "", .string = 0, .key = if (definition.key) |key| @backingInt(key) else 0, .modifier = definition.modifier, .button = definition.button }) catch |err| call.raise("{s}", .{@errorName(err)});
    scripts.input_actions.entries[index].gamepad_button = if (definition.gamepad_button) |button| @backingInt(button) else null;
    var devices: engine_input.Devices = .{ .mod_actions = &scripts.input_actions };
    const file: openreliant.engine.profile.Profile = if (scripts.options.shared.bindings_file) |held| held.profile else .empty;
    // Loading just this action preserves existing in-memory user bindings during registration.
    devices.mod_actions = null;
    interface.loadKeyConfig(&devices, file);
    devices.mod_actions = &scripts.input_actions;
    if (scripts.presentation) |shown| if (shown.host) |host| {
        devices.bindings = host.devices.bindings;
        devices.joystick.kind = host.devices.joystick.kind;
    };
    interface.loadModBinding(&devices, file, index);
    return scripts.input_actions.entries[index].nameOf();
}

/// What `openreliant.input` holds.
pub const package = struct {
    pub const menu_skin = api.Function("Claim the optional menu renderer during menu registration. The first skin owns it.", &.{}, skin);
    pub const menu_row = api.Function("Read a replacement menu row. Zero returns its title and count. Rows start at one.", &.{"index"}, menuRow);
    pub const menu_select = api.Function("Select a row by ID with accept, left or right. Pass text only for a field. Use nil for the page with back, previous_page or next_page. Returns false for invalid, stale or duplicate selections.", &.{ "id", "action", "text" }, select);
    pub const menu_text = api.Function("Take printable text for an active menu field. Pass false when editing ends.", &.{"editing"}, textInput);
    pub const menu_enabled = api.Field(bool, "Whether semantic menu input is enabled. Available before screen registration.", struct {
        pub fn get(call: Call) bool {
            return call.runtime().options.shared.menu_navigation;
        }
    });
    pub const menu_action = api.Field(?navigation.Action, "The semantic press or direction repeat for this menu frame. Nil during flight or when no action fired.", struct {
        pub fn get(call: Call) ?navigation.Action {
            return Presentation.hostOf(call).devices.navigation.action;
        }
    });
    pub const menu_context = api.Field(navigation.Context, "Which context receives input this frame. Original mode returns off.", struct {
        pub fn get(call: Call) navigation.Context {
            return Presentation.hostOf(call).devices.navigation.context;
        }
    });
    pub const menu_hint = api.Field(?navigation.Hint, "Prompt while a native or registered screen owns selection. A skin can draw legends for a registered screen without handling its input.", struct {
        pub fn get(call: Call) ?navigation.Hint {
            const nav = &Presentation.hostOf(call).devices.navigation;
            if (nav.panel) |panel| return if (!panel.ready and nav.context == .menu) nav.hint else null;
            return if (nav.native() != null) nav.hint else null;
        }
    });
    pub const menu_pointer = api.Field(bool, "Draw and hit-test the real menu pointer while the mouse owns input.", struct {
        pub fn get(call: Call) bool {
            return Presentation.hostOf(call).devices.navigation.pointerVisible();
        }
    });
    pub const menu_click = api.Field(bool, "Whether the left pointer button went down this frame. Use ui.pointer for the position.", struct {
        pub fn get(call: Call) bool {
            return Presentation.hostOf(call).devices.navigation.clicked;
        }
    });
    pub const menu_focus = api.Function("Move by stable row ID, skipping hidden and disabled rows. Pass nil for action to restore a selection. Up to 64 rows.", &.{ "rows", "selected", "action" }, focus);
    pub const binding_prompts = api.Function("Read keyboard and gamepad assignments for a row in the controls menu, regardless of input focus. The pad is nil without a mapped gamepad. Unknown actions return nil.", &.{"name"}, bindingPrompts);
    pub const prompt = api.Function("Resolve a menu action such as ui.accept or ui.back for the current input device. Unknown names return nil.", &.{"name"}, resolvePrompt);
    pub const register_action = api.Function("Registers an action, which `name` qualified with the mod's name names, and which the controls screen lists by its `label` for the player to bind. A default key or button that's already taken stays unbound. Returns the qualified name, which `action_down` and `on_action` use. Only menu scripts can use it.", &.{ "name", "definition" }, registerAction);
    pub const key_down = api.Function("Whether `key` is held down.", &.{"key"}, keyDown);
    pub const action_down = api.Function("Whether the controls bound to `action` are held: its key, or its joystick button. The action is one of the game's (`Action`), the calling mod's by its own name, or any mod's by the qualified one.", &.{"action"}, actionDown);
};

/// `input.key_down(key)`.
fn keyDown(call: Call, key: engine_input.Key) bool {
    return Presentation.hostOf(call).devices.keyboard.down[@backingInt(key)];
}

/// `input.action_down(action)`.
fn actionDown(call: Call, identifier: Identifier) bool {
    const host = Presentation.hostOf(call);
    return switch (identifier) {
        .name => |name| if (values.byName(controls.Action, name)) |action| host.devices.active(action, false) else blk: {
            var buffer: [runtime_module.max_name]u8 = undefined;
            const qualified = call.named(name, &buffer) orelse call.raise("no registered action '{s}'", .{name});
            const index = call.runtime().input_actions.find(qualified) orelse call.raise("no registered action '{s}'", .{name});
            break :blk host.flying and host.devices.bindingActive(call.runtime().input_actions.entries[index].binding, false);
        },
        .number => |number| if (number < controls.defaults.len) host.devices.active(@fromBackingInt(number), false) else call.raise("custom actions must be named", .{}),
    };
}

const navigation = engine_input.navigation;
const prompts = engine_input.prompts;
const page = openreliant.engine.ui.page;

fn focus(_: Call, rows: values.List(page.FocusRow, page.max_options), selected: ?[]const u8, action: ?navigation.Action) ?[]const u8 {
    const step: ?page.Step = if (action == .up) .back else if (action == .down) .on else null;
    return page.focus(rows.slice(), selected, step);
}

fn resolvePrompt(call: Call, name: []const u8) ?prompts.Prompt {
    const devices = Presentation.hostOf(call).devices;
    if (!std.mem.startsWith(u8, name, "ui.")) return null;
    const action = values.byName(navigation.Action, name[3..]) orelse return null;
    return prompts.menu(devices, action);
}

fn bindingPrompts(call: Call, name: []const u8) ?prompts.BindingPrompts {
    const devices = Presentation.hostOf(call).devices;
    const binding = if (values.byName(controls.Action, name)) |action| devices.bindings.get(action) else registeredBinding(call, name) orelse return null;
    return prompts.mapping(devices, binding);
}

fn registeredBinding(call: Call, name: []const u8) ?controls.Binding {
    var buffer: [runtime_module.max_name]u8 = undefined;
    const qualified = call.named(name, &buffer) orelse return null;
    const registry = &call.runtime().input_actions;
    const index = registry.find(qualified) orelse return null;
    return registry.entries[index].binding;
}

const menu = engine_input.menu;
fn skin(call: Call) bool {
    const panel = call.runtime().options.shared.menu_panel orelse return false;
    if (call.context.family != .menu or panel.owner != null or !Presentation.of(call).registering_menu) return false;
    panel.owner = call.context;
    return true;
}
pub fn activePanel(call: Call) ?*menu.Panel {
    const panel = Presentation.hostOf(call).devices.navigation.panel orelse return null;
    if (panel.owner != @as(*const anyopaque, call.context)) return null;
    return panel;
}
fn menuRow(call: Call, index: u32) ?menu.View {
    return (activePanel(call) orelse return null).view(index);
}
fn select(call: Call, id: ?[]const u8, action: navigation.Action, text: ?[]const u8) bool {
    const panel = activePanel(call) orelse return false;
    return panel.select(id, action, text);
}
fn textInput(call: Call, editing: bool) []const u8 {
    const panel = activePanel(call) orelse return "";
    panel.editing = editing;
    return if (editing) panel.chars.get() else "";
}
