const std = @import("std");
pub fn recite(allocator: std.mem.Allocator, words: []const []const u8) (std.fmt.AllocPrintError || std.mem.Allocator.Error)![][]u8 {
    var output = std.ArrayList([]u8).init(allocator);

    if (words.len > 1) {
        for (0..words.len - 1) |idx| {
            try output.append(try std.fmt.allocPrint(allocator, "For want of a {s} the {s} was lost.\n", .{ words[idx], words[idx + 1] }));
        }
    }

    if (words.len > 0) {
        try output.append(try std.fmt.allocPrint(allocator, "And all for the want of a {s}.\n", .{words[0]}));
    }

    return output.toOwnedSlice();
}