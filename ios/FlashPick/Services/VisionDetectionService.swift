import UIKit
import FirebaseCore
import FirebaseAILogic

/// Errors surfaced to the UI with user-facing Chinese copy (mirrors Android `VisionDetectionRepository`).
enum DetectionError: LocalizedError {
    case timeout
    case emptyResult
    case firebaseNotConfigured

    var errorDescription: String? {
        switch self {
        case .timeout:
            return "AI 识别超时，可点击重试，或直接轻点图片手动标点。"
        case .emptyResult:
            return "AI 返回了空结果，请重试或直接点击图片手动标点。"
        case .firebaseNotConfigured:
            return "未找到 Firebase 配置（GoogleService-Info.plist），AI 识别不可用，可直接点击图片手动标点。"
        }
    }
}

private struct DetectedItemsPayload: Decodable {
    let items: [DetectedItemDTO]?

    private enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Android: `optJSONArray("items") ?: return emptyList()`
        items = (try? container.decodeIfPresent([DetectedItemDTO].self, forKey: .items)) ?? nil
    }
}

/// Lenient item: decoding never throws, so one malformed entry (wrong type, missing field,
/// non-object) is skipped instead of failing the whole response — the same effect as
/// Android's `optJSONObject` / `optString` / `optDouble`.
private struct DetectedItemDTO: Decodable {
    let label: String?
    let ymin: Double?
    let xmin: Double?
    let ymax: Double?
    let xmax: Double?

    private enum CodingKeys: String, CodingKey {
        case label, ymin, xmin, ymax, xmax
    }

    init(from decoder: Decoder) {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        label = (try? container?.decodeIfPresent(String.self, forKey: .label)) ?? nil
        ymin = Self.number(container, .ymin)
        xmin = Self.number(container, .xmin)
        ymax = Self.number(container, .ymax)
        xmax = Self.number(container, .xmax)
    }

    private static func number(_ container: KeyedDecodingContainer<CodingKeys>?, _ key: CodingKeys) -> Double? {
        guard let container else { return nil }
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let text = try? container.decodeIfPresent(String.self, forKey: key) {
            return Double(text.trimmingCharacters(in: .whitespaces))
        }
        return nil
    }
}

final class VisionDetectionService {

    // Short so a stalled primary hands over to the lighter fallback quickly; the worst
    // case (both stall) stays around 25 seconds. Same values as Android.
    private static let primaryTimeout: Double = 10
    private static let fallbackTimeout: Double = 15
    // Pauses before the free-tier retries, so a momentary "overloaded" has a chance to clear.
    private static let freeTierRetryDelays: [Double] = [2, 4]

    private static let transientStatusRegex = try! NSRegularExpression(pattern: "\\b(?:429|503|504)\\b")
    private static let nonTransientStatusRegex = try! NSRegularExpression(pattern: "\\b(?:400|401|403)\\b")
    private static let transientPhrases = [
        "unavailable",
        "overloaded",
        "high demand",
        "resource exhausted",
        "resource_exhausted",
        "resourceexhausted",
        "quota",
        "rate limit",
        "too many requests",
        "deadline exceeded",
        "deadlineexceeded",
    ]

    private let responseSchema = Schema.object(
        properties: [
            "items": Schema.array(
                items: Schema.object(
                    properties: [
                        "label": Schema.string(description: "Concise Chinese item name (2 to 8 characters)"),
                        "ymin": Schema.integer(description: "Top Y coordinate normalized to 0..1000"),
                        "xmin": Schema.integer(description: "Left X coordinate normalized to 0..1000"),
                        "ymax": Schema.integer(description: "Bottom Y coordinate normalized to 0..1000"),
                        "xmax": Schema.integer(description: "Right X coordinate normalized to 0..1000")
                    ]
                ),
                description: "All distinct selectable candidate items detected in the image"
            )
        ]
    )

    private func makeModel(name: String, thinkingLevel: ThinkingConfig.ThinkingLevel) -> GenerativeModel {
        let config = GenerationConfig(
            temperature: 0.2,
            maxOutputTokens: 4096,
            responseMIMEType: "application/json",
            responseSchema: responseSchema,
            thinkingConfig: ThinkingConfig(thinkingLevel: thinkingLevel)
        )
        return FirebaseAI.firebaseAI().generativeModel(
            modelName: name,
            generationConfig: config
        )
    }

    private lazy var primaryModel = makeModel(name: "gemini-4-hydrogen", thinkingLevel: .low)
    private lazy var fallbackModel = makeModel(name: "gemini-3.5-flash-lite", thinkingLevel: .minimal)

