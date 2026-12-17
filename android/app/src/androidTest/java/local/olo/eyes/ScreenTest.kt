package local.olo.eyes

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Rule
import org.junit.Test
import org.junit.Assume.assumeTrue
import org.junit.Assert.*
import local.olo.core.Effects
import java.io.File

class ScreenTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()
    private fun tap(text: String) = ui.onNodeWithText(text).performClick()
    private fun waitFor(text: String, timeout: Long = 12000) =
        ui.waitUntil(timeout) { ui.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty() }

    @Test fun pinnedPreview() {
        val m=ui.activity.m
        ui.runOnIdle { m.navigate("Olo Eyes") }
        val preview=ui.onNodeWithTag("settingsPreview")
        val bounds=preview.assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        val last=ui.onNodeWithTag("settingsPage:语音播报")
        last.performScrollTo().assertIsDisplayed().performClick()
        ui.runOnIdle { assertEquals("语音播报",m.page) }
        assertEquals(bounds,preview.assertIsDisplayed().fetchSemanticsNode().boundsInRoot)
        ui.runOnIdle { m.navigate("") }
        ui.onNodeWithContentDescription("互动设置").performClick()
        last.assertIsDisplayed()
        ui.onNodeWithTag("settingsPage:Olo Eyes").performScrollTo().performClick()
        assertEquals(bounds,preview.assertIsDisplayed().fetchSemanticsNode().boundsInRoot)
    }

    @Test fun languages() {
        val m=ui.activity.m
        val original=m.language
        try {
            ui.runOnIdle { m.language="zh" }
            ui.onNodeWithContentDescription("互动设置").performClick()
            tap("中 / EN")
            tap("English")
            waitFor("Done")
            tap("Interactions")
            tap("Weather & themes")
            ui.onNodeWithText("Snow").performScrollTo().assertIsDisplayed()
            ui.onNodeWithText("Pi Assistant").performScrollTo().performClick()
            ui.onNodeWithText("Pi Agent Core · standalone").assertExists()
            ui.onNodeWithText("Speech").performScrollTo().performClick()
            ui.onNodeWithText("Test system voice").performScrollTo().assertIsDisplayed()
            tap("中 / EN")
            tap("简体中文")
            waitFor("完成")
            tap("完成")
        } finally { ui.runOnIdle { m.language=original } }
    }

    @Test fun settingsAndEffects() {
        ui.onNodeWithContentDescription("互动设置").performClick()
        ui.onNodeWithText("柔和").assertExists()
        tap("互动与动效")
        for((tab,item) in listOf("表情与状态" to "开心","天气与主题" to "晴天","待机" to "萤火虫")) {
            ui.onNodeWithText(tab).performScrollTo().performClick()
            val button=ui.onNodeWithText(item).performScrollTo()
            repeat(2) {
                button.performClick().assertIsSelected().assertIsDisplayed()
                ui.onNodeWithTag("settingsPreview").assertIsDisplayed()
                ui.onNodeWithContentDescription("互动设置").assertDoesNotExist()
            }
        }
        ui.onNodeWithText("常驻与节能").performScrollTo().performClick()
        ui.onNodeWithText("自适应节能").assertExists()
        tap("完成")
        ui.onNodeWithContentDescription("互动设置").performClick(); tap("连接 Mac")
        waitFor("重新搜索")
        tap("完成")
        assertEquals(42,MOVES.size)
        assertTrue(Effects.randomPool.all { it.key in MOVES.keys || it in Effects.weather })
    }

    @Test fun offlineMandarin() {
        val dir=ui.activity.cacheDir
        val offline=ui.activity.m.phone.offline
        assumeTrue(offline.bundled)
        val audio=File(dir,"wake.pcm")
        val question=File(dir,"question.pcm")
        assumeTrue(audio.exists() && question.exists())
        val wake=offline.transcribe(audio.readBytes(),"小欧小欧")
        val text=offline.transcribe(question.readBytes())
        android.util.Log.i("OloTest","Synthetic wake=$wake, speech=$text")
        assertTrue(local.olo.core.wakeMatches(wake,"小欧小欧"))
        assertFalse(local.olo.core.wakeMatches(offline.transcribe(question.readBytes(),"小欧小欧"),"小欧小欧"))
        assertTrue(text.contains("你好"))
    }

    // Opt-in test against a temporary test-only Mac host, never a user's paired Hub.
    @Test fun testHub() {
        val args = InstrumentationRegistry.getArguments()
        val name = args.getString("oloTestService")
        assumeTrue(name != null && name.startsWith("OloQA-"))
        val pinFile = File(ui.activity.cacheDir,"olo-qa-pin")
        pinFile.delete()
        ui.onNodeWithContentDescription("互动设置").performClick(); tap("连接 Mac")
        waitFor(name!!,25000)
        tap(name)
        waitFor("输入 Mac 上的四位码")
        ui.waitUntil(60000) { pinFile.length() >= 4 }
        val pin = pinFile.readText().trim()
        pinFile.delete()
        require(pin.length==4 && pin.all { it.isDigit() })
        pin.forEach { tap(it.toString()) }
        tap("确认")
        waitFor("Mac")
        waitFor("小欧的安卓语音测试完成。",45000)
        Thread.sleep(4500)
        if(args.getString("voiceSample")=="yes") {
            val sample=File(ui.activity.cacheDir,"question.pcm").readBytes()
            ui.runOnIdle { ui.activity.m.sendAudio(sample) }
            ui.waitUntil(65000) { ui.activity.m.question.isNotEmpty() && ui.activity.m.speaking }
            ui.waitUntil(60000) { !ui.activity.m.busy }
        }
    }
}
