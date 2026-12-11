class DifferenceOfSquaresCalculator {

    int computeSquareOfSumTo(int input) {
        int tmp = 0;

        for (int i = 1; i <= input; i++) {
            tmp += i;
        }

        return tmp * tmp;
    }

    int computeSumOfSquaresTo(int input) {
        int tmp = 0;
        for (int i = 1; i <= input; i++) {
            tmp += (i*i);
        }
        
        return tmp;
    }

    int computeDifferenceOfSquares(int input) {
        return Math.abs(computeSumOfSquaresTo(input) - computeSquareOfSumTo(input));
    }

}
