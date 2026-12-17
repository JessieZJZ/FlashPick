package com.example.ui.canvas

import androidx.compose.ui.geometry.Rect
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TagLayoutTest {

    private val metrics = TagLayoutMetrics(
        containerWidth = 1000f,
        containerHeight = 1000f,
        tagHeight = 30f,
        margin = 6f,
        gap = 6f,
        inset = 3f
    )

    private fun item(id: String, left: Float, top: Float, size: Float = 100f, width: Float = 200f) =
        TagLayoutItem(id, Rect(left, top, left + size, top + size), fullWidth = width, compactWidth = 34f)

    /** Runs the layout frame by frame, feeding each frame's result into the next. */
    private class Session(val metrics: TagLayoutMetrics) {
        var previous: Map<String, TagPlacement> = emptyMap()
        fun frame(items: List<TagLayoutItem>, focused: String? = null, dragging: String? = null): Map<String, TagPlacement> =
            layoutCandidateTags(items, focused, dragging, previous, metrics).also { previous = it }
    }

    @Test
    fun separateBoxesGetFullTagsAbove() {
        val result = Session(metrics).frame(listOf(item("1", 100f, 200f), item("2", 500f, 200f)))
        assertEquals(TagSlot.Above, result.getValue("1").slot)
        assertEquals(TagSlot.Above, result.getValue("2").slot)
        assertFalse(result.values.any { it.compact })
    }

    /** Four boxes piled up: tags go above, below, inside, then a "#n" badge. */
    private val pile = listOf(
        item("1", 100f, 200f), item("2", 150f, 200f), item("3", 120f, 210f), item("4", 110f, 205f)
    )

    @Test
    fun crowdedNeighboursMoveBelowThenInsideThenShrink() {
        val result = Session(metrics).frame(pile)
        assertEquals(TagSlot.Above, result.getValue("1").slot)
        assertEquals(TagSlot.Below, result.getValue("2").slot)
        assertEquals(TagSlot.Inside, result.getValue("3").slot)
        assertTrue(result.getValue("4").compact)
    }

    @Test
    fun draggingABoxAcrossOthersLeavesTheirTagsUntouched() {
        val session = Session(metrics)
        val still = listOf(item("1", 100f, 200f), item("2", 400f, 200f), item("3", 700f, 200f),
            item("4", 100f, 500f), item("5", 400f, 500f), item("6", 700f, 500f))
        val before = session.frame(still + item("7", 100f, 800f))

        // Focus #7 and drag it through every other box, row by row.
        session.frame(still + item("7", 100f, 800f), focused = "7")
        var y = 800f
        while (y >= 150f) {
            var x = 50f
            while (x <= 750f) {
                val frame = session.frame(still + item("7", x, y), focused = "7", dragging = "7")
                still.forEach { s -> assertEquals("tag ${s.id} moved while dragging #7 to ($x,$y)", before[s.id], frame[s.id]) }
                assertFalse(frame.getValue("7").compact)
                x += 25f
            }
            y -= 25f
        }
    }

    @Test
    fun draggedTagKeepsItsSideInsteadOfFlipping() {
        val session = Session(metrics)
        val other = item("1", 300f, 300f)
        session.frame(listOf(other, item("2", 300f, 700f)), focused = "2")
        // Drag #2 up so its "above" spot runs straight into #1's tag and then past it.
        var y = 700f
        while (y > 100f) {
            val frame = session.frame(listOf(other, item("2", 300f, y)), focused = "2", dragging = "2")
            assertEquals(TagSlot.Above, frame.getValue("2").slot)
            y -= 10f
        }
    }

    @Test
    fun droppingOnTopOfAnotherTagKeepsTheOtherTagFull() {
        val session = Session(metrics)
        val a = item("1", 300f, 300f)
        session.frame(listOf(a, item("2", 300f, 700f)), focused = "2")
        // Drop #2 right next to #1, so both tags want the same spot above.
        val dropped = item("2", 320f, 310f)
        session.frame(listOf(a, dropped), focused = "2", dragging = "2")
        val afterDrop = session.frame(listOf(a, dropped), focused = "2")
        assertEquals(TagSlot.Above, afterDrop.getValue("1").slot)
        assertFalse(afterDrop.getValue("1").compact)
        assertFalse("focused tag stays full", afterDrop.getValue("2").compact)

        // Tapping empty space to unfocus: #1 still keeps its spot; #2 makes way.
        val unfocused = session.frame(listOf(a, dropped))
        assertEquals(afterDrop.getValue("1"), unfocused.getValue("1"))
        assertFalse(unfocused.getValue("2").overlapsOthers)
    }

    @Test
    fun focusingACompactTagExpandsItWithoutMovingNeighbours() {
        val session = Session(metrics)
        val before = session.frame(pile)
        assertTrue(before.getValue("4").compact)
        val focused = session.frame(pile, focused = "4")
        assertFalse(focused.getValue("4").compact)
        listOf("1", "2", "3").forEach { assertEquals(before.getValue(it), focused.getValue(it)) }
    }

    @Test
    fun tagSpaceFreedByDeletionIsReused() {
        val session = Session(metrics)
        assertTrue(session.frame(pile).getValue("4").compact)
        val after = session.frame(pile.filter { it.id != "3" })
        assertFalse(after.getValue("4").compact)
    }
}
