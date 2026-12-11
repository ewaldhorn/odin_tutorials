const std = @import("std");
const mem = std.mem;

/// Returns the counts of the words in `s`.
/// Caller owns the returned memory.
pub fn countWords(allocator: mem.Allocator, s: []const u8) !std.StringHashMap(u32) {
    const working_string = try std.ascii.allocLowerString(allocator, s);
    defer allocator.free(working_string);

    var splitter = mem.splitAny(u8, working_string, " :!?\t\n,.&@$%^");
    var result = std.StringHashMap(u32).init(allocator);

    // std.debug.print("\n\nWorking with: \"{s}\"\n\n", .{working_string});

    while (splitter.next()) |tmp_s| {
        // std.debug.print("Now looking for: {s}\n", .{tmp_s});
        if (tmp_s.len == 0) {
            // nothing to do this iteration, move along
            continue;
        }

        const word_start: usize = if (tmp_s[0] == '\'') 1 else 0;
        const word_end: usize = if (tmp_s[tmp_s.len - 1] == '\'') tmp_s.len - 1 else tmp_s.len;

        if (word_start >= word_end) {
            // nothing to do, empty
            continue;
        }

        const value = result.get(tmp_s[word_start..word_end]);
        if (value) |v| {
            try result.put(tmp_s[word_start..word_end], v + 1);
        } else {
            // need to make our own copy of the tmp string, or it will get freed before we are done
            // only needs to be done ONCE per unique key, or we'll have a memory leak
            const tmp = std.fmt.allocPrint(allocator, "{s}", .{tmp_s[word_start..word_end]}) catch "ERROR";
            try result.put(tmp, 1);
        }
    }

    return result;
}