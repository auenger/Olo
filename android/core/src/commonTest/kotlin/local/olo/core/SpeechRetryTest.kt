package local.olo.core

import kotlin.test.*

class SpeechRetryTest {
    @Test fun retry() {
        val gate=SpeechRetry()
        gate.failure(100)
        assertFalse(gate.paused(101,60))
        gate.failure(200)
        assertTrue(gate.paused(60199,60))
        assertFalse(gate.paused(60200,60))
        assertFalse(gate.paused(30200,30))
        gate.failure(60300)
        assertTrue(gate.paused(60400,60))
        gate.success()
        assertFalse(gate.paused(60401,60))
    }
}
