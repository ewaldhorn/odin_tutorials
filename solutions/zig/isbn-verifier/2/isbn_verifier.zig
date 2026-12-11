pub fn isValidIsbn10(s: []const u8) bool {
    var tally: usize = 0;
    var pos: usize = 0;

    for (s) |c| {
        // std.debug.print("'{c}' {} {d}\n", .{ c, c, pos });
        switch (c) {
            '0'...'9' => {
                tally += (c - '0') * (10 - pos);
                pos += 1;
            },
            '-' => continue,
            else => {
                if (pos != 9) {
                    return false;
                } else {
                    if (c == 'X') {
                        tally += 10;
                        pos += 1;
                    }
                }
            },
        }
    }

    // don't bother doing check digit if the ISBN code isn't 10 characters long
    return (pos == 10) and tally % 11 == 0;
}