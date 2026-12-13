import UIKit
import FirebaseAI

private struct DetectedItemsPayload: Decodable {
    let items: [DetectedItemDTO]
}

private struct DetectedItemDTO: Decodable {
    let label: String
    let ymin: Int
    let xmin: Int
    let ymax: Int
    let xmax: Int
}

final class VisionDetectionService {

    private let responseSchema = Schema.object(
        properties: [
            "items": Schema.array(
                items: Schema.object(
                    properties: [
                        "label": Schema.string(description: "简短中文名称（2-8字）"),
                        "ymin": Schema.integer(description: "Top Y coordinate normalized 0..1000"),
                        "xmin": Schema.integer(description: "Left X coordinate normalized 0..1000"),
                        "ymax": Schema.integer(description: "Bottom Y coordinate normalized 0..1000"),
                        "xmax": Schema.integer(description: "Right X coordinate normalized 0..1000")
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
        let resized = resizeImage(image, maxEdge: 1024)
        let prompt = buildPrompt(for: scenario)

        let rawJSON: String
        do {
            rawJSON = try await runStreaming(model: primaryModel, image: resized, prompt: prompt)
        } catch {
            rawJSON = try await runStreaming(model: fallbackModel, image: resized, prompt: prompt)
        }

        return try parseCandidates(from: rawJSON)
    }

    private func runStreaming(model: GenerativeModel, image: UIImage, prompt: String) async throws -> String {
        let stream = try model.generateContentStream(image, prompt)
        var buffer = ""
        for try await chunk in stream {
            if let text = chunk.text {
                buffer.append(text)
            }
        }
        guard !buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(
                domain: "VisionDetectionService",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "AI 返回了空结果，请重试或直接点击图片手动标点。"]
            )
        }
        return buffer
    }

    private func buildPrompt(for scenario: ScenarioPreset) -> String {
        """
        你是一个精准的视觉物品定位引擎，帮助有选择困难症的用户找出画面中的所有候选项。
        当前场景：\(scenario.hudCode)
        任务要求：\(scenario.detectionInstruction)

        定位规则：
        1. 仔细找出图片中所有值得作为候选项的独立个体（最多返回 24 个最清晰、最相关的候选项），避免把整个桌面、背景墙或全部物体合并成一个大框。
        2. 每个候选项返回精确的边界框坐标 [ymin, xmin, ymax, xmax]，取值范围为 0 到 1000 的整数（左上角为 0,0，右下角为 1000,1000）。
        3. label 使用自然简短的中文名称（2~8个字），能帮助用户一眼辨认该物品。
        4. 仅输出符合 JSON Schema 的结构化数据。
        """
    }

    private func parseCandidates(from jsonString: String) throws -> [CandidateOption] {
        let data = Data(jsonString.utf8)
        let payload = try JSONDecoder().decode(DetectedItemsPayload.self, from: data)

        var parsed: [(String, NormalizedBox)] = []
        for (idx, item) in payload.items.enumerated() {
            guard item.ymin >= 0, item.xmin >= 0, item.ymax > item.ymin, item.xmax > item.xmin else {
                continue
            }
            let top = min(max(CGFloat(item.ymin) / 1000.0, 0), 0.98)
            let left = min(max(CGFloat(item.xmin) / 1000.0, 0), 0.98)
            let bottom = min(max(CGFloat(item.ymax) / 1000.0, min(top + 0.03, 1)), 1)
            let right = min(max(CGFloat(item.xmax) / 1000.0, min(left + 0.03, 1)), 1)

            let box = NormalizedBox(left: left, top: top, right: right, bottom: bottom)
            if box.area > 0.92 && payload.items.count > 1 {
                continue
            }
            let cleanLabel = item.label.trimmingCharacters(in: .whitespacesAndNewlines)
            parsed.append((cleanLabel.isEmpty ? "选项 \(idx + 1)" : cleanLabel, box))
        }

        // Deduplicate heavily overlapping boxes (IoU > 0.78)
        var deduped: [(String, NormalizedBox)] = []
        for entry in parsed {
            if !deduped.contains(where: { computeIoU($0.1, entry.1) > 0.78 }) {
                deduped.append(entry)
            }
        }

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

    private func resizeImage(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxEdge else { return image }
        let scale = maxEdge / longest
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
