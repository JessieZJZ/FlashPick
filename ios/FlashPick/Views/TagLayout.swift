import CoreGraphics
import Foundation

/// Where a tag sits relative to its box. Kept between frames so tags don't hop around.
enum TagSlot: Equatable {
    case above, below, inside
    case badgeAbove, badgeBelow
    case badgeTopLeft, badgeTopRight, badgeBottomLeft, badgeBottomRight, badgeCentre
}

/// One candidate's box on screen and the measured widths of its full and compact tags.
struct TagLayoutItem {
    let id: UUID
    let box: CGRect
    let fullWidth: CGFloat
    let compactWidth: CGFloat
}

struct TagLayoutMetrics {
    var containerSize: CGSize
    var tagHeight: CGFloat = 30
    var margin: CGFloat = 6
    var gap: CGFloat = 6
    var inset: CGFloat = 3
}

/// `overlapsOthers` is true when the tag had to be put on top of another tag (only the
/// focused or dragged tag does that). Such a spot is not kept on the next pass.
struct TagPlacement: Equatable {
    let origin: CGPoint
    let compact: Bool
    let slot: TagSlot
    var overlapsOthers: Bool = false
}

/// Last frame's tag spots. A class so the view can update it while it lays out, without
/// triggering another render.
final class TagLayoutMemory {
    var previous: [UUID: TagPlacement] = [:]
}

/// Places one tag per candidate, without overlap where possible, and keeps tags still while
/// the user works on one box (same rules as Android `layoutCandidateTags`).
///
/// 1. Every unfocused tag that sat cleanly in a full spot last time keeps that spot if it is
///    still free (in number order).
/// 2. The other unfocused tags, then the focused tag last, try their previous full spot, a
///    full chip above, below, then inside their box; unfocused ones fall back to a small "#n"
///    badge (above, below, then inside the box's corners or centre).
///
/// The focused tag is placed after all others, so focusing or dragging a box never pushes
/// another tag away or shrinks it to its number. It is always full: when every full spot is
/// taken it overlaps (it is drawn on top). The tag of the box being dragged (`draggingId`)
/// ignores the other tags entirely and keeps its side of the box, so it follows the finger
/// instead of flipping above and below.
func layoutCandidateTags(
    items: [TagLayoutItem],
    focusedId: UUID?,
    draggingId: UUID?,
    previous: [UUID: TagPlacement],
    metrics m: TagLayoutMetrics
) -> [UUID: TagPlacement] {
    var placed: [CGRect] = []
    var result: [UUID: TagPlacement] = [:]
    let order = items.filter { $0.id != focusedId } + items.filter { $0.id == focusedId }
    let width = m.containerSize.width
    let height = m.containerSize.height

    func clampX(_ x: CGFloat, _ w: CGFloat) -> CGFloat {
        min(max(x, m.margin), max(m.margin, width - w - m.margin))
    }
    func clampY(_ y: CGFloat) -> CGFloat {
        min(max(y, m.margin), max(m.margin, height - m.tagHeight - m.margin))
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) -> CGRect {
        CGRect(x: clampX(x, w), y: clampY(y), width: w, height: m.tagHeight)
    }
    func aboveAndBelow(_ box: CGRect, _ w: CGFloat, _ above: TagSlot, _ below: TagSlot) -> [(TagSlot, CGRect)] {
        let x = clampX(box.minX, w)
        let aboveY = box.minY - m.tagHeight - m.gap
        let belowY = box.maxY + m.gap
        var list: [(TagSlot, CGRect)] = []
        if aboveY >= m.margin { list.append((above, CGRect(x: x, y: aboveY, width: w, height: m.tagHeight))) }
        if belowY + m.tagHeight <= height - m.margin {
            list.append((below, CGRect(x: x, y: belowY, width: w, height: m.tagHeight)))
        }
        return list
    }
    func fullSpots(_ item: TagLayoutItem) -> [(TagSlot, CGRect)] {
        aboveAndBelow(item.box, item.fullWidth, .above, .below)
            + [(.inside, rect(item.box.minX + m.inset, item.box.minY + m.inset, item.fullWidth))]
    }
    func badgeSpots(_ item: TagLayoutItem) -> [(TagSlot, CGRect)] {
        let box = item.box
        let w = item.compactWidth
        let left = box.minX + m.inset
        let right = box.maxX - w - m.inset
        let top = box.minY + m.inset
        let bottom = box.maxY - m.tagHeight - m.inset
        return aboveAndBelow(box, w, .badgeAbove, .badgeBelow) + [
            (.badgeTopLeft, rect(left, top, w)),
            (.badgeTopRight, rect(right, top, w)),
            (.badgeBottomLeft, rect(left, bottom, w)),
            (.badgeBottomRight, rect(right, bottom, w)),
            (.badgeCentre, rect(box.midX - w / 2, box.midY - m.tagHeight / 2, w)),
        ]
    }
    func isFree(_ r: CGRect) -> Bool { !placed.contains { $0.intersects(r) } }
    func overlapArea(_ r: CGRect) -> CGFloat {
        placed.reduce(0) { total, p in
            let i = p.intersection(r)
            return i.isNull ? total : total + i.width * i.height
        }
    }
    func place(_ id: UUID, _ spot: (TagSlot, CGRect), compact: Bool) {
        let overlaps = !isFree(spot.1)
        placed.append(spot.1)
        result[id] = TagPlacement(origin: spot.1.origin, compact: compact, slot: spot.0, overlapsOthers: overlaps)
    }

    // Pass 1: unfocused tags keep last frame's clean full spots.
    for item in order where item.id != focusedId && item.id != draggingId {
        guard let prev = previous[item.id], !prev.compact, !prev.overlapsOthers,
              let spot = fullSpots(item).first(where: { $0.0 == prev.slot }),
              isFree(spot.1) else { continue }
        place(item.id, spot, compact: false)
    }

    // Pass 2: everything else.
    for item in order where result[item.id] == nil {
        let full = fullSpots(item)
        if item.id == draggingId {
            let prevSlot = previous[item.id].flatMap { $0.compact ? nil : $0.slot }
            place(item.id, full.first(where: { $0.0 == prevSlot }) ?? full[0], compact: false)
            continue
        }
        let prevFull = previous[item.id].flatMap { ($0.compact || $0.overlapsOthers) ? nil : $0.slot }
        if let spot = full.first(where: { $0.0 == prevFull && isFree($0.1) }) ?? full.first(where: { isFree($0.1) }) {
            place(item.id, spot, compact: false)
        } else if item.id == focusedId {
            place(item.id, full[0], compact: false)
        } else {
            let badges = badgeSpots(item)
            // Prefer a free spot; when every spot is taken, the one that covers the least.
            let spot = badges.first(where: { isFree($0.1) })
                ?? badges.min { overlapArea($0.1) < overlapArea($1.1) }!
            place(item.id, spot, compact: true)
        }
    }
    return result
}
