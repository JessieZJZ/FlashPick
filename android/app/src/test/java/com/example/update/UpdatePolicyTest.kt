package com.example.update

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UpdatePolicyTest {

    @Test
    fun `versions compare number by number`() {
        assertEquals(0, AppVersion.compare("1.0", "1.0.0"))
        assertTrue(AppVersion.compare("1.2.10", "1.2.9") > 0)
        assertTrue(AppVersion.compare("1.9", "1.10") < 0)
        assertTrue(AppVersion.compare("2.0.0-beta", "1.9.9") > 0)
        assertEquals(0, AppVersion.compare(" 1.2.0 ", "1.2.0-rc1"))
    }

    @Test
    fun `blank and zero versions are not set`() {
        assertFalse(AppVersion.isSet(""))
        assertFalse(AppVersion.isSet("0"))
        assertFalse(AppVersion.isSet("0.0.0"))
        assertTrue(AppVersion.isSet("0.1"))
    }

    @Test
    fun `nothing configured means no prompt`() {
        assertEquals(UpdatePrompt.None, UpdatePolicy.evaluate("1.0", UpdateConfig()))
    }

    @Test
    fun `below the minimum version is forced and names the latest version`() {
        val prompt = UpdatePolicy.evaluate(
            "1.0",
            UpdateConfig(minVersion = "1.1", latestVersion = "1.3", downloadUrl = "https://x/app.apk")
        )
        assertEquals(UpdatePrompt.Available(forced = true, targetVersion = "1.3", downloadUrl = "https://x/app.apk"), prompt)
    }

    @Test
    fun `forced update shows even without a download url`() {
        val prompt = UpdatePolicy.evaluate("1.0", UpdateConfig(minVersion = "1.1"))
        assertEquals(UpdatePrompt.Available(forced = true, targetVersion = "1.1", downloadUrl = ""), prompt)
    }

    @Test
    fun `at the minimum but below latest is optional`() {
        val prompt = UpdatePolicy.evaluate(
            "1.1.0",
            UpdateConfig(minVersion = "1.1", latestVersion = "1.2", downloadUrl = "https://x/app.apk")
        )
        assertEquals(UpdatePrompt.Available(forced = false, targetVersion = "1.2", downloadUrl = "https://x/app.apk"), prompt)
    }

    @Test
    fun `optional update needs a download url`() {
        assertEquals(UpdatePrompt.None, UpdatePolicy.evaluate("1.0", UpdateConfig(latestVersion = "1.2")))
    }

    @Test
    fun `up to date means no prompt`() {
        val config = UpdateConfig(minVersion = "1.0", latestVersion = "1.2", downloadUrl = "https://x/app.apk")
        assertEquals(UpdatePrompt.None, UpdatePolicy.evaluate("1.2", config))
        assertEquals(UpdatePrompt.None, UpdatePolicy.evaluate("1.3", config))
    }
}
