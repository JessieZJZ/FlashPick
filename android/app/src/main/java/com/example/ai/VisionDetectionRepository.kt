package com.example.ai

import android.graphics.Bitmap
import android.util.Log
import com.example.BuildConfig
import com.example.model.CandidateOption
import com.example.model.NormalizedBox
import com.example.model.ScenarioPreset
import com.example.util.BitmapLoader
import com.google.firebase.Firebase
import com.google.firebase.ai.GenerativeModel
import com.google.firebase.ai.ai
import com.google.firebase.ai.type.QuotaExceededException
import com.google.firebase.ai.type.RequestTimeoutException
import com.google.firebase.ai.type.Schema
import com.google.firebase.ai.type.ServerException
import com.google.firebase.ai.type.ThinkingLevel
import com.google.firebase.ai.type.content
import com.google.firebase.ai.type.generationConfig
import com.google.firebase.ai.type.thinkingConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

private const val TAG = "VisionDetectionRepo"
// Kept short so a stalled primary hands over to the lighter fallback quickly;
// the worst case (both stall) stays around 25 seconds.
private const val PRIMARY_TIMEOUT_MS = 10_000L
private const val FALLBACK_TIMEOUT_MS = 15_000L
// Pauses before the free-tier retries, so a momentary "overloaded" has a chance to clear.
private val FREE_TIER_RETRY_DELAYS_MS = listOf(2_000L, 4_000L)

private val TRANSIENT_HTTP_STATUS_REGEX = Regex("\\b(?:429|503|504)\\b")
private val NON_TRANSIENT_HTTP_STATUS_REGEX = Regex("\\b(?:400|401|403)\\b")
private val TRANSIENT_SERVER_ERROR_PHRASES = listOf(
    "unavailable",
    "overloaded",
    "high demand",
    "resource exhausted",
    "resource_exhausted",
    "quota",
    "rate limit",
    "too many requests",
    "deadline exceeded",
)

class VisionDetectionRepository {

    private val detectionResponseSchema = Schema.obj(
        properties = mapOf(
            "items" to Schema.array(
                items = Schema.obj(
                    properties = mapOf(
                        "label" to Schema.string(
                            description = "Concise Chinese item name (2 to 8 characters)"
                        ),
                        "ymin" to Schema.integer(
                            description = "Top Y coordinate normalized to 0..1000"
                        ),
                        "xmin" to Schema.integer(
                            description = "Left X coordinate normalized to 0..1000"
                        ),
                        "ymax" to Schema.integer(
                            description = "Bottom Y coordinate normalized to 0..1000"
                        ),
                        "xmax" to Schema.integer(
                            description = "Right X coordinate normalized to 0..1000"
                        )
                    )
                ),
                description = "All distinct selectable candidate items detected in the image"
            )
        )
    )

    private fun createDetectionConfig(level: ThinkingLevel) = generationConfig {
        responseMimeType = "application/json"
        responseSchema = detectionResponseSchema
        maxOutputTokens = 4096
        temperature = 0.2f
        thinkingConfig = thinkingConfig {
            thinkingLevel = level
        }
    }

    private val primaryModel: GenerativeModel by lazy {
        Firebase.ai.generativeModel(
            modelName = "gemini-4-hydrogen",
            generationConfig = createDetectionConfig(ThinkingLevel.LOW)
        )
    }

    private val fallbackModel: GenerativeModel by lazy {
        Firebase.ai.generativeModel(
            modelName = "gemini-3.5-flash-lite",
            generationConfig = createDetectionConfig(ThinkingLevel.MINIMAL)
        )
    }

    suspend fun detectCandidates(
        bitmap: Bitmap,
        scenario: ScenarioPreset
    ): List<CandidateOption> {
        val inferenceBitmap = BitmapLoader.downscaleForInference(bitmap, maxEdge = 1024)
        val promptText = buildDetectionPrompt(scenario)

        val prompt = content {
            image(inferenceBitmap)
            text(promptText)
        }

        val rawJson = runWithFallback { model ->
            val buffer = StringBuilder()
            model.generateContentStream(prompt).collect { chunk ->
                val delta = chunk.text
                if (!delta.isNullOrEmpty()) {
                    buffer.append(delta)
                }
            }
            buffer.toString()
        }

        if (inferenceBitmap !== bitmap) {
            inferenceBitmap.recycle()
        }

        if (rawJson.isBlank()) {
            throw IllegalStateException("AI 返回了空结果，请重试或直接点击图片手动标点。")
        }

        return parseCandidatesFromJson(rawJson)
    }

