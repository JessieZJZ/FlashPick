import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class DecisionViewModel {
    var selectedScenario: ScenarioPreset = .free
    var capturedImage: UIImage? = nil
    var candidates: [CandidateOption] = []
    var focusedCandidateId: UUID? = nil
    var phase: DecisionPhase = .viewfinder
    var aiErrorMessage: String? = nil
    var isFlashEnabled: Bool = false
    var isFrontCamera: Bool = false
    var isCapturingPhoto: Bool = false

    private let detectionService = VisionDetectionService()
    private var detectionTask: Task<Void, Never>? = nil
    private var drawTask: Task<Void, Never>? = nil
    private let minBoxSpan: CGFloat = 0.035

    var winnerCandidate: CandidateOption? {
        guard case let .lockedResult(winnerId) = phase else { return nil }
        return candidates.first(where: { $0.id == winnerId })
    }

    private var isLockedResult: Bool {
        if case .lockedResult = phase { return true }
        return false
    }

    func selectScenario(_ scenario: ScenarioPreset) {
        let previous = selectedScenario
        selectedScenario = scenario
        if previous != scenario,
           let image = capturedImage,
           (phase == .readyToDraw || isLockedResult) {
            runAiDetection(image: image, scenario: scenario)
        }
    }

    func toggleFlash() {
        isFlashEnabled.toggle()
    }

    func toggleCameraLens() {
        isFrontCamera.toggle()
        isFlashEnabled = false
    }

    func setCapturingPhoto(_ capturing: Bool) {
        isCapturingPhoto = capturing
    }

    func dismissError() {
        aiErrorMessage = nil
    }

    /// Camera capture: front-camera shots are mirrored so they match the live preview (Android parity).
    func onPhotoCaptured(_ image: UIImage, isFrontCamera: Bool) {
        onPhotoReady(ImageNormalizer.normalized(image, mirrorHorizontal: isFrontCamera))
    }

    /// Called before an album item finishes loading, so the shutter shows progress (Android parity).
    func beginGalleryImageLoad() {
        detectionTask?.cancel()
        drawTask?.cancel()
        isCapturingPhoto = true
        aiErrorMessage = nil
    }

    func onGalleryImageLoaded(_ image: UIImage?) {
        guard let image else {
            isCapturingPhoto = false
            aiErrorMessage = "无法读取所选图片，请换一张再试。"
            return
        }
        onPhotoReady(ImageNormalizer.normalized(image))
    }

    private func onPhotoReady(_ image: UIImage) {
        capturedImage = image
        candidates = []
        focusedCandidateId = nil
        aiErrorMessage = nil
        isCapturingPhoto = false
        phase = .scanning
        runAiDetection(image: image, scenario: selectedScenario)
    }

    func retryAiDetection() {
        guard let image = capturedImage else { return }
        runAiDetection(image: image, scenario: selectedScenario)
    }

    func skipScanningToManual() {
        detectionTask?.cancel()
        focusedCandidateId = nil
        aiErrorMessage = nil
        phase = .readyToDraw
    }

    private func runAiDetection(image: UIImage, scenario: ScenarioPreset) {
        detectionTask?.cancel()
        drawTask?.cancel()
        phase = .scanning
        focusedCandidateId = nil
        aiErrorMessage = nil

        detectionTask = Task {
            do {
                let detected = try await detectionService.detectCandidates(in: image, scenario: scenario)
                guard !Task.isCancelled else { return }
                candidates = detected
                focusedCandidateId = nil
                phase = .readyToDraw
                aiErrorMessage = detected.isEmpty
                    ? "未自动识别到明显候选项，请直接点击图片空白处手动标点。"
                    : nil
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                print("[DecisionViewModel] AI detection failed: \(error)")
                focusedCandidateId = nil
                phase = .readyToDraw
                if let detectionError = error as? DetectionError {
                    aiErrorMessage = detectionError.errorDescription
                } else if let message = Self.networkErrorMessage(for: error) {
                    aiErrorMessage = message
                } else {
                    // Raw Firebase/NSError descriptions are English and technical on iOS,
                    // so show the same friendly fallback copy Android uses.
                    aiErrorMessage = "AI 识别暂时不可用，您可直接点击图片手动标记候选项。"
                }
            }
        }
    }

    func focusCandidate(_ id: UUID?) {
        guard phase == .readyToDraw, focusedCandidateId != id else { return }
        focusedCandidateId = id
    }

    func clearFocus() {
        if focusedCandidateId != nil {
            focusedCandidateId = nil
        }
    }

    func addManualCandidate(centerX: CGFloat, centerY: CGFloat) {
        guard phase == .readyToDraw else { return }
        let cx = min(max(centerX, 0.02), 0.98)
        let cy = min(max(centerY, 0.02), 0.98)
        let halfW: CGFloat = 0.08
        let halfH: CGFloat = 0.08
        let left = min(max(cx - halfW, 0), 1 - halfW * 2)
        let top = min(max(cy - halfH, 0), 1 - halfH * 2)

        let newId = UUID()
        let option = CandidateOption(
            id: newId,
            indexNumber: candidates.count + 1,
            label: Self.manualLabel(candidates.count + 1),
            box: NormalizedBox(
                left: left,
                top: top,
                right: min(left + halfW * 2, 1),
                bottom: min(top + halfH * 2, 1)
            ),
            isManual: true
        )
        candidates.append(option)
        focusedCandidateId = newId
        aiErrorMessage = nil
    }

    func moveCandidate(id: UUID, deltaNx: CGFloat, deltaNy: CGFloat) {
        guard phase == .readyToDraw,
              let idx = candidates.firstIndex(where: { $0.id == id }) else { return }
        let b = candidates[idx].box
        let w = b.width
        let h = b.height
        let newLeft = min(max(b.left + deltaNx, 0), max(0, 1 - w))
        let newTop = min(max(b.top + deltaNy, 0), max(0, 1 - h))
        candidates[idx].box = NormalizedBox(
            left: newLeft,
            top: newTop,
            right: min(newLeft + w, 1),
            bottom: min(newTop + h, 1)
        )
        focusedCandidateId = id
    }

    func resizeCandidate(id: UUID, handle: ResizeHandle, deltaNx: CGFloat, deltaNy: CGFloat) {
        guard phase == .readyToDraw,
              let idx = candidates.firstIndex(where: { $0.id == id }) else { return }
        var b = candidates[idx].box

        switch handle {
        case .topLeft:
            b.left = min(max(b.left + deltaNx, 0), b.right - minBoxSpan)
            b.top = min(max(b.top + deltaNy, 0), b.bottom - minBoxSpan)
        case .top:
            b.top = min(max(b.top + deltaNy, 0), b.bottom - minBoxSpan)
        case .topRight:
            b.right = min(max(b.right + deltaNx, b.left + minBoxSpan), 1)
            b.top = min(max(b.top + deltaNy, 0), b.bottom - minBoxSpan)
        case .right:
            b.right = min(max(b.right + deltaNx, b.left + minBoxSpan), 1)
        case .bottomRight:
            b.right = min(max(b.right + deltaNx, b.left + minBoxSpan), 1)
            b.bottom = min(max(b.bottom + deltaNy, b.top + minBoxSpan), 1)
        case .bottom:
            b.bottom = min(max(b.bottom + deltaNy, b.top + minBoxSpan), 1)
        case .bottomLeft:
            b.left = min(max(b.left + deltaNx, 0), b.right - minBoxSpan)
            b.bottom = min(max(b.bottom + deltaNy, b.top + minBoxSpan), 1)
        case .left:
            b.left = min(max(b.left + deltaNx, 0), b.right - minBoxSpan)
        }

        candidates[idx].box = b
        focusedCandidateId = id
    }

    func renameCandidate(id: UUID, newLabel: String) {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = candidates.firstIndex(where: { $0.id == id }) else { return }
        candidates[idx].label = trimmed
    }

    func removeCandidate(id: UUID) {
        guard phase == .readyToDraw else { return }
        candidates.removeAll { $0.id == id }
        for i in candidates.indices {
            candidates[i].indexNumber = i + 1
            // Default manual labels carry their number; keep it in step with the badge
            // after a delete. Renamed labels are left alone (Android parity).
            if candidates[i].isManual, Self.isDefaultManualLabel(candidates[i].label) {
                candidates[i].label = Self.manualLabel(i + 1)
            }
        }
        if focusedCandidateId == id {
            focusedCandidateId = nil
        }
    }

    func clearCandidates() {
        guard phase == .readyToDraw || isLockedResult else { return }
        candidates = []
        focusedCandidateId = nil
        phase = .readyToDraw
    }

    func startRandomDraw() {
        guard candidates.count >= 2 else { return }
        drawTask?.cancel()
        focusedCandidateId = nil

        let totalOptions = candidates.count
        let winnerIndex = Int.random(in: 0..<totalOptions)
        let winnerId = candidates[winnerIndex].id
        let totalHops = max(totalOptions + 6, Int.random(in: 16...22))

        var sequence: [Int] = []
        var prev = -1
        for step in 0..<(totalHops - 1) {
            var nextIdx = Int.random(in: 0..<totalOptions)
            if nextIdx == prev {
                nextIdx = (nextIdx + 1 + Int.random(in: 0..<max(1, totalOptions - 1))) % totalOptions
            }
            if step == totalHops - 2 && nextIdx == winnerIndex {
                nextIdx = (winnerIndex + 1) % totalOptions
            }
            sequence.append(nextIdx)
            prev = nextIdx
        }
        sequence.append(winnerIndex)

        let tickHaptic = UIImpactFeedbackGenerator(style: .light)
        let lockHaptic = UINotificationFeedbackGenerator()
        tickHaptic.prepare()
        lockHaptic.prepare()

        drawTask = Task {
            for (stepIdx, candidateIdx) in sequence.enumerated() {
                guard !Task.isCancelled else { return }
                phase = .drawing(activeIndex: candidateIdx, stepTick: stepIdx + 1)
                tickHaptic.impactOccurred()

                let progress = Double(stepIdx) / Double(max(1, sequence.count - 1))
                let delayMs = UInt64(55.0 + 295.0 * pow(progress, 3))
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
            }

            try? await Task.sleep(nanoseconds: 140_000_000)
            guard !Task.isCancelled else { return }
            phase = .lockedResult(winnerId: winnerId)
            lockHaptic.notificationOccurred(.success)
        }
    }

    func returnToEditFromLocked(focusId: UUID? = nil) {
        drawTask?.cancel()
        phase = .readyToDraw
        focusedCandidateId = focusId
    }

    func returnToViewfinder() {
        detectionTask?.cancel()
        drawTask?.cancel()
        capturedImage = nil
        candidates = []
        focusedCandidateId = nil
        aiErrorMessage = nil
        isCapturingPhoto = false
        phase = .viewfinder
    }

    // MARK: - Copy helpers

    private static func manualLabel(_ index: Int) -> String {
        "手动点位 #\(index)"
    }

    private static func isDefaultManualLabel(_ label: String) -> Bool {
        label.range(of: "^手动点位 #\\d+$", options: .regularExpression) != nil
    }

    /// Short Chinese copy for connection failures (Android parity); nil for anything else.
    private static func networkErrorMessage(for error: Error) -> String? {
        var current: Error? = error
        while let err = current {
            if let urlError = err as? URLError {
                switch urlError.code {
                case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                    return "网络连接不可用，AI 识别失败。请检查网络后重试，或直接点击图片手动标点。"
                default:
                    return "网络不稳定，AI 识别失败。可点击重试，或直接点击图片手动标点。"
                }
            }
            current = (err as NSError).userInfo[NSUnderlyingErrorKey] as? Error
        }
        return nil
    }
}
