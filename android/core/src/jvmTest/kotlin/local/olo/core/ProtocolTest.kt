package local.olo.core

import kotlin.test.*
import java.util.Base64
import java.util.Properties

class ProtocolTest {
    private val ref = Properties().apply {
        ProtocolTest::class.java.getResourceAsStream("/swift.properties")!!.use { load(it) }
    }
    private fun record(name: String): ByteArray {
        val bytes = Base64.getDecoder().decode(ref.getProperty(name))
        return bytes.copyOfRange(if(bytes[0].toInt()==0) 5 else 1,bytes.size)
    }
    private fun checkFrame(name: String, actual: ByteArray) =
        assertEquals(ref.getProperty(name),Base64.getEncoder().encodeToString(frame(actual)))
    private val link = Link(JvmCrypto(ByteArray(32){2},ByteArray(32){2}))
    @Test fun compatibleWithSwift() {
        checkFrame("hello",link.begin(record("commit")))
        link.reveal(record("reveal"))
        checkFrame("confirm",link.confirm(ref.getProperty("digits")))
        link.approve(record("approved"))
        val ping = record("ping")
        assertFails { link.receive(ping.clone().apply { this[lastIndex]++ }) }
        assertEquals(Kind.PING,link.receive(ping).first)
        assertFails { link.receive(ping) }
        checkFrame("pong",link.send(Kind.PONG))
        checkFrame("ready",link.send(Kind.READY,"[\"下雪\",\"countdown.v1\"]".encodeToByteArray()))
        assertEquals(Kind.PUSH,link.receive(record("push")).first)
        assertEquals(Kind.REMEMBERED,link.receive(record("remembered")).first)
        checkFrame("pcm",link.send(Kind.STREAM,byteArrayOf(0,0,1,0)))
        assertFails { link.send(Kind.STREAM,byteArrayOf(0)) }
    }
    @Test fun resumeWithSwiftHub() {
        link.begin(record("commit"))
        link.reveal(record("reveal"))
        link.confirm(ref.getProperty("digits"))
        assertNull(link.credential)
        link.approve(record("approved"))
        val key = assertNotNull(link.credential)
        assertEquals(ref.getProperty("discovery"),resumeName(key,JvmCrypto()::hash))
        fun reconnect(secret: ByteArray): Link {
            val peer=Link(JvmCrypto(ByteArray(32){4},ByteArray(32){4}),secret)
            checkFrame("resumeHello",peer.begin(record("resumeCommit")))
            peer.reveal(record("resumeReveal"))
            assertFails { peer.confirm(ref.getProperty("digits")) }
            return peer
        }
        val peer=reconnect(key)
        checkFrame("resumeConfirm",peer.reconnect())
        assertFails { peer.approve(record("approved")) }
        peer.approve(record("resumeApproved"))
        assertFails { peer.receive(record("ping")) }
        assertEquals(Kind.PING,peer.receive(record("resumePing")).first)
        checkFrame("resumePong",peer.send(Kind.PONG))
        val invalid=reconnect(ByteArray(32))
        invalid.reconnect()
        assertFails { invalid.approve(record("resumeApproved")) }
    }

    @Test fun wrongPinClosesSession() {
        link.begin(record("commit"))
        link.reveal(record("reveal"))
        assertFails { link.confirm("0000") }
        assertFails { link.confirm(ref.getProperty("digits")) }
    }
}
