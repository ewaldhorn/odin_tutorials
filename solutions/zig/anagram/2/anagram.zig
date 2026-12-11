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

    for (candidates) |candidate| {
        if (candidate.len != word.len) { // skip impossible combinations
            continue;
        }

        if (isSameWord(candidate, word)) { // skip same words
            continue;
        }

        if (hasSameFrequencies(candidate, word)) {
            try results.insert(candidate);
        }
    }

    return results;
}

// Checks if two words have the same letter frequencies
fn hasSameFrequencies(left: []const u8, right: []const u8) bool {
    if (left.len != right.len) { // guard against impossible combinations
        return false;
    }

    for (left) |c| {
        if (countLetterOccurences(left, c) != countLetterOccurences(right, c)) {
            return false;
        }
    }

    return true;
}

// Count how many times a letter occurs in a word
fn countLetterOccurences(source: []const u8, target: u8) u8 {
    var count: u8 = 0;

    for (source) |letter| {
        if (std.ascii.toLower(letter) == std.ascii.toLower(target)) {
            count += 1;
        }
    }

    return count;
}

// Check if two words are the same, ignoring case
fn isSameWord(left: []const u8, right: []const u8) bool {
    if (left.len != right.len) {
        return false;
    }

    for (left, right) |l, r| {
        if (std.ascii.toLower(l) != std.ascii.toLower(r)) {
            return false;
        }
    }

    return true;
}
