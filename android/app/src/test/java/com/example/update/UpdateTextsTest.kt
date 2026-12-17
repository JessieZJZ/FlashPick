package com.example.update

import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

// Robolectric for the real org.json implementation.
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36])
class UpdateTextsTest {

    private val json = """
        {
          "zh": { "force_title": "必须更新到 {version}", "update_button": "马上更新" },
          "en": { "force_title": "Please update to {version}" }
        }
    """.trimIndent()

    @Test
    fun `chinese devices get the zh texts with built-in fallbacks`() {
        val texts = UpdateTexts.resolve(json, "zh", version = "1.3", current = "1.0")
        assertEquals("必须更新到 1.3", texts.forceTitle)
        assertEquals("马上更新", texts.updateButton)
        assertEquals("稍后再说", texts.laterButton)
        assertEquals("当前版本 1.0 已停止支持，请更新到 1.3 后继续使用。", texts.forceMessage)
    }

    @Test
    fun `other languages get english`() {
        val texts = UpdateTexts.resolve(json, "fr", version = "1.3", current = "1.0")
        assertEquals("Please update to 1.3", texts.forceTitle)
        assertEquals("Update now", texts.updateButton)
    }

    @Test
    fun `broken json falls back to the built-in texts`() {
        val texts = UpdateTexts.resolve("{not json", "zh", version = "2.0", current = "1.0")
        assertEquals("发现新版本 2.0", texts.optionalTitle)
        assertEquals(UpdateTexts.EN.retryButton, UpdateTexts.resolve("", "en", "2.0", "1.0").retryButton)
    }
}
