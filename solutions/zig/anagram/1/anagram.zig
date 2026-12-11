const std = @import("std");
const mem = std.mem;

/// Returns the set of strings in `candidates` that are anagrams of `word`.
/// Caller owns the returned memory.
pub fn detectAnagrams(
    allocator: mem.Allocator,
    word: []const u8,
    candidates: []const []const u8,
) !std.BufSet {
    var results = std.BufSet.init(allocator); // allocate our bufset
    
    if (candidates.len == 0) {
        return results; // nothing to do, break now
    }

    const word_lowercase = try std.ascii.allocLowerString(allocator, word);
    defer allocator.free(word_lowercase);

    // first try to allocate a working buffer for the word so we can sort it
    const word_buffer = try allocator.alloc(u8, word.len);
    defer allocator.free(word_buffer);

    // now copy the word and sort the letters
    std.mem.copyForwards(u8, word_buffer, word_lowercase);
    std.mem.sort(u8, word_buffer, {}, comptime std.sort.asc(u8));

    for (0..candidates.len) |idx| {
        const candidate_lowercase = try std.ascii.allocLowerString(allocator, candidates[idx]);
        defer allocator.free(candidate_lowercase);

        if (!std.mem.eql(u8, word_lowercase, candidate_lowercase)) {
            // we know it's not the same word, so let's sort the letters
            const candidate_buffer = try allocator.alloc(u8, candidate_lowercase.len);
            defer allocator.free(candidate_buffer);

            // copy and sort the candidate letters
            std.mem.copyForwards(u8, candidate_buffer, candidate_lowercase);
            std.mem.sort(u8, candidate_buffer, {}, comptime std.sort.asc(u8));

            // if it's a match, add it
            if (std.mem.eql(u8, word_buffer, candidate_buffer)) {
                try results.insert(candidates[idx]);
            }
        }
    }

    return results;
}