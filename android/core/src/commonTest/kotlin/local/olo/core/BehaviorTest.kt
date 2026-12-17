package local.olo.core

import kotlin.test.*

class BehaviorTest {
    @Test fun animationCatalog() {
        assertEquals(73,Effects.names.size)
        assertTrue(Effects.names.all { Effects.find(it)!=null })
        val bag=ShuffleBag()
        repeat(3) {
            val cycle=List(55) { bag.next() }
            assertEquals(55,cycle.toSet().size)
            assertTrue(cycle.none { it in Effects.states || it in Effects.weather.drop(14) })
        }
    }
    @Test fun timer() {
        val t=Timer(3661,100)
        assertEquals("1:01:01",t.label(100))
        assertEquals("01:01",t.label(3600100))
        assertEquals("00:01",t.label(3661099))
        assertEquals("00:00",t.label(3661100))
    }
    @Test fun handsFree() {
        assertTrue(wakeMatches("小鸥，小欧！","小欧小欧"))
        assertFalse(wakeMatches("小欧","小欧小欧"))
        assertTrue(wakeMatches("桌面助手","桌面助手"))
        val gate=SpeechGate(5)
        assertFalse(gate.finished(50,.5f))
        assertTrue(gate.finished(5000,.0f))
        assertFalse(gate.spoken)
        val live=SpeechGate(8)
        for(ms in 50..300 step 50) assertFalse(live.finished(ms,.05f))
        assertTrue(live.spoken)
        assertFalse(live.finished(900,0f))
        assertTrue(live.finished(1200,0f))
    }
    @Test fun packetBoundaries() {
        assertFalse(Kind.PUSH.valid(2000001,false))
        assertTrue(Kind.PART.valid(2000000,false))
        assertTrue(Kind.STREAM.valid(480000,true))
        assertFalse(Kind.STREAM.valid(480002,true))
        assertFalse(Kind.RECEIPT.valid(100,false))
        assertFalse(Kind.PING.valid(0,true))
    }
}
