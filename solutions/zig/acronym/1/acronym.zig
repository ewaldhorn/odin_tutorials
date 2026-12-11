const std = @import("std");
const mem = std.mem;

pub fn abbreviate(allocator: mem.Allocator, words: []const u8) mem.Allocator.Error![]u8 {
    var stack = std.ArrayList(u8).init(allocator);
    defer stack.deinit();

    try stack.append(words[0]);
    var addNext = false;

    for (1..words.len) |idx| {
        if (words[idx] == ' ' or words[idx] == '-') {
            addNext = true;
            continue;
        }

        if (words[idx] == '_') {
            continue;
        }

        if (addNext) {
            try stack.append(std.ascii.toUpper(words[idx]));
            addNext = false;
        }
    }

    return try stack.toOwnedSlice();
}