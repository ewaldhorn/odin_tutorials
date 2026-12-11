pub fn isPangram(str: []const u8) bool {
    var counter = [_]u8{0} ** 26;
    
    
    if (str.len < 26) {
        // don't bother, this will never work
        return false;
    }

    const diff : u8 = 'a' - 'A';

    for (str) |c| {
        switch (c) {
            'a'...'z' => {
                counter[c - 'a'] += 1;
            },
            'A'...'Z' => {
                counter[c + diff - 'a'] += 1;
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