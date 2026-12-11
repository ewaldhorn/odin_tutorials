const std = @import("std");

pub fn isPangram(str: []const u8) bool {
    var counter = [_]u8{0} ** 26;
    
    
    if (str.len < 26) {
        // don't bother, this will never work
        return false;
    }

    for (str) |c| {
        switch (std.ascii.toLower(c)) {
            'a'...'z' => {
                counter[std.ascii.toLower(c) - 'a'] += 1;
            },
            else => continue
        }
    }

    var answer = true;

    for (counter) |v| {
        answer = answer and (v >= 1);
    }

    return answer;
}