    private fun buildDetectionPrompt(scenario: ScenarioPreset): String {
        return """
你是一个精准的视觉物品定位引擎，帮助有选择困难症的用户找出画面中的所有候选项。
当前场景：${scenario.hudCode}
任务要求：${scenario.detectionInstruction}

定位规则：
1. 仔细找出图片中所有值得作为候选项的独立个体（最多返回 24 个最清晰、最相关的候选项），避免把整个桌面、背景墙或把全部物体合并成一个大框。
2. 每个候选项返回精确的边界框坐标 [ymin, xmin, ymax, xmax]，取值范围为 0 到 1000 的整数（左上角为 0,0，右下角为 1000,1000）。
3. label 使用自然简短的中文名称（2~8个字），能帮助用户一眼辨认该物品。
4. 仅输出符合 JSON Schema 的结构化数据。
        """.trimIndent()
    }

    private fun parseCandidatesFromJson(jsonString: String): List<CandidateOption> {
        val root = JSONObject(jsonString)
        val itemsArray = root.optJSONArray("items") ?: return emptyList()

        val rawParsed = mutableListOf<Pair<String, NormalizedBox>>()
        for (i in 0 until itemsArray.length()) {
            val obj = itemsArray.optJSONObject(i) ?: continue
            val label = obj.optString("label", "").trim().ifEmpty { "选项 ${i + 1}" }
            val rawYmin = obj.optDouble("ymin", -1.0)
            val rawXmin = obj.optDouble("xmin", -1.0)
            val rawYmax = obj.optDouble("ymax", -1.0)
            val rawXmax = obj.optDouble("xmax", -1.0)
            if (rawYmin < 0 || rawXmin < 0 || rawYmax <= rawYmin || rawXmax <= rawXmin) {
                continue
            }

            val top = (rawYmin / 1000.0).toFloat().coerceIn(0f, 0.98f)
            val left = (rawXmin / 1000.0).toFloat().coerceIn(0f, 0.98f)
            val bottom = (rawYmax / 1000.0).toFloat().coerceIn((top + 0.03f).coerceAtMost(1f), 1f)
            val right = (rawXmax / 1000.0).toFloat().coerceIn((left + 0.03f).coerceAtMost(1f), 1f)

            val box = NormalizedBox(left = left, top = top, right = right, bottom = bottom)
            // Skip whole-frame boxes that cover > 92% of the entire image if there are other candidates
            if (box.area > 0.92f && itemsArray.length() > 1) {
                continue
            }
            rawParsed.add(label to box)
        }

        // Deduplicate near-identical overlapping boxes (IoU > 0.78)
        val deduped = mutableListOf<Pair<String, NormalizedBox>>()
        for (entry in rawParsed) {
            val isDuplicate = deduped.any { computeIoU(it.second, entry.second) > 0.78f }
            if (!isDuplicate) {
                deduped.add(entry)
            }
        }

        // Sort visually top-to-bottom in row bands, then left-to-right for intuitive numbering
        val sorted = deduped.sortedWith(
            compareBy<Pair<String, NormalizedBox>> { (it.second.centerY * 6f).toInt() }
                .thenBy { it.second.centerX }
        )

        return sorted.mapIndexed { idx, (label, box) ->
            CandidateOption(
                id = UUID.randomUUID().toString(),
                indexNumber = idx + 1,
                label = label,
                box = box,
                isManual = false
            )
        }
    }