    func detectCandidates(in image: UIImage, scenario: ScenarioPreset) async throws -> [CandidateOption] {
        // FirebaseAI traps if the default app was never configured; fail gracefully instead.
        guard FirebaseApp.app() != nil else {
            throw DetectionError.firebaseNotConfigured
        }

        let inferenceImage = ImageNormalizer.downscaled(image, maxEdge: 1024)
        let prompt = buildPrompt(for: scenario)

        let rawJSON = try await runWithFallback { model in
            try await Self.collectStream(model: model, image: inferenceImage, prompt: prompt)
        }

        guard !rawJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DetectionError.emptyResult
        }
        return try parseCandidates(from: rawJSON)
    }

    // MARK: - Primary / fallback orchestration (same policy as Android `runWithFallback`)

    private struct Attempt {
        let name: String
        let model: GenerativeModel
        let timeout: Double
        var delayBefore: Double = 0
    }

    /// Release (paid production project): gemini-4-hydrogen, then gemini-3.5-flash-lite.
    /// Debug (free-tier test project, see docs/firebase-test-vs-prod.md): the free tier allows only
    /// ~20 gemini-4-hydrogen requests per day and stalls instead of answering long before that, so
    /// Debug goes straight to gemini-3.5-flash-lite and retries it twice (after 2 s, then 4 s)
    /// when it is overloaded.
    private func makeAttempts() -> [Attempt] {
        #if DEBUG
        let lite = fallbackModel
        return [Attempt(name: "gemini-3.5-flash-lite", model: lite, timeout: Self.fallbackTimeout)]
            + Self.freeTierRetryDelays.enumerated().map { index, delay in
                Attempt(name: "gemini-3.5-flash-lite (retry \(index + 1))", model: lite,
                        timeout: Self.fallbackTimeout, delayBefore: delay)
            }
        #else
        return [
            Attempt(name: "gemini-4-hydrogen", model: primaryModel, timeout: Self.primaryTimeout),
            Attempt(name: "gemini-3.5-flash-lite", model: fallbackModel, timeout: Self.fallbackTimeout),
        ]
        #endif
    }

    private func runWithFallback(
        _ block: @escaping (GenerativeModel) async throws -> String
    ) async throws -> String {
        let attempts = makeAttempts()
        for (index, attempt) in attempts.enumerated() {
            let isLast = index == attempts.count - 1
            if attempt.delayBefore > 0 {
                try await Task.sleep(nanoseconds: UInt64(attempt.delayBefore * 1_000_000_000))
            }
            try Task.checkCancellation()
            let model = attempt.model
            do {
                return try await withTimeout(seconds: attempt.timeout) { try await block(model) }
            } catch is CancellationError {
                throw CancellationError()
            } catch DetectionError.timeout {
                // Timed out: try the next model, if any.
                if isLast { throw DetectionError.timeout }
                print("[VisionDetection] \(attempt.name) timed out after \(attempt.timeout)s; trying next")
            } catch {
                guard !isLast, Self.isTransientFailure(error) else { throw error }
                print("[VisionDetection] \(attempt.name) hit transient error; trying next: \(error)")
            }
        }
        throw DetectionError.timeout
    }

    private static func collectStream(model: GenerativeModel, image: UIImage, prompt: String) async throws -> String {
        let stream = try model.generateContentStream(image, prompt)
        var buffer = ""
        for try await chunk in stream {
            try Task.checkCancellation()
            if let text = chunk.text {
                buffer.append(text)
            }
        }
        return buffer
    }

    private static func isTransientFailure(_ error: Error) -> Bool {
        // A backend error injected mid-stream (HTTP 200 SSE + a pretty-printed 429 "overloaded"
        // body) can surface as a decoding failure inside the SDK; same policy as Android.
        if error is DecodingError {
            return true
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost, .notConnectedToInternet, .cannotFindHost:
                return true
            default:
                return false
            }
        }
        let message = String(describing: error).lowercased()
        let range = NSRange(message.startIndex..., in: message)
        if message.contains("app check") || message.contains("appcheck")
            || nonTransientStatusRegex.firstMatch(in: message, range: range) != nil {
            return false
        }
        if transientStatusRegex.firstMatch(in: message, range: range) != nil {
            return true
        }
        return transientPhrases.contains { message.contains($0) }
    }

    // MARK: - Prompt & parsing

    private func buildPrompt(for scenario: ScenarioPreset) -> String {
        """
        你是一个精准的视觉物品定位引擎，帮助有选择困难症的用户找出画面中的所有候选项。
        当前场景：\(scenario.hudCode)
        任务要求：\(scenario.detectionInstruction)

        定位规则：
        1. 仔细找出图片中所有值得作为候选项的独立个体（最多返回 24 个最清晰、最相关的候选项），避免把整个桌面、背景墙或把全部物体合并成一个大框。
        2. 每个候选项返回精确的边界框坐标 [ymin, xmin, ymax, xmax]，取值范围为 0 到 1000 的整数（左上角为 0,0，右下角为 1000,1000）。
        3. label 使用自然简短的中文名称（2~8个字），能帮助用户一眼辨认该物品。
        4. 仅输出符合 JSON Schema 的结构化数据。
        """
    }

    private func parseCandidates(from jsonString: String) throws -> [CandidateOption] {
        let payload = try JSONDecoder().decode(DetectedItemsPayload.self, from: Data(jsonString.utf8))
        let items = payload.items ?? []

        var parsed: [(String, NormalizedBox)] = []
        for (idx, item) in items.enumerated() {
            let rawYmin = item.ymin ?? -1
            let rawXmin = item.xmin ?? -1
            let rawYmax = item.ymax ?? -1
            let rawXmax = item.xmax ?? -1
            guard rawYmin >= 0, rawXmin >= 0, rawYmax > rawYmin, rawXmax > rawXmin else {
                continue
            }
            let top = min(max(CGFloat(rawYmin) / 1000.0, 0), 0.98)
            let left = min(max(CGFloat(rawXmin) / 1000.0, 0), 0.98)
            let bottom = min(max(CGFloat(rawYmax) / 1000.0, min(top + 0.03, 1)), 1)
            let right = min(max(CGFloat(rawXmax) / 1000.0, min(left + 0.03, 1)), 1)

            let box = NormalizedBox(left: left, top: top, right: right, bottom: bottom)
            // Skip whole-frame boxes covering > 92% of the image when there are other candidates
            if box.area > 0.92 && items.count > 1 {
                continue
            }
            let cleanLabel = (item.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            parsed.append((cleanLabel.isEmpty ? "选项 \(idx + 1)" : cleanLabel, box))
        }

        // Deduplicate near-identical overlapping boxes (IoU > 0.78)
        var deduped: [(String, NormalizedBox)] = []
        for entry in parsed where !deduped.contains(where: { computeIoU($0.1, entry.1) > 0.78 }) {
            deduped.append(entry)
        }

        // Sort top-to-bottom in row bands, then left-to-right for intuitive numbering
        let sorted = deduped.sorted { a, b in
            let rowA = Int(a.1.centerY * 6)
            let rowB = Int(b.1.centerY * 6)
            return rowA != rowB ? rowA < rowB : a.1.centerX < b.1.centerX
        }

        return sorted.enumerated().map { index, entry in
            CandidateOption(
                id: UUID(),
                indexNumber: index + 1,
                label: entry.0,
                box: entry.1,
                isManual: false
            )
        }
    }

    private func computeIoU(_ a: NormalizedBox, _ b: NormalizedBox) -> CGFloat {
        let interLeft = max(a.left, b.left)
        let interTop = max(a.top, b.top)
        let interRight = min(a.right, b.right)
        let interBottom = min(a.bottom, b.bottom)
        let interArea = max(0, interRight - interLeft) * max(0, interBottom - interTop)
        guard interArea > 0 else { return 0 }
        let unionArea = a.area + b.area - interArea
        return unionArea > 0 ? interArea / unionArea : 0
    }
}

