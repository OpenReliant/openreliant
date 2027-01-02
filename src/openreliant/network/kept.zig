//! What waits until the next step or frame takes it: a list of a fixed size.
const std = @import("std");

pub fn Kept(comptime T: type, comptime capacity: usize) type {
    return struct {
        const List = @This();

        entries: [capacity]T = undefined,
        count: usize = 0,

        /// Returns false, and leaves `entry` out, where the list is full.
        pub fn add(list: *List, entry: T) bool {
            if (list.count == capacity) return false;
            list.entries[list.count] = entry;
            list.count += 1;
            return true;
        }

        /// `add`, where the oldest makes room in a full list.
        pub fn addNewest(list: *List, entry: T) void {
            if (list.count == capacity) {
                @memmove(list.entries[0 .. capacity - 1], list.entries[1..]);
                list.count -= 1;
            }
            _ = list.add(entry);
        }

        /// Adds as many of `entries` as fit.
        pub fn addAll(list: *List, entries: []const T) void {
            const fitting = entries[0..@min(entries.len, capacity - list.count)];
            @memcpy(list.entries[list.count..][0..fitting.len], fitting);
            list.count += fitting.len;
        }

        pub fn items(list: *List) []T {
            return list.entries[0..list.count];
        }

        /// The items, and empties the list. They stay valid until the next one is added.
        pub fn take(list: *List) []const T {
            defer list.count = 0;
            return list.items();
        }

        pub fn remove(list: *List, index: usize) T {
            const gone = list.entries[index];
            list.count -= 1;
            @memmove(list.entries[index..list.count], list.entries[index + 1 ..][0 .. list.count - index]);
            return gone;
        }

        pub fn takeOldest(list: *List) ?T {
            return if (list.count == 0) null else list.remove(0);
        }

        pub fn clear(list: *List) void {
            list.count = 0;
        }
    };
}

test Kept {
    var list: Kept(u8, 3) = .{};
    list.addAll(&.{ 1, 2 });
    try std.testing.expect(list.add(3));
    try std.testing.expect(!list.add(4));
    list.addNewest(5);
    try std.testing.expectEqualSlices(u8, &.{ 2, 3, 5 }, list.items());
    try std.testing.expectEqualSlices(u8, &.{ 2, 3, 5 }, list.take());
    list.addAll(&.{ 6, 7, 8, 9 });
    try std.testing.expectEqual(6, list.takeOldest());
    try std.testing.expectEqualSlices(u8, &.{ 7, 8 }, list.take());
    try std.testing.expectEqual(null, list.takeOldest());
    try std.testing.expectEqual(0, list.count);
}
