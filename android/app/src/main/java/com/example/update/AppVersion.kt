package com.example.update

/**
 * Dotted version strings such as "1.2", "1.2.0" or "1.2.0-beta" compared number by number.
 *
 * Missing trailing parts count as 0 ("1.2" == "1.2.0"), and anything after the first
 * '-', '+' or space (pre-release / build tags) is ignored. A part that is not a number
 * uses its leading digits, or 0 when it has none.
 */
object AppVersion {

    fun parse(version: String): List<Int> {
        val core = version.trim().split('-', '+', ' ').first()
        if (core.isEmpty()) return emptyList()
        return core.split('.').map { part ->
            part.takeWhile { it.isDigit() }.take(9).toIntOrNull() ?: 0
        }
    }

    /** Negative when [a] is older than [b], 0 when equal, positive when newer. */
    fun compare(a: String, b: String): Int {
        val left = parse(a)
        val right = parse(b)
        for (i in 0 until maxOf(left.size, right.size)) {
            val diff = left.getOrElse(i) { 0 } - right.getOrElse(i) { 0 }
            if (diff != 0) return diff
        }
        return 0
    }

    /** True when [version] names a real version: blank and all-zero values ("0", "0.0") mean "not set". */
    fun isSet(version: String): Boolean = parse(version).any { it > 0 }
}