// MARK: - Timeout helper

/// Shared state between the work task, the timer task and the cancellation handler.
/// Whoever claims first resumes the continuation; everyone else is a no-op.
private final class TimeoutRace<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var tasks: [Task<Void, Never>] = []
    private var finished = false

    func install(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        defer { lock.unlock() }
        if finished {
            continuation.resume(throwing: CancellationError())
        } else {
            self.continuation = continuation
        }
    }

    func track(_ task: Task<Void, Never>) {
        lock.lock()
        let alreadyFinished = finished
        if !alreadyFinished { tasks.append(task) }
        lock.unlock()
        if alreadyFinished { task.cancel() }
    }

    func finish(_ result: Result<T, Error>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        let pending = tasks
        tasks = []
        lock.unlock()

        pending.forEach { $0.cancel() }
        cont?.resume(with: result)
    }
}

/// Runs `operation` and throws `DetectionError.timeout` if it does not finish in time.
/// Unlike a task group, this returns as soon as the deadline passes (or the caller is
/// cancelled) even if the underlying network stream is slow to honor cancellation.
private func withTimeout<T>(
    seconds: Double,
    operation: @escaping () async throws -> T
) async throws -> T {
    let race = TimeoutRace<T>()
    return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            race.install(continuation)
            race.track(Task {
                do {
                    race.finish(.success(try await operation()))
                } catch {
                    race.finish(.failure(error))
                }
            })
            race.track(Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                race.finish(.failure(DetectionError.timeout))
            })
        }
    } onCancel: {
        race.finish(.failure(CancellationError()))
    }
}
