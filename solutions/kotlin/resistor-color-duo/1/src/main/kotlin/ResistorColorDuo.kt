object ResistorColorDuo {

    fun value(vararg colors: Color): Int {
        return colors.take(2).joinToString(separator = "") { "${it.ordinal}" }.toInt()
    }
}
