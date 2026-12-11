object Hamming {

    fun compute(leftStrand: String, rightStrand: String): Int {
        if (leftStrand.length != rightStrand.length) {
            throw IllegalArgumentException("left and right strands must be of equal length")
        }

        var hamm = 0

        if (leftStrand.length > 0) {

        for (i in 0..leftStrand.length-1) {
            if (leftStrand[i] != rightStrand[i]) {
                hamm++
            }
        }
    }

        return hamm
    }
}
