const std = @import("std");
pub fn response(s: []const u8) []const u8 {
    const tmp = std.mem.trim(u8, s, &std.ascii.whitespace);
    var isQuestion = false;
    var isYelling = true;
    var hasLetter = false;

    if (tmp.len > 0) {
        for (tmp) |c| {
            if (!hasLetter) {
                hasLetter = std.ascii.isAlphabetic(c);
            }

            if (c == '?') {
                isQuestion = true;
            } else if (isQuestion and !std.ascii.isWhitespace(c)) {
                isQuestion = false;
            }

            if (c != std.ascii.toUpper(c)) {
                isYelling = false;
            }
        }

        isYelling = isYelling and hasLetter;

        if (isYelling and isQuestion) {
            return "Calm down, I know what I'm doing!";
        } else if (isQuestion) {
            return "Sure.";
        } else if (isYelling and hasLetter) {
            return "Whoa, chill out!";
        } else {
            return "Whatever.";
        }
    }

    return "Fine. Be that way!";
}