object Darts {

    fun score(x: Number, y: Number): Int {

        val inInner = ((x.toDouble() * x.toDouble()) + (y.toDouble() * y.toDouble()) - (1 * 1)) <= 0.0
        val inMiddle = ((x.toDouble() * x.toDouble()) + (y.toDouble() * y.toDouble()) - (5 * 5)) <= 0.0
        val inOuter = ((x.toDouble() * x.toDouble()) + (y.toDouble() * y.toDouble()) - (10 * 10)) <= 0.0

        if (inInner) return 10
        if (inMiddle) return 5
        if (inOuter) return 1

        return 0
    }
}
