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
    @State private var scanProgress: CGFloat = 0
    @State private var pulseProgress: CGFloat = 0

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

                // 2. Vector Neon Overlay + Unified Drag/Resize/Tap Gesture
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
        }
        .onAppear {
            withAnimation(.linear(duration: 1.75).repeatForever(autoreverses: true)) {
                scanProgress = 1
            }
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) {
                pulseProgress = 1
            }
        }
    }

    @ViewBuilder
    private func tagOverlay(containerSize: CGSize, imageRect: CGRect) -> some View {
        switch phase {
        case .readyToDraw:
            ForEach(orderedCandidates) { option in
                let rect = mapBox(option.box, in: imageRect)
                let isFocused = option.id == focusedCandidateId
                let accent = isFocused ? FlashPickColors.neonVolt : FlashPickColors.electricCyan
                let estWidth: CGFloat = 140
                let tagX = min(max(rect.minX, 8), max(8, containerSize.width - estWidth - 8))
                let tagY = (rect.minY - 34) >= 8 ? (rect.minY - 34) : min(rect.maxY + 6, containerSize.height - 34)

                HStack(spacing: 4) {
                    Button {
                        onFocusCandidate(option.id)
                        onRequestRename(option)
                    } label: {
                        HStack(spacing: 4) {
                            Text("#\(option.indexNumber)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(accent)
                            Text(option.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: 100, alignment: .leading)
                            if isFocused {
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(accent)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onRemoveCandidate(option.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .padding(.vertical, 2)
                .background(Color(hex: isFocused ? 0x111827 : 0x0B101B, alpha: 0.94), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(isFocused ? 1 : 0.85), lineWidth: isFocused ? 1.5 : 1))
                .offset(x: tagX, y: tagY)
            }

        case let .drawing(activeIndex, _):
            if activeIndex < candidates.count {
                let active = candidates[activeIndex]
                let rect = mapBox(active.box, in: imageRect)
                let tagX = min(max(rect.minX, 10), max(10, containerSize.width - 156))
                let tagY = max(10, rect.minY - 32)
                Text("#\(active.indexNumber) \(active.label)")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FlashPickColors.onNeonVolt)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 150)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 10))
                    .offset(x: tagX, y: tagY)
            }

        case let .lockedResult(winnerId):
            if let winner = candidates.first(where: { $0.id == winnerId }) {
                let rect = mapBox(winner.box, in: imageRect)
                let estWidth: CGFloat = 186
                let pillX = min(max(rect.midX - estWidth * 0.5, 10), max(10, containerSize.width - estWidth - 10))
                let pillY = (rect.minY - 52) >= 8 ? (rect.minY - 50) : min(rect.maxY + 12, containerSize.height - 46)

                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                    Text("就选这个! \(winner.label)")
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(FlashPickColors.onNeonVolt)
                .frame(maxWidth: 210)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.85), lineWidth: 1.5))
                .shadow(color: FlashPickColors.neonVolt.opacity(0.35), radius: 10)
                .offset(x: pillX, y: pillY)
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
            if dist > 4 { isDragging = true }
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

        let moved = hypot(value.translation.width, value.translation.height) > 8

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
        for pt in corners {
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
