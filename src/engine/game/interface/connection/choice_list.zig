//! The option lists in the multiplayer setup dialogs.
const std = @import("std");
const skin = @import("../skin.zig");
const ui = @import("../../../ui.zig");
const Area = ui.layout.Area;

pub const height = 18;

pub fn options(comptime T: type, labels: []const []const u8) [std.enums.values(T).len]ui.text.Ref {
    var out: [std.enums.values(T).len]ui.text.Ref = undefined;
    for (std.enums.values(T), labels, &out) |tag, label, *option| option.* = .stringOr(tag.nameString(), label);
    return out;
}

pub fn hit(box: Area, at: [2]i32) ?usize {
    if (!box.holds(at)) return null;
    return @intCast(@divTrunc(at[1] - box.y, height));
}

pub fn drawList(surface: ui.draw.Surface, source: ui.text.Source, box: Area, items: []const ui.text.Ref, selected: usize, hover: ?usize) !void {
    surface.raised(box);
    for (items, 0..) |option, i| {
        const chosen = i == selected;
        const row = box.rowWithin(2, box.y + height * @as(i32, @intCast(i)), height);
        if (chosen) surface.fill(row, .chosen);
        const cell: Area = .{ .x = box.x + skin.panel_inset, .y = row.y, .width = box.width - 2 * skin.panel_inset, .height = row.height };
        try surface.fittedIn(.small, cell, source.words(option), if (chosen or i == hover) .bright else .plain);
    }
}
