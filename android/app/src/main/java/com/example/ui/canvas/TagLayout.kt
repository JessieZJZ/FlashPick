package com.example.ui.canvas

import androidx.compose.ui.geometry.Rect
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Where a tag sits relative to its box. Kept between frames so tags don't hop around. */
internal enum class TagSlot {
    Above, Below, Inside,
    BadgeAbove, BadgeBelow,
    BadgeTopLeft, BadgeTopRight, BadgeBottomLeft, BadgeBottomRight, BadgeCentre
}

/** One candidate's box on screen and the measured widths of its full and compact tags. */
internal data class TagLayoutItem(
    val id: String,
    val box: Rect,
    val fullWidth: Float,
    val compactWidth: Float
)

internal data class TagLayoutMetrics(
    val containerWidth: Float,
    val containerHeight: Float,
    val tagHeight: Float,
    val margin: Float,
    val gap: Float,
    val inset: Float
)

/**
 * [overlapsOthers] is true when the tag had to be put on top of another tag (only the
 * focused or dragged tag does that). Such a spot is not kept on the next pass.
 */
internal data class TagPlacement(
    val x: Int,
    val y: Int,
    val compact: Boolean,
    val slot: TagSlot,
    val overlapsOthers: Boolean = false
)

/**
 * Places one tag per candidate, without overlap where possible, and keeps tags still while
 * the user works on one box.
 *
 * 1. Every unfocused tag that sat cleanly in a full spot last time keeps that spot if it is
 *    still free (in number order).
 * 2. The other unfocused tags, then the focused tag last, try their previous full spot, a
 *    full chip above, below, then inside their box; unfocused ones fall back to a small "#n"
 *    badge (above, below, then inside the box's corners or centre).
 *
 * The focused tag is placed after all others, so focusing or dragging a box never pushes
 * another tag away or shrinks it to its number. It is always full: when every full spot is
 * taken it overlaps (it is drawn on top). The tag of the box being dragged ([draggingId])
 * ignores the other tags entirely and keeps its side of the box, so it follows the finger
 * instead of flipping above and below.
 */
internal fun layoutCandidateTags(
    items: List<TagLayoutItem>,
    focusedId: String?,
    draggingId: String?,
    previous: Map<String, TagPlacement>,
    metrics: TagLayoutMetrics
): Map<String, TagPlacement> {
    val m = metrics
    val placed = mutableListOf<Rect>()
    val result = LinkedHashMap<String, TagPlacement>(items.size)
    val order = items.filter { it.id != focusedId } + items.filter { it.id == focusedId }

    fun clampX(x: Float, width: Float): Float {
        val maxX = (m.containerWidth - width - m.margin).coerceAtLeast(m.margin)
        return x.coerceIn(m.margin, maxX)
    }

    fun clampY(y: Float): Float {
        val maxY = (m.containerHeight - m.tagHeight - m.margin).coerceAtLeast(m.margin)
        return y.coerceIn(m.margin, maxY)
    }

    fun rectAt(x: Float, y: Float, width: Float): Rect {
        val cx = clampX(x, width)
        val cy = clampY(y)
        return Rect(cx, cy, cx + width, cy + m.tagHeight)
    }

    fun aboveAndBelow(box: Rect, width: Float, above: TagSlot, below: TagSlot): List<Pair<TagSlot, Rect>> {
        val x = clampX(box.left, width)
        val aboveY = box.top - m.tagHeight - m.gap
        val belowY = box.bottom + m.gap
        return buildList {
            if (aboveY >= m.margin) add(above to Rect(x, aboveY, x + width, aboveY + m.tagHeight))
            if (belowY + m.tagHeight <= m.containerHeight - m.margin) {
                add(below to Rect(x, belowY, x + width, belowY + m.tagHeight))
            }
        }
    }

    fun fullSpots(item: TagLayoutItem): List<Pair<TagSlot, Rect>> =
        aboveAndBelow(item.box, item.fullWidth, TagSlot.Above, TagSlot.Below) +
            (TagSlot.Inside to rectAt(item.box.left + m.inset, item.box.top + m.inset, item.fullWidth))

    fun badgeSpots(item: TagLayoutItem): List<Pair<TagSlot, Rect>> {
        val box = item.box
        val w = item.compactWidth
        val left = box.left + m.inset
        val right = box.right - w - m.inset
        val top = box.top + m.inset
        val bottom = box.bottom - m.tagHeight - m.inset
        return aboveAndBelow(box, w, TagSlot.BadgeAbove, TagSlot.BadgeBelow) + listOf(
            TagSlot.BadgeTopLeft to rectAt(left, top, w),
            TagSlot.BadgeTopRight to rectAt(right, top, w),
            TagSlot.BadgeBottomLeft to rectAt(left, bottom, w),
            TagSlot.BadgeBottomRight to rectAt(right, bottom, w),
            TagSlot.BadgeCentre to rectAt(box.center.x - w / 2f, box.center.y - m.tagHeight / 2f, w)
        )
    }

    fun Rect.isFree(): Boolean = placed.none { it.overlaps(this) }

    fun place(id: String, spot: Pair<TagSlot, Rect>, compact: Boolean) {
        val (slot, rect) = spot
        val overlaps = !rect.isFree()
        placed += rect
        result[id] = TagPlacement(
            x = rect.left.roundToInt(),
            y = rect.top.roundToInt(),
            compact = compact,
            slot = slot,
            overlapsOthers = overlaps
        )
    }

    // Pass 1: unfocused tags keep last frame's clean full spots.
    order.forEach { item ->
        if (item.id == focusedId || item.id == draggingId) return@forEach
        val prev = previous[item.id] ?: return@forEach
        if (prev.compact || prev.overlapsOthers) return@forEach
        val spot = fullSpots(item).firstOrNull { it.first == prev.slot } ?: return@forEach
        if (spot.second.isFree()) place(item.id, spot, compact = false)
    }

    // Pass 2: everything else.
    order.forEach { item ->
        if (item.id in result) return@forEach
        val full = fullSpots(item)
        if (item.id == draggingId) {
            val prevSlot = previous[item.id]?.takeIf { !it.compact }?.slot
            place(item.id, full.firstOrNull { it.first == prevSlot } ?: full.first(), compact = false)
            return@forEach
        }
        val prevFull = previous[item.id]?.takeIf { !it.compact && !it.overlapsOthers }?.slot
        val freeFull = full.firstOrNull { it.first == prevFull && it.second.isFree() }
            ?: full.firstOrNull { it.second.isFree() }
        when {
            freeFull != null -> place(item.id, freeFull, compact = false)
            item.id == focusedId -> place(item.id, full.first(), compact = false)
            else -> {
                val badges = badgeSpots(item)
                // Prefer a free spot; when every spot is taken, the one that covers the least.
                val spot = badges.firstOrNull { it.second.isFree() }
                    ?: badges.minBy { (_, rect) -> placed.sumOf { it.overlapArea(rect).toDouble() } }
                place(item.id, spot, compact = true)
            }
        }
    }
    return result
}

private fun Rect.overlapArea(other: Rect): Float {
    val w = min(right, other.right) - max(left, other.left)
    val h = min(bottom, other.bottom) - max(top, other.top)
    return if (w > 0f && h > 0f) w * h else 0f
}
