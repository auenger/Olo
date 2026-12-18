package local.olo.core

import java.util.Base64
import java.util.Properties
import kotlin.test.*

class MobileSessionTest {
    private val ref = Properties().apply {
        MobileSessionTest::class.java.getResourceAsStream("/swift.properties")!!.use { load(it) }
    }

    private fun bytes(name: String) = Base64.getDecoder().decode(ref.getProperty(name))
    private fun PhoneSession.consume(name: String): SessionStep {
        val raw = bytes(name)
        var n = readSize(raw.first().toInt())
        if (n == 4) n = extendedSize(java.nio.ByteBuffer.wrap(raw,1,4).int)
        assertTrue(raw.size - n in listOf(1,5))
        return accept(raw.copyOfRange(raw.size - n,raw.size))
    }

    @Test fun manualThenAutomatic() {
        val session = PhoneSession(JvmCrypto(ByteArray(32){2}, ByteArray(32){2}),null,listOf("下雪"))
        assertFails { session.readSize(0) }
        assertContentEquals(bytes("hello"),session.consume("commit").outbound)
        assertTrue(session.consume("reveal").needsCode)
        assertEquals(90,session.timeoutSeconds)
        assertContentEquals(bytes("confirm"),session.submit(ref.getProperty("digits")))
        assertFalse(session.consume("approved").connected)
        assertFails { session.send(Kind.PONG,byteArrayOf()) }
        val first = session.consume("ping")
        assertTrue(first.connected)
        assertEquals(10,session.timeoutSeconds)
        assertContentEquals(bytes("pong"),first.outbound!!.copyOf(42))
        assertTrue(first.outbound!!.decodeToString().contains(RESUME_CAPABILITY))
        assertFails { session.consume("ping") }
        assertFails { session.extendedSize(-1) }
        assertFails { session.extendedSize(2_000_042) }
        val push = PhonePush.decode(session.consume("push").payload!!)
        assertEquals("下雪",push.reaction)
        assertContains(push.receipt(true,"OK").decodeToString(),push.id)
        val saved = assertNotNull(session.consume("remembered").credential)
        val next = PhoneSession(JvmCrypto(ByteArray(32){4},ByteArray(32){4}),saved,listOf("下雪"))
        assertContentEquals(bytes("resumeHello"),next.consume("resumeCommit").outbound)
        val response = next.consume("resumeReveal")
        assertFalse(response.needsCode)
        assertContentEquals(bytes("resumeConfirm"),response.outbound)
        assertFails { next.consume("approved") }
        next.consume("resumeApproved")
        val online = next.consume("resumePing")
        assertTrue(online.connected)
        assertFalse(online.outbound!!.decodeToString().contains(RESUME_CAPABILITY))
    }

    @Test fun reconnectPolicy() {
        val policy = Reconnect()
        val crypto = JvmCrypto()
        val secret = ByteArray(32) { 7 }
        val target = resumeName(secret,crypto::hash)
        assertFalse(policy.shouldBrowse(true,false,false))
        assertTrue(policy.shouldBrowse(true,true,false))
        policy.remember(secret,crypto)
        assertTrue(policy.shouldBrowse(true,false,false))
        assertFalse(policy.shouldBrowse(false,true,false))
        assertFalse(policy.shouldBrowse(true,true,true))
        assertEquals(DiscoveryAction.IGNORE,policy.inspect(target+"X",false))
        assertEquals(DiscoveryAction.MANUAL,policy.inspect("Olo Hub",false))
        assertEquals(DiscoveryAction.RETRY,policy.inspect(target,true))
        assertEquals(DiscoveryAction.RESUME,policy.inspect(target,false))
        assertEquals(0,policy.nextRetry(false,false))
        assertEquals(listOf(1,2,4,8,16,30,30),List(7){policy.nextRetry(true,false)})
        policy.pause()
        assertNull(policy.credential)
        assertEquals(0,policy.nextRetry(true,false))
        policy.resume()
        assertContentEquals(secret,policy.credential)
        assertEquals(1,policy.nextRetry(true,false))
        assertContentEquals(secret,policy.begin(target,false)?.secret)
        assertFalse(policy.connected(true))
        assertTrue(policy.disconnected())
        assertTrue(policy.begin(target,false) != null)
        assertTrue(policy.connected(false))
        assertFalse(policy.disconnected())
        assertEquals(1,policy.nextRetry(true,false))
        policy.forget()
        assertNull(policy.begin(target,false))
        assertFalse(policy.remembered)
        assertEquals(DiscoveryAction.IGNORE,policy.inspect(target,false))
    }
}
