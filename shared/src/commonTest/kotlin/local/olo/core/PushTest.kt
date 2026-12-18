package local.olo.core

import kotlin.test.*

class PushTest {
    private fun parse(command: String, wave: ByteArray = byteArrayOf()) = PhonePush.decode(
        """{"id":"00000000-0000-0000-0000-000000000001","command":{$command}}""".encodeToByteArray() + 10.toByte() + wave)

    @Test fun commandsAndBounds() {
        assertEquals(0,parse(""""countdownSeconds":0""").countdownSeconds)
        assertFails { parse(""""countdownSeconds":1,"text":"x"""") }
        assertFails { parse(""""countdownSeconds":86401""") }
        assertFails { parse(""""speak":true""") }
        assertFails { parse(""""text":"test"""",ByteArray(44)) }
        assertFails { parse(""""text":"test","speak":true""",ByteArray(44)) }
        assertFails { PhonePush.decode(ByteArray(100)) }
        assertEquals("小欧",parse(""""text":"小欧"""").text)
    }
}
