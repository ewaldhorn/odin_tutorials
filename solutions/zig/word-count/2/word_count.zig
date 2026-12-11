const std = @import("std");
const mem = std.mem;

/// Returns the counts of the words in `s`.
/// Caller owns the returned memory.
pub fn countWords(allocator: mem.Allocator, s: []const u8) !std.StringHashMap(u32) {

    var splitter = mem.splitAny(u8, s, " :!?\t\n,.&@$%^");
    var result = std.StringHashMap(u32).init(allocator);

    while (splitter.next()) |tmp_s| {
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
        const lowercased_string = try std.ascii.allocLowerString(allocator, tmp_s[word_start..word_end]);
        const value = result.get(lowercased_string);
        if (value) |v| {
            try result.put(lowercased_string, v + 1);
            allocator.free(lowercased_string);
        } else {
            // need to make our own copy of the tmp string, or it will get freed before we are done
            // only needs to be done ONCE per unique key, or we'll have a memory leak
            try result.put(lowercased_string, 1);
        }
    }

    return result;
}