    private fun computeIoU(a: NormalizedBox, b: NormalizedBox): Float {
        val interLeft = max(a.left, b.left)
        val interTop = max(a.top, b.top)
        val interRight = min(a.right, b.right)
        val interBottom = min(a.bottom, b.bottom)
        val interArea = max(0f, interRight - interLeft) * max(0f, interBottom - interTop)
        if (interArea <= 0f) return 0f
        val unionArea = a.area + b.area - interArea
        return if (unionArea > 0f) interArea / unionArea else 0f
    }

    private fun isTransientAiFailure(e: Exception): Boolean {
        if (e is RequestTimeoutException || e is QuotaExceededException) {
            return true
        }
        // Same policy as iOS, where URLError network failures fall back:
        // a dropped or timed-out connection gets one try on the fallback model.
        if (e.causeChain().any { it is java.io.IOException }) {
            return true
        }
        // When the backend fails in the middle of a stream (e.g. HTTP 200 SSE followed by a
        // pretty-printed {"error": {"code": 429, ... "GEMINI_DEVELOPER_OVERLOADED"}} body), the SDK
        // can't parse the "{" line and throws UnknownException caused by a kotlinx.serialization
        // JsonDecodingException, hiding the 429. Treat that as transient too.
        if (e.causeChain().any { it.javaClass.name.startsWith("kotlinx.serialization.") }) {
            return true
        }
        if (e is ServerException) {
            val message = e.message.orEmpty().lowercase()
            if ("app check" in message || NON_TRANSIENT_HTTP_STATUS_REGEX.containsMatchIn(message)) {
                return false
            }
            return TRANSIENT_HTTP_STATUS_REGEX.containsMatchIn(message) ||
                TRANSIENT_SERVER_ERROR_PHRASES.any { phrase -> phrase in message }
        }
        return false
    }

    private class Attempt(
        val name: String,
        val model: () -> GenerativeModel,
        val timeoutMs: Long,
        val delayBeforeMs: Long = 0L
    )

    /**
     * Release (paid production project): gemini-4-hydrogen, then gemini-3.5-flash-lite.
     * Debug (free-tier test project, see docs/firebase-test-vs-prod.md): the free tier allows only
     * ~20 gemini-4-hydrogen requests per day and stalls instead of answering long before that, so
     * Debug goes straight to gemini-3.5-flash-lite and retries it twice (after 2 s, then 4 s)
     * when it is overloaded.
     */
    private val attempts: List<Attempt> =
        if (BuildConfig.AI_FREE_TIER) {
            listOf(Attempt("gemini-3.5-flash-lite", { fallbackModel }, FALLBACK_TIMEOUT_MS)) +
                FREE_TIER_RETRY_DELAYS_MS.mapIndexed { i, delayMs ->
                    Attempt(
                        "gemini-3.5-flash-lite (retry ${i + 1})",
                        { fallbackModel },
                        FALLBACK_TIMEOUT_MS,
                        delayBeforeMs = delayMs
                    )
                }
        } else {
            listOf(
                Attempt("gemini-4-hydrogen", { primaryModel }, PRIMARY_TIMEOUT_MS),
                Attempt("gemini-3.5-flash-lite", { fallbackModel }, FALLBACK_TIMEOUT_MS)
            )
        }

    private suspend fun <T> runWithFallback(
        block: suspend (GenerativeModel) -> T
    ): T {
        for ((index, attempt) in attempts.withIndex()) {
            val isLast = index == attempts.lastIndex
            if (attempt.delayBeforeMs > 0) {
                delay(attempt.delayBeforeMs)
            }
            try {
                return withTimeout(attempt.timeoutMs) { block(attempt.model()) }
            } catch (e: TimeoutCancellationException) {
                currentCoroutineContext().ensureActive()
                if (isLast) throw e
                Log.w(TAG, "${attempt.name} timed out after ${attempt.timeoutMs}ms; trying next", e)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (isLast || !isTransientAiFailure(e)) {
                    throw e
                }
                Log.w(TAG, "${attempt.name} hit transient error; trying next", e)
            }
        }
        error("No AI model attempts configured")
    }
}

private fun Throwable.causeChain(): Sequence<Throwable> =
    generateSequence(this) { it.cause?.takeIf { cause -> cause !== it } }
