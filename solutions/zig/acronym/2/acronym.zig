const std = @import("std");
const mem = std.mem;

pub fn abbreviate(allocator: mem.Allocator, words: []const u8) mem.Allocator.Error![]u8 {
    var stack = try allocator.alloc(u8, 1);
    errdefer allocator.free(stack);

    stack[0] = words[0];
    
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
            stack = try allocator.realloc(stack, stack.len + 1);
            stack[stack.len-1] = std.ascii.toUpper(words[idx]);
            addNext = false;
        }
    }

    return stack;
}