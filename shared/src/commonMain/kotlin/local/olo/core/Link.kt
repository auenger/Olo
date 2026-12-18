package local.olo.core

// The protocol's historical "/iOS" label identifies the phone role on both platforms.
enum class Kind(val id: Int) {
    PING(21), PONG(22), EYES(23), TRANSCRIBE(24), CHAT(25), TRANSCRIPT(26), REPLY(27), FAILURE(28),
    SPOKEN_CHAT(29), SYNTHESIZING(30), WAVE(31), STREAM(32), PART(33), TAIL(34), STOP(35), END(36),
    EXPRESSIVE(37), REACTION(38), READY(39), PUSH(40), RECEIPT(41), REMEMBERED(42);

    fun valid(size: Int, outgoing: Boolean): Boolean = when(this) {
        PING, EYES, REMEMBERED -> !outgoing && size == 0
        PONG -> outgoing && size == 0
        END -> !outgoing && size == 1
        STOP -> outgoing && size == 1
        READY -> outgoing && size in 1..8192
        RECEIPT -> outgoing && size in 1..1024
        PUSH -> !outgoing && size in 1..2000000
        REACTION -> !outgoing && size in 1..32
        TRANSCRIBE, CHAT, SPOKEN_CHAT, EXPRESSIVE, STREAM -> outgoing && size in 2..480000 && size % 2 == 0
        WAVE, PART -> !outgoing && size in 44..2000000
        else -> !outgoing && size in 1..8192
    }
}

interface Crypto {
    val hello: ByteArray
    fun agree(remote: ByteArray): ByteArray
    fun hash(bytes: ByteArray): ByteArray
    fun mac(key: ByteArray, bytes: ByteArray): ByteArray
    fun equal(a: ByteArray, b: ByteArray): Boolean
}

private fun Long.be() = ByteArray(8) { (this ushr (56 - it * 8)).toByte() }
fun frame(record: ByteArray): ByteArray {
    val n = record.size
    val prefix = if (n <= 41 || (n == 65 && record[0].toInt() == 17)) byteArrayOf(n.toByte())
        else byteArrayOf(0) + n.toLong().be().copyOfRange(4,8)
    return prefix + record
}

const val RESUME_CAPABILITY = "reconnect.v1"
const val RESUME_PREFIX = "Olo-R-"

fun resumeName(secret: ByteArray, hash: (ByteArray) -> ByteArray): String {
    require(secret.size == 32)
    return RESUME_PREFIX + hash("OloLink2/discovery".encodeToByteArray() + secret)
        .take(12).joinToString("") { (it.toInt() and 255).toString(16).padStart(2,'0') }
}

internal class Link(private val crypto: Crypto, private val resume: ByteArray? = null) {
    private var pairingKey: ByteArray? = null
    val credential get() = if (phase == Phase.ONLINE) pairingKey?.copyOf() else null
    internal enum class Phase { START, REVEAL, CODE, APPROVAL, ONLINE, CLOSED }
    internal var phase = Phase.START
        private set
    private lateinit var commitment: ByteArray
    private lateinit var key: ByteArray
    private var code = ""
    private var rx = 0L
    private var tx = 0L
    private val hub = "OloLink2/Mac".encodeToByteArray()
    private val client = "OloLink2/iOS".encodeToByteArray()

    fun begin(record: ByteArray): ByteArray {
        require(phase == Phase.START && record.size == 33 && record[0].toInt() == 16)
        commitment = record.copyOfRange(1,33)
        phase = Phase.REVEAL
        return byteArrayOf(17) + crypto.hello
    }

    fun reveal(record: ByteArray) {
        require(phase == Phase.REVEAL && record.size == 65 && record[0].toInt() == 18)
        val peer = record.copyOfRange(1,65)
        require(crypto.equal(commitment, crypto.hash(hub + "/commit".encodeToByteArray() + peer)))
        val salt = crypto.hash(hub + peer + "/iOS".encodeToByteArray() + crypto.hello)
        val shared = crypto.agree(peer.copyOfRange(0,32))
        require(shared.size == 32 && shared.any { it != 0.toByte() })
        val prk = crypto.mac(salt, shared)
        fun derive(name: String) = crypto.mac(prk, name.encodeToByteArray() + byteArrayOf(1))
        if (resume != null) {
            require(resume.size == 32)
            key = crypto.mac(resume, derive("OloLink2/resume"))
            phase = Phase.CODE
            return
        }
        pairingKey = derive("OloLink2/pairing")
        key = derive("OloLink2/frames")
        val number = derive("OloLink2/SAS").take(4).fold(0L) { n,b -> n * 256 + (b.toInt() and 255) }
        code = (number % 10000).toString().padStart(4,'0')
        phase = Phase.CODE
    }

    fun reconnect(): ByteArray {
        require(resume != null && phase == Phase.CODE)
        phase = Phase.APPROVAL
        return sign(byteArrayOf(19))
    }

    fun confirm(input: String): ByteArray {
        require(resume == null && phase == Phase.CODE)
        phase = Phase.CLOSED
        require(code == input) { "配对码错误，请在 Mac 重新开始配对" }
        code = ""
        phase = Phase.APPROVAL
        return sign(byteArrayOf(19))
    }

    private fun sign(body: ByteArray) = body + crypto.mac(key, client + body)
    private fun verify(record: ByteArray): ByteArray {
        val body = record.copyOfRange(0,record.size - 32)
        require(crypto.equal(crypto.mac(key, hub + body), record.copyOfRange(body.size,record.size)))
        return body
    }

    fun approve(record: ByteArray) {
        require(phase == Phase.APPROVAL && record.size == 33 && verify(record)[0].toInt() == 20)
        phase = Phase.ONLINE
    }

    fun send(kind: Kind, data: ByteArray = byteArrayOf()): ByteArray {
        require(phase == Phase.ONLINE && kind.valid(data.size,true))
        return sign(byteArrayOf(kind.id.toByte()) + (++tx).be() + data)
    }

    fun receive(record: ByteArray): Pair<Kind, ByteArray> {
        require(phase == Phase.ONLINE && record.size in 41..2000041)
        val kind = Kind.entries.first { it.id == record[0].toInt() }
        require(kind.valid(record.size - 41,false))
        val body = verify(record)
        require(body.copyOfRange(1,9).contentEquals((rx + 1).be()))
        rx++
        return kind to body.copyOfRange(9,body.size)
    }
}
