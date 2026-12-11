const std = @import("std");

pub fn isArmstrongNumber(num: u128) bool {
    if (num < 10) {
        return true; // 0..9 are Armstrong numbers
    } else if (num < 100) {
        return false; // 10..99 are not Armstrong numbers
    }

    // we have a potential number

    // first determine how many digits we have.
    var digits : u128 = 0;
    var source = num;
    while (source > 0) {
        digits += 1;
        source = source / 10;
    }

    // now that we know how many digits we have, we can continue
    source = num; // reset to num
    var goal : u128 = 0;

    // loop through the number, getting one digit at a time using modulus (remainder)
    // then finally divide by 10 to get to the next digit
    while (source > 0) {
        const leftOver = source % 10;
        // std.debug.print("Working with {d}\n", .{leftOver});
        goal = goal + std.math.pow(u128, leftOver, digits);
        source = source / 10;
    }

    return goal == num;
}