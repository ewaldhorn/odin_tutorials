const std = @import("std");

pub fn isValid(s: []const u8) bool {
    if (s.len > 1) {
        // only bother if we have a potential number
        var total: u64 = 0;

        var pos: u8 = 1; // need to start from the right, working backwards, ignoring spaces
        var idx = s.len; // need to work through all characters, including spaces
        var digits: u8 = 0;

        while (idx != 0) {
            idx -= 1;
            const c = s[idx];
            if ((c < '0' or c > '9') and c != ' ') {
                return false;
            }

            if (c != ' ') {
                if (pos % 2 == 0) {
                    total += if ((c - '0') * 2 > 9) ((c - '0') * 2) - 9 else (c - '0') * 2;
                } else {
                    total += c - '0';
                }
                // we have a digit
                digits += 1;

                // increment our digit position
                pos += 1;
            }
        }

        return total % 10 == 0 and digits > 1;
    } else {
        return false;
    }
}