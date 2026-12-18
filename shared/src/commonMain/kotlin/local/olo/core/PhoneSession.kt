package local.olo.core

import kotlinx.serialization.json.*

// The platform serializes accept/submit/send and writes outbound bytes in that order.
class SessionStep internal constructor(
    val outbound: ByteArray? = null,
    val needsCode: Boolean = false,
    val connected: Boolean = false,
    val credential: ByteArray? = null,
    val kind: Kind? = null,
    val payload: ByteArray? = null
)

class PhoneSession(crypto: Crypto, private val resume: ByteArray?, names: List<String>) {
    private val link = Link(crypto, resume)
    private val capabilities = JsonArray((names + "countdown.v1" +
        if (resume == null) listOf(RESUME_CAPABILITY) else emptyList())
        .distinct().map(::JsonPrimitive)).toString().encodeToByteArray()
    private var announced = false
    val timeoutSeconds get() = when (link.phase) {
        Link.Phase.CODE -> 90
        Link.Phase.APPROVAL -> if (resume == null) 90 else 10
        else -> 10
    }

    // A zero prefix is followed by an unsigned 32-bit length. Check before allocation.
    @Throws(Exception::class)
    fun readSize(prefix: Int): Int = when (link.phase) {
        Link.Phase.START, Link.Phase.APPROVAL -> 33.also { require(prefix == it) }
        Link.Phase.REVEAL -> 65.also { require(prefix == it) }
        Link.Phase.ONLINE -> if (prefix == 0) 4 else 41.also { require(prefix == it) }
        else -> error("Unexpected frame")
    }

    @Throws(Exception::class)
    fun extendedSize(length: Int): Int {
        require(link.phase == Link.Phase.ONLINE && length in 42..2000041)
        return length
    }

    @Throws(Exception::class)
    fun submit(digits: String) = frame(link.confirm(digits))

    @Throws(Exception::class)
    fun send(kind: Kind, data: ByteArray): ByteArray {
        require(announced)
        return frame(link.send(kind, data))
    }

    @Throws(Exception::class)
    fun accept(record: ByteArray): SessionStep = when (link.phase) {
        Link.Phase.START -> SessionStep(outbound = frame(link.begin(record)))
        Link.Phase.REVEAL -> {
            link.reveal(record)
            if (resume == null) SessionStep(needsCode = true)
            else SessionStep(outbound = frame(link.reconnect()))
        }
        Link.Phase.APPROVAL -> { link.approve(record); SessionStep() }
        Link.Phase.ONLINE -> {
            val (kind, payload) = link.receive(record)
            require(announced || kind == Kind.PING)
            when (kind) {
                Kind.PING -> {
                    val pong = frame(link.send(Kind.PONG))
                    if (announced) SessionStep(outbound = pong)
                    else {
                        announced = true
                        SessionStep(outbound = pong + send(Kind.READY, capabilities), connected = true)
                    }
                }
                Kind.REMEMBERED -> SessionStep(credential = link.credential)
                else -> SessionStep(kind = kind, payload = payload)
            }
        }
        else -> error("Unexpected record")
    }
}

// Payload layout: one JSON line followed by optional WAV bytes.
class PhonePush private constructor(
    val id: String, val text: String, val speak: Boolean, val reaction: String?,
    val countdownSeconds: Int?, val wave: ByteArray?
) {
    fun receipt(accepted: Boolean, message: String) = buildJsonObject {
        put("id", id)
        put("accepted", accepted)
        put("message", message)
    }.toString().encodeToByteArray()

    companion object {
        @Throws(Exception::class)
        fun decode(data: ByteArray): PhonePush {
            val split = data.indexOf(10)
            require(split in 1..16384 && data.size <= 2000000)
            val packet = Json.parseToJsonElement(data.decodeToString(0, split, true)).jsonObject
            val cmd = packet.getValue("command").jsonObject
            fun JsonObject.string(key: String) = this[key]?.jsonPrimitive?.let {
                require(it.isString)
                it.content
            }
            val id = requireNotNull(packet.string("id"))
            require(id.matches(Regex("[a-fA-F0-9]{8}(-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}")))
            val text = cmd.string("text").orEmpty().trim()
            val speak = cmd["speak"]?.jsonPrimitive?.let { require(!it.isString); it.boolean } ?: false
            val reaction = cmd.string("reaction")
            val seconds = cmd["countdownSeconds"]?.jsonPrimitive?.let { require(!it.isString); it.int }
            if (seconds != null) require(seconds in 0..86400 && text.isEmpty() && !speak && reaction == null)
            else {
                require(reaction == null || reaction.encodeToByteArray().size in 1..96)
                require(text.isNotEmpty() || (!speak && reaction != null))
                require(text.encodeToByteArray().size <= 6000 && text.codePointCount() <= if (speak) 100 else 1000)
            }
            val wave = if (split == data.lastIndex) null else data.copyOfRange(split + 1, data.size).also {
                require(speak && it.size >= 44 && it.decodeToString(0,4) == "RIFF")
            }
            return PhonePush(id, text, speak, reaction, seconds, wave)
        }

        private fun String.codePointCount() = count { !it.isLowSurrogate() }
    }
}
