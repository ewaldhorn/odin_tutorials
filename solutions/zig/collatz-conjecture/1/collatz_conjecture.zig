pub const ComputationError = error{IllegalArgument};

// ---------------------------------------------------------------------- steps
pub fn steps(number: usize) anyerror!usize {
    var total: usize = 0;
    // numbers less than 1 are pointless to process
    if (number < 1) {
        return ComputationError.IllegalArgument;
    } else {
        var tmp = number;

        while (tmp > 1) {
            total += 1;

            if (tmp % 2 == 0) {
                tmp = tmp / 2;
            } else {
                tmp = (tmp * 3) + 1;
            }
        }
    }

    return total;
}