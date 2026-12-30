//! The multiplayer fighter selector uses the installed ITAC's pictures and records.
const std = @import("std");
const canvas_module = @import("../canvas.zig");
const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;
const hud = @import("../../hud.zig");
const language = @import("../../language.zig");
const itac = @import("../../itac.zig");
const choices = @import("choice_list.zig");
const skin = @import("../skin.zig");
const Fighter = @import("../../dmscenarios.zig").Fighter;
const Picker = @This();

pub const Action = union(enum) { cancel, select: Fighter };
pub const Art = struct { pictures: ?*canvas_module.Shapes, strings: language.Language };

preview: Fighter,
under: ?usize = null,

const names = [_][]const u8{ "Predator", "Naginata", "Grendel", "Crusader", "Coyote", "Mirage", "Tempest", "Patriot", "Wolverine", "Reaper", "Shroud", "Phoenix" };
const options = choices.options(Fighter, &names);
const panel: Area = .{ .x = 44, .y = 85, .width = 552, .height = 320 };
const rows: Area = .{ .x = 72, .y = 145, .width = 168, .height = choices.height * options.len };
const cancel: Area = .{ .x = 72, .y = 375, .width = 160, .height = 20 };
const confirm: Area = .{ .x = 261, .y = 375, .width = 160, .height = 20 };
const title: ui.text.Ref = .stringOr(0x2C3, "SHIP");
const pick_label: ui.text.Ref = .stringOr(0x316, "OK");
const cancel_label: ui.text.Ref = .stringOr(0xF7, "BACK");
const preview_scale = 0.82;

pub fn label(ship: Fighter) ui.text.Ref {
    return options[@backingInt(ship)];
}

fn entry(ship: Fighter) itac.tables.Fighter {
    for (itac.tables.fighters[0]) |fighter| if (fighter.ship_type == @backingInt(ship)) return fighter;
    unreachable;
}

pub fn navigate(picker: *Picker, focus: @import("../../../input.zig").navigation.Focus) ?Action {
    if (focus.action == .back) return .cancel;
    const at = focus.index(@backingInt(picker.preview), options.len);
    picker.under = at;
    picker.preview = @fromBackingInt(@intCast(at));
    return if (focus.action == .accept) .{ .select = picker.preview } else null;
}

pub fn frame(picker: *Picker, pointer: canvas_module.Pointer, escaped: bool) ?Action {
    picker.under = choices.hit(rows, pointer.at);
    if (escaped) return .cancel;
    if (!pointer.down) return null;
    if (picker.under) |index| picker.preview = @fromBackingInt(@intCast(index));
    if (cancel.holds(pointer.at)) return .cancel;
    if (confirm.holds(pointer.at)) return .{ .select = picker.preview };
    return null;
}

pub fn draw(picker: Picker, canvas: canvas_module.Canvas, art: *hud.Art, assets: Art) !void {
    const painter: skin.Painter = .{ .canvas = canvas, .art = art };
    const surface = painter.surface();
    const source = canvas.strings.source();
    surface.raised(panel);
    try surface.text(.title, .{ 72, 103 }, source.words(title), .bright, .left);
    try choices.drawList(surface, source, rows, &options, @backingInt(picker.preview), picker.under);
    const profile = entry(picker.preview);
    try surface.text(.small, .{ 261, 147 }, source.words(label(picker.preview)), .bright, .left);
    if (assets.strings.string(profile.type)) |class| try surface.text(.small, .{ 261, 163 }, class, .plain, .left);
    if (assets.pictures) |pictures| if (profile.shape >= 0) {
        const shape: usize = @intCast(profile.shape);
        pictures.usePalette(itac.paletteBefore(&itac.fighters.palette_blocks, shape));
        const pictured: skin.Painter = .{ .canvas = canvas, .art = &pictures.art };
        try pictured.surface().shapeSized(shape, .{ 291, 178 }, preview_scale);
    };
    var buffer: [512]u8 = undefined;
    var line: std.Io.Writer = .fixed(&buffer);
    for (profile.guns) |gun| {
        const name = assets.strings.string(gun.name) orelse continue;
        if (line.end != 0) line.writeAll(" / ") catch break;
        if (gun.count > 0) line.print("{d} ", .{gun.count}) catch break;
        line.writeAll(name) catch break;
    }
    for (profile.specials) |id| {
        const name = assets.strings.string(id) orelse continue;
        if (line.end != 0) line.writeAll(" / ") catch break;
        line.writeAll(name) catch break;
    }
    try surface.wrapped(.small, .{ 261, 331 }, line.buffered(), .plain, .left, .{ .width = 305, .height = 13, .most = 3 });
    try skin.button(cancel).paint(surface, source.words(cancel_label), true, false);
    try skin.button(confirm).paint(surface, source.words(pick_label), true, false);
}

test "the ITAC has a picture for every multiplayer fighter" {
    for (std.enums.values(Fighter)) |fighter| try std.testing.expect(entry(fighter).shape >= 0);
    var picker: Picker = .{ .preview = .predator };
    try std.testing.expectEqual(null, picker.frame(.{ .at = .{ rows.x + 10, rows.y + choices.height + 4 }, .down = true }, false));
    try std.testing.expectEqual(.naginata, picker.frame(.{ .at = confirm.middle(), .down = true }, false).?.select);
}
