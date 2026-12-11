pub fn squareOfSum(number: usize) usize {
    var result: usize = 0;

    for (1..number+1) |n| {
        result += n;
    }

    return result * result;
}

pub fn sumOfSquares(number: usize) usize {
    var result: usize = 0;

    var n : usize = 1;

    while (n <= number) : (n += 1) {
        result += n * n;
    }

    return result;
}

pub fn differenceOfSquares(number: usize) usize {
    return squareOfSum(number) - sumOfSquares(number);
}