import SwiftUI

private enum CanvasDragTarget {
    case move(UUID)
    case resize(UUID, ResizeHandle)
    case empty
}

private struct AdaptiveStrokeMetrics {
    let bracketWidth: CGFloat
    let hairlineWidth: CGFloat
    let glowWidth: CGFloat
    let bracketLength: CGFloat
    let cornerRadius: CGFloat
    let outwardPad: CGFloat
}

struct InteractiveDecisionCanvasView: View {
    let image: UIImage
    let candidates: [CandidateOption]
    let focusedCandidateId: UUID?
    let phase: DecisionPhase
    let onFocusCandidate: (UUID) -> Void
    let onClearFocus: () -> Void
    let onAddManualCandidate: (CGFloat, CGFloat) -> Void
    let onMoveCandidate: (UUID, CGFloat, CGFloat) -> Void
    let onResizeCandidate: (UUID, ResizeHandle, CGFloat, CGFloat) -> Void
    let onRequestRename: (CandidateOption) -> Void
    let onRemoveCandidate: (UUID) -> Void
    let onReturnToEditFromLocked: (UUID?) -> Void

    @State private var dragTarget: CanvasDragTarget? = nil
    @State private var lastDragLocation: CGPoint? = nil
    @State private var isDragging: Bool = false
    /// Measured tag widths so tags can be clamped inside the canvas (Android `onSizeChanged`).
    @State private var tagWidths: [String: CGFloat] = [:]

    /// Same role as Android `viewConfiguration.touchSlop` (~8dp): one threshold for drag vs tap.
    private let touchSlop: CGFloat = 8

    private var needsAnimation: Bool {
        switch phase {
        case .scanning, .lockedResult: return true
        default: return false
        }
    }

    private var orderedCandidates: [CandidateOption] {
        guard let focused = focusedCandidateId else { return candidates }
        return candidates.filter { $0.id != focused } + candidates.filter { $0.id == focused }
    }

