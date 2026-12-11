const std = @import("std");
pub fn recite(allocator: std.mem.Allocator, words: []const []const u8) (std.fmt.AllocPrintError || std.mem.Allocator.Error)![][]u8 {
    var tmp = try allocator.alloc([]u8, words.len);

    if (words.len == 0) {
        // return early, we have nothing to do
        return tmp;
    }

    var position: usize = 0;

    for (0..words.len - 1) |_| {
        tmp[position] = try std.fmt.allocPrint(allocator, "For want of a {s} the {s} was lost.\n", .{ words[position], words[position + 1] });
        position += 1;
    }

    tmp[position] = try std.fmt.allocPrint(allocator, "And all for the want of a {s}.\n", .{words[0]});

    return tmp;
}