pub fn isValidIsbn10(s: []const u8) bool {
    var tally: usize = 0;
    var pos: usize = 0;

    for (s) |c| {
        // std.debug.print("'{c}' {d}\n", .{ c, pos });
        switch (c) {
            '0' => {
                pos += 1;
            },
            '1' => {
                tally += 10 - pos;
                pos += 1;
            },
            '2' => {
                tally += 2 * (10 - pos);
                pos += 1;
            },
            '3' => {
                tally += 3 * (10 - pos);
                pos += 1;
            },
            '4' => {
                tally += 4 * (10 - pos);
                pos += 1;
            },
            '5' => {
                tally += 5 * (10 - pos);
                pos += 1;
            },
            '6' => {
                tally += 6 * (10 - pos);
                pos += 1;
            },
            '7' => {
                tally += 7 * (10 - pos);
                pos += 1;
            },
            '8' => {
                tally += 8 * (10 - pos);
                pos += 1;
            },
            '9' => {
                tally += 9 * (10 - pos);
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