    var body: some View {
        GeometryReader { geo in
            let imageRect = computeFitRect(container: geo.size, imageSize: image.size)

            ZStack(alignment: .topLeading) {
                // 1. Photo
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)

                // 2. Vector Neon Overlay + Unified Drag/Resize/Tap Gesture.
                // Driven by TimelineView: Canvas content is not animatable, so a
                // withAnimation(repeatForever) on @State would just jump to the end value.
                TimelineView(.animation(paused: !needsAnimation)) { timeline in
                    let elapsed = timeline.date.timeIntervalSinceReferenceDate
                    let scanProgress = Self.scanProgress(at: elapsed)
                    let pulseProgress = Self.pulseProgress(at: elapsed)
                    Canvas { ctx, _ in
                        guard imageRect.width > 0, imageRect.height > 0 else { return }

                        switch phase {
                        case .scanning:
                            drawScanningBeam(ctx: &ctx, imageRect: imageRect, progress: scanProgress)

                        case .readyToDraw:
                            for option in orderedCandidates {
                                let rect = mapBox(option.box, in: imageRect)
                                let isFocused = option.id == focusedCandidateId
                                let metrics = adaptiveMetrics(for: rect, emphasis: isFocused)
                                let displayRect = isFocused ? expandClamped(rect, by: metrics.outwardPad * 0.5, bounds: imageRect) : rect
                                drawCandidateFrame(
                                    ctx: &ctx,
                                    rect: displayRect,
                                    color: isFocused ? FlashPickColors.neonVolt : FlashPickColors.electricCyan,
                                    fillAlpha: isFocused ? 0.08 : 0.05,
                                    metrics: metrics,
                                    glow: isFocused
                                )
                                if isFocused {
                                    drawResizeHandles(ctx: &ctx, rect: rect, accent: FlashPickColors.neonVolt)
                                }
                            }

                        case let .drawing(activeIndex, _):
                            ctx.fill(Path(imageRect), with: .color(Color.black.opacity(0.34)))
                            for (idx, option) in candidates.enumerated() {
                                let rect = mapBox(option.box, in: imageRect)
                                let isActive = idx == activeIndex
                                let metrics = adaptiveMetrics(for: rect, emphasis: isActive)
                                let displayRect = isActive ? expandClamped(rect, by: metrics.outwardPad, bounds: imageRect) : rect
                                drawCandidateFrame(
                                    ctx: &ctx,
                                    rect: displayRect,
                                    color: isActive ? FlashPickColors.neonVolt : FlashPickColors.electricCyan.opacity(0.3),
                                    fillAlpha: isActive ? 0.10 : 0.02,
                                    metrics: metrics,
                                    glow: isActive
                                )
                            }

                        case let .lockedResult(winnerId):
                            if let winner = candidates.first(where: { $0.id == winnerId }) {
                                let rawRect = mapBox(winner.box, in: imageRect)
                                let metrics = adaptiveMetrics(for: rawRect, emphasis: true)
                                let displayRect = expandClamped(rawRect, by: metrics.outwardPad, bounds: imageRect)

                                drawSpotlightScrim(ctx: &ctx, cutout: displayRect, bounds: imageRect)

                                let pulseOut = metrics.bracketWidth + 2 + pulseProgress * 14
                                let pulseRect = displayRect.insetBy(dx: -pulseOut, dy: -pulseOut)
                                ctx.stroke(
                                    Path(roundedRect: pulseRect, cornerRadius: metrics.cornerRadius + 4),
                                    with: .color(FlashPickColors.cyberMagenta.opacity((1 - pulseProgress) * 0.8)),
                                    lineWidth: min(2, metrics.bracketWidth)
                                )

                                drawCandidateFrame(
                                    ctx: &ctx,
                                    rect: displayRect,
                                    color: FlashPickColors.neonVolt,
                                    fillAlpha: 0.02,
                                    metrics: metrics,
                                    glow: true
                                )
                            }

                        case .viewfinder:
                            break
                        }
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            handleDragChanged(value: value, imageRect: imageRect)
                        }
                        .onEnded { value in
                            handleDragEnded(value: value, imageRect: imageRect)
                        }
                )

                // 3. Interactive Tags (Tap text to rename, tap × ONLY to delete)
                if imageRect.width > 0, imageRect.height > 0 {
                    tagOverlay(containerSize: geo.size, imageRect: imageRect)
                }
            }
            .onPreferenceChange(TagWidthPreferenceKey.self) { widths in
                tagWidths.merge(widths) { _, new in new }
            }
        }
    }

    /// Android: tween(1750ms, Linear), RepeatMode.Reverse.
    private static func scanProgress(at elapsed: TimeInterval) -> CGFloat {
        let period = 1.75
        let phase = elapsed.truncatingRemainder(dividingBy: period * 2) / period
        return CGFloat(phase <= 1 ? phase : 2 - phase)
    }

    /// Android: tween(1200ms, FastOutSlowInEasing), RepeatMode.Restart.
    private static func pulseProgress(at elapsed: TimeInterval) -> CGFloat {
        let t = elapsed.truncatingRemainder(dividingBy: 1.2) / 1.2
        return CGFloat(fastOutSlowIn(t))
    }

    /// cubic-bezier(0.4, 0, 0.2, 1), solved for y at x = t.
    private static func fastOutSlowIn(_ t: Double) -> Double {
        let p1x = 0.4, p1y = 0.0, p2x = 0.2, p2y = 1.0
        func bezier(_ s: Double, _ a: Double, _ b: Double) -> Double {
            let inv = 1 - s
            return 3 * inv * inv * s * a + 3 * inv * s * s * b + s * s * s
        }
        var lo = 0.0, hi = 1.0, s = t
        for _ in 0..<20 {
            s = (lo + hi) / 2
            if bezier(s, p1x, p2x) < t { lo = s } else { hi = s }
        }
        return bezier(s, p1y, p2y)
    }

    private func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), max(lower, upper))
    }

    private struct TagPlacement {
        let origin: CGPoint
        let compact: Bool
    }

    /// Places one tag per candidate without overlap where possible (same rules as Android
    /// `layoutCandidateTags`): focused first, then by number; a full chip above, then below,
    /// then inside the box; on collision a small "#n" badge in the same spots. Only the
    /// inside-corner badge may still overlap.
    private func layoutTags(containerSize: CGSize, imageRect: CGRect) -> [UUID: TagPlacement] {
        let tagHeight: CGFloat = 30
        let margin: CGFloat = 6
        let gap: CGFloat = 6
        let inset: CGFloat = 3
        var placed: [CGRect] = []
        var result: [UUID: TagPlacement] = [:]

        func clampY(_ y: CGFloat) -> CGFloat {
            clamp(y, margin, containerSize.height - tagHeight - margin)
        }
        func spots(for box: CGRect, width: CGFloat) -> [CGRect] {
            let x = clamp(box.minX, margin, containerSize.width - width - margin)
            var list: [CGRect] = []
            let above = box.minY - tagHeight - gap
            let below = box.maxY + gap
            if above >= margin { list.append(CGRect(x: x, y: above, width: width, height: tagHeight)) }
            if below + tagHeight <= containerSize.height - margin {
                list.append(CGRect(x: x, y: below, width: width, height: tagHeight))
            }
            return list
        }
        func inside(_ box: CGRect, width: CGFloat) -> CGRect {
            CGRect(
                x: clamp(box.minX + inset, margin, containerSize.width - width - margin),
                y: clampY(box.minY + inset),
                width: width,
                height: tagHeight
            )
        }
        func free(_ r: CGRect) -> Bool { !placed.contains { $0.intersects(r) } }
        func overlap(_ r: CGRect) -> CGFloat {
            placed.reduce(0) { total, p in
                let i = p.intersection(r)
                return i.isNull ? total : total + i.width * i.height
            }
        }
        // Corners and centre of the box, for the small badge.
        func insideBadgeSpots(_ box: CGRect, width: CGFloat) -> [CGRect] {
            let xs = [box.minX + inset, box.maxX - width - inset]
            let ys = [box.minY + inset, box.maxY - tagHeight - inset]
            var list: [CGRect] = []
            for y in ys { for x in xs {
                list.append(CGRect(
                    x: clamp(x, margin, containerSize.width - width - margin),
                    y: clampY(y), width: width, height: tagHeight))
            } }
            list.append(CGRect(
                x: clamp(box.midX - width / 2, margin, containerSize.width - width - margin),
                y: clampY(box.midY - tagHeight / 2), width: width, height: tagHeight))
            return list
        }

        let priority = candidates.filter { $0.id == focusedCandidateId }
            + candidates.filter { $0.id != focusedCandidateId }
        for option in priority {
            let box = mapBox(option.box, in: imageRect)
            let key = option.id.uuidString
            let fullWidth = tagWidths[key] ?? 128
            let compactWidth = tagWidths["c-" + key] ?? 34
            let fullSpots = spots(for: box, width: fullWidth) + [inside(box, width: fullWidth)]
            var chosen = fullSpots.first(where: free)
            var compact = false
            if chosen == nil, option.id == focusedCandidateId {
                chosen = fullSpots.first
            }
            if chosen == nil {
                compact = true
                let badgeSpots = spots(for: box, width: compactWidth) + insideBadgeSpots(box, width: compactWidth)
                // Prefer a free spot; when every spot is taken, the one that covers the least.
                chosen = badgeSpots.first(where: free) ?? badgeSpots.min { overlap($0) < overlap($1) }
            }
            let rect = chosen ?? inside(box, width: compactWidth)
            placed.append(rect)
            result[option.id] = TagPlacement(origin: CGPoint(x: rect.minX, y: clampY(rect.minY)), compact: compact)
        }
        return result
    }

    @ViewBuilder
    private func tagOverlay(containerSize: CGSize, imageRect: CGRect) -> some View {
        switch phase {
        case .readyToDraw:
            let placements = layoutTags(containerSize: containerSize, imageRect: imageRect)
            ForEach(orderedCandidates) { option in
                let isFocused = option.id == focusedCandidateId
                let accent = isFocused ? FlashPickColors.neonVolt : FlashPickColors.electricCyan
                let key = option.id.uuidString
                let placement = placements[option.id] ?? TagPlacement(origin: .zero, compact: true)

                if placement.compact {
                    // Collides with a neighbour: show only the number. Tapping it focuses the
                    // item, which brings back the full tag (Android parity).
                    Button {
                        onFocusCandidate(option.id)
                    } label: {
                        Text("#\(option.indexNumber)")
                            .font(FlashPickFont.mono(11, weight: .bold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 6)
                            .background(Color(hex: 0x0B101B, alpha: 0.88), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(0.85), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("选中候选项 #\(option.indexNumber) \(option.label)")
                    .fixedSize()
                    .measureTagWidth("c-" + key)
                    .offset(x: placement.origin.x, y: placement.origin.y)
                } else {
                HStack(spacing: 4) {
                    Button {
                        onFocusCandidate(option.id)
                        onRequestRename(option)
                    } label: {
                        HStack(spacing: 4) {
                            Text("#\(option.indexNumber)")
                                .font(FlashPickFont.mono(11, weight: .bold))
                                .foregroundStyle(accent)
                            Text(option.label)
                                .font(FlashPickFont.mono(11))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 104, alignment: .leading)
                                .fixedSize(horizontal: true, vertical: false)
                            if isFocused {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(accent.opacity(0.9))
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑标签名称 #\(option.indexNumber) \(option.label)")

                    Button {
                        onRemoveCandidate(option.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("移除此候选项 #\(option.indexNumber)")
                }
                .padding(.leading, 7)
                .padding(.trailing, 3)
                .padding(.vertical, 2)
                .background(Color(hex: isFocused ? 0x111827 : 0x0B101B, alpha: isFocused ? 0.96 : 0.88), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(isFocused ? 1 : 0.85), lineWidth: isFocused ? 1.5 : 1))
                .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: 6)
                .fixedSize()
                .measureTagWidth(key)
                .offset(x: placement.origin.x, y: placement.origin.y)
                }
            }

        case let .drawing(activeIndex, _):
            if activeIndex < candidates.count {
                let active = candidates[activeIndex]
                let rect = mapBox(active.box, in: imageRect)
                let tagWidth = tagWidths["drawing"] ?? 150
                let tagX = clamp(rect.minX, 10, containerSize.width - tagWidth - 10)
                let tagY = max(10, rect.minY - 32)
                Text("#\(active.indexNumber) \(active.label)")
                    .font(FlashPickFont.mono(12, weight: .bold))
                    .foregroundStyle(FlashPickColors.onNeonVolt)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 160)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 10))
                    .fixedSize()
                    .measureTagWidth("drawing")
                    .offset(x: tagX, y: tagY)
                    .allowsHitTesting(false)
            }

        case let .lockedResult(winnerId):
            if let winner = candidates.first(where: { $0.id == winnerId }) {
                let rect = mapBox(winner.box, in: imageRect)
                let pillWidth = tagWidths["winner"] ?? 186
                let pillHeight: CGFloat = 40
                let placeAbove = (rect.minY - pillHeight - 18) >= 8
                let pillY = placeAbove
                    ? rect.minY - pillHeight - 14
                    : min(rect.maxY + 14, max(8, containerSize.height - pillHeight - 8))
                let pillX = clamp(rect.midX - pillWidth * 0.5, 10, containerSize.width - pillWidth - 10)

                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                    Text("就选这个! \(winner.label)")
                        .font(FlashPickFont.grotesk(14, weight: .bold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 200)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .foregroundStyle(FlashPickColors.onNeonVolt)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.4), radius: 10)
                .fixedSize()
                .measureTagWidth("winner")
                .offset(x: pillX, y: pillY)
                .allowsHitTesting(false)
            }

        default:
            EmptyView()
        }
    }

    // MARK: - Unified Gesture Handling

    private func handleDragChanged(value: DragGesture.Value, imageRect: CGRect) {
        guard imageRect.width > 0, imageRect.height > 0 else { return }
        if case .readyToDraw = phase {
            if dragTarget == nil {
                let start = value.startLocation
                if let focusedId = focusedCandidateId,
                   let focusedOption = candidates.first(where: { $0.id == focusedId }),
                   let handle = hitTestHandle(touch: start, rect: mapBox(focusedOption.box, in: imageRect)) {
                    dragTarget = .resize(focusedId, handle)
                } else if let hit = hitTestCandidate(touch: start, in: imageRect) {
                    onFocusCandidate(hit.id)
                    dragTarget = .move(hit.id)
                } else {
                    dragTarget = .empty
                }
                lastDragLocation = start
                isDragging = false
            }

            let dist = hypot(value.translation.width, value.translation.height)
            if dist > touchSlop { isDragging = true }
            guard isDragging, let prev = lastDragLocation else { return }

            let dnx = (value.location.x - prev.x) / imageRect.width
            let dny = (value.location.y - prev.y) / imageRect.height
            lastDragLocation = value.location

            switch dragTarget {
            case let .move(id):
                onMoveCandidate(id, dnx, dny)
            case let .resize(id, handle):
                onResizeCandidate(id, handle, dnx, dny)
            default:
                break
            }
        }
    }

    private func handleDragEnded(value: DragGesture.Value, imageRect: CGRect) {
        defer {
            dragTarget = nil
            lastDragLocation = nil
            isDragging = false
        }

        let moved = isDragging || hypot(value.translation.width, value.translation.height) > touchSlop

        if case .lockedResult = phase {
            if !moved && imageRect.contains(value.startLocation) {
                let hit = hitTestCandidate(touch: value.startLocation, in: imageRect)
                onReturnToEditFromLocked(hit?.id)
            }
            return
        }

        guard case .readyToDraw = phase else { return }
        if !moved, case .empty = dragTarget {
            if focusedCandidateId != nil {
                onClearFocus()
            } else if imageRect.contains(value.startLocation) {
                let nx = (value.startLocation.x - imageRect.minX) / imageRect.width
                let ny = (value.startLocation.y - imageRect.minY) / imageRect.height
                onAddManualCandidate(nx, ny)
            }
        }
    }

    // MARK: - Geometry & Adaptive Drawing Helpers

    private func computeFitRect(container: CGSize, imageSize: CGSize) -> CGRect {
        guard container.width > 0, container.height > 0, imageSize.width > 0, imageSize.height > 0 else {
            return .zero
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) * 0.5, y: (container.height - h) * 0.5, width: w, height: h)
    }

    private func mapBox(_ box: NormalizedBox, in imageRect: CGRect) -> CGRect {
        CGRect(
            x: imageRect.minX + box.left * imageRect.width,
            y: imageRect.minY + box.top * imageRect.height,
            width: box.width * imageRect.width,
            height: box.height * imageRect.height
        )
    }

    private func adaptiveMetrics(for rect: CGRect, emphasis: Bool) -> AdaptiveStrokeMetrics {
        let minSide = min(rect.width, rect.height)
        let t = min(max((minSide - 22) / 88, 0), 1)
        let lerp: (CGFloat, CGFloat) -> CGFloat = { a, b in a + (b - a) * t }

        let bracketW = emphasis ? lerp(1.35, 3.2) : lerp(1.1, 2.2)
        let hairlineW = emphasis ? lerp(0.75, 1.35) : lerp(0.65, 1.0)
        let glowW = lerp(1.8, 4.2)
        let maxBracket = minSide * (minSide < 44 ? 0.28 : 0.36)
        let bracketLen = min(lerp(6, 22), max(3, maxBracket))
        let cornerR = lerp(4, 10)
        let outwardPad = emphasis ? lerp(3.5, 1.0) : 0
        return AdaptiveStrokeMetrics(
            bracketWidth: bracketW,
            hairlineWidth: hairlineW,
            glowWidth: glowW,
            bracketLength: bracketLen,
            cornerRadius: cornerR,
            outwardPad: outwardPad
        )
    }

    private func expandClamped(_ rect: CGRect, by pad: CGFloat, bounds: CGRect) -> CGRect {
        guard pad > 0 else { return rect }
        let l = max(bounds.minX, rect.minX - pad)
        let t = max(bounds.minY, rect.minY - pad)
        let r = min(bounds.maxX, rect.maxX + pad)
        let b = min(bounds.maxY, rect.maxY + pad)
        return CGRect(x: l, y: t, width: max(0, r - l), height: max(0, b - t))
    }

    private func hitTestHandle(touch: CGPoint, rect: CGRect) -> ResizeHandle? {
        let hitRadius: CGFloat = 22
        var handles: [(ResizeHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY))
        ]
        if rect.width >= 36 {
            handles.append((.top, CGPoint(x: rect.midX, y: rect.minY)))
            handles.append((.bottom, CGPoint(x: rect.midX, y: rect.maxY)))
        }
        if rect.height >= 36 {
            handles.append((.left, CGPoint(x: rect.minX, y: rect.midY)))
            handles.append((.right, CGPoint(x: rect.maxX, y: rect.midY)))
        }
        return handles
            .map { ($0.0, hypot(touch.x - $0.1.x, touch.y - $0.1.y)) }
            .filter { $0.1 <= hitRadius }
            .min(by: { $0.1 < $1.1 })?
            .0
    }

    private func hitTestCandidate(touch: CGPoint, in imageRect: CGRect) -> CandidateOption? {
        let matches: [(CandidateOption, CGRect)] = candidates.compactMap { option in
            let rect = mapBox(option.box, in: imageRect)
            let extraX = max(4, (36 - rect.width) * 0.5)
            let extraY = max(4, (36 - rect.height) * 0.5)
            return rect.insetBy(dx: -extraX, dy: -extraY).contains(touch) ? (option, rect) : nil
        }
        if let focused = matches.first(where: { $0.0.id == focusedCandidateId }) {
            return focused.0
        }
        return matches.min(by: { ($0.1.width * $0.1.height) < ($1.1.width * $1.1.height) })?.0
    }

    private func drawScanningBeam(ctx: inout GraphicsContext, imageRect: CGRect, progress: CGFloat) {
        ctx.fill(Path(imageRect), with: .color(Color.black.opacity(0.25)))
        let scanY = imageRect.minY + imageRect.height * progress
        let bandH = min(84, imageRect.height * 0.28)
        let bandRect = CGRect(
            x: imageRect.minX,
            y: max(imageRect.minY, scanY - bandH * 0.5),
            width: imageRect.width,
            height: min(bandH, imageRect.height)
        )
        ctx.fill(
            Path(bandRect),
            with: .linearGradient(
                Gradient(colors: [.clear, FlashPickColors.electricCyan.opacity(0.34), .clear]),
                startPoint: CGPoint(x: bandRect.midX, y: bandRect.minY),
                endPoint: CGPoint(x: bandRect.midX, y: bandRect.maxY)
            )
        )
        var line = Path()
        line.move(to: CGPoint(x: imageRect.minX, y: scanY))
        line.addLine(to: CGPoint(x: imageRect.maxX, y: scanY))
        ctx.stroke(line, with: .color(FlashPickColors.electricCyan), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    private func drawSpotlightScrim(ctx: inout GraphicsContext, cutout: CGRect, bounds: CGRect) {
        let scrim = Color.black.opacity(0.64)
        if cutout.minY > bounds.minY {
            ctx.fill(Path(CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: cutout.minY - bounds.minY)), with: .color(scrim))
        }
        if cutout.maxY < bounds.maxY {
            ctx.fill(Path(CGRect(x: bounds.minX, y: cutout.maxY, width: bounds.width, height: bounds.maxY - cutout.maxY)), with: .color(scrim))
        }
        if cutout.minX > bounds.minX {
            ctx.fill(Path(CGRect(x: bounds.minX, y: cutout.minY, width: cutout.minX - bounds.minX, height: cutout.height)), with: .color(scrim))
        }
        if cutout.maxX < bounds.maxX {
            ctx.fill(Path(CGRect(x: cutout.maxX, y: cutout.minY, width: bounds.maxX - cutout.maxX, height: cutout.height)), with: .color(scrim))
        }
    }

    private func drawCandidateFrame(
        ctx: inout GraphicsContext,
        rect: CGRect,
        color: Color,
        fillAlpha: Double,
        metrics: AdaptiveStrokeMetrics,
        glow: Bool
    ) {
        if glow {
            let outset = metrics.glowWidth * 0.65
            ctx.stroke(
                Path(roundedRect: rect.insetBy(dx: -outset, dy: -outset), cornerRadius: metrics.cornerRadius + outset),
                with: .color(color.opacity(0.24)),
                lineWidth: metrics.glowWidth
            )
        }
        if fillAlpha > 0.005 {
            ctx.fill(Path(roundedRect: rect, cornerRadius: metrics.cornerRadius), with: .color(color.opacity(fillAlpha)))
        }
        ctx.stroke(
            Path(roundedRect: rect, cornerRadius: metrics.cornerRadius),
            with: .color(color.opacity(glow ? 0.82 : 0.5)),
            lineWidth: metrics.hairlineWidth
        )

        let l = rect.minX, t = rect.minY, r = rect.maxX, b = rect.maxY
        let len = metrics.bracketLength
        var brackets = Path()
        brackets.move(to: CGPoint(x: l, y: t + len)); brackets.addLine(to: CGPoint(x: l, y: t)); brackets.addLine(to: CGPoint(x: l + len, y: t))
        brackets.move(to: CGPoint(x: r - len, y: t)); brackets.addLine(to: CGPoint(x: r, y: t)); brackets.addLine(to: CGPoint(x: r, y: t + len))
        brackets.move(to: CGPoint(x: l, y: b - len)); brackets.addLine(to: CGPoint(x: l, y: b)); brackets.addLine(to: CGPoint(x: l + len, y: b))
        brackets.move(to: CGPoint(x: r - len, y: b)); brackets.addLine(to: CGPoint(x: r, y: b)); brackets.addLine(to: CGPoint(x: r, y: b - len))
        ctx.stroke(brackets, with: .color(color), style: StrokeStyle(lineWidth: metrics.bracketWidth, lineCap: .round))
    }

    private func drawResizeHandles(ctx: inout GraphicsContext, rect: CGRect, accent: Color) {
        let r: CGFloat = min(rect.width, rect.height) < 44 ? 3.8 : 5
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        let stroke: CGFloat = 1.6
        for pt in corners {
            let ringR = r + stroke * 0.5
            ctx.fill(
                Path(ellipseIn: CGRect(x: pt.x - ringR, y: pt.y - ringR, width: ringR * 2, height: ringR * 2)),
                with: .color(FlashPickColors.obsidianBlack)
            )
            let circle = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
            ctx.fill(circle, with: .color(.white))
            ctx.stroke(circle, with: .color(accent), lineWidth: 1.6)
        }
        if rect.width >= 36 {
            for y in [rect.minY, rect.maxY] {
                let bar = Path(roundedRect: CGRect(x: rect.midX - 6, y: y - 2, width: 12, height: 4), cornerRadius: 2)
                ctx.fill(bar, with: .color(.white))
                ctx.stroke(bar, with: .color(accent), lineWidth: 1.2)
            }
        }
        if rect.height >= 36 {
            for x in [rect.minX, rect.maxX] {
                let bar = Path(roundedRect: CGRect(x: x - 2, y: rect.midY - 6, width: 4, height: 12), cornerRadius: 2)
                ctx.fill(bar, with: .color(.white))
                ctx.stroke(bar, with: .color(accent), lineWidth: 1.2)
            }
        }
    }
}

// MARK: - Tag width measurement

private struct TagWidthPreferenceKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private extension View {
    func measureTagWidth(_ key: String) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(key: TagWidthPreferenceKey.self, value: [key: proxy.size.width])
            }
        )
    }
}
