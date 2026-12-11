const std = @import("std");

pub fn twoFer(buffer: []u8, name: ?[]const u8) anyerror![]u8 {
    if (name) |n| {
        const answer = try std.fmt.bufPrint(buffer, "One for {s}, one for me.", .{n});
        return answer;
    } else {
        const answer = try std.fmt.bufPrint(buffer, "One for {s}, one for me.", .{"you"});
        return answer;
    }
}
