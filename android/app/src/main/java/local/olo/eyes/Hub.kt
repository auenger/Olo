package local.olo.eyes

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import local.olo.core.*
import java.io.DataInputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

@Suppress("DEPRECATION")
class Discovery(private val nsd: NsdManager, private val changed: (List<NsdServiceInfo>) -> Unit,
                private val error: (String) -> Unit) : NsdManager.DiscoveryListener {
    private val main = Handler(Looper.getMainLooper())
    private val found = linkedMapOf<String,NsdServiceInfo>()
    private var active = true
    fun start() {
        runCatching { nsd.discoverServices("_ololink._tcp.", NsdManager.PROTOCOL_DNS_SD, this) }
            .onFailure { error("搜索失败，请检查无线网络") }
    }
    fun stop() {
        active = false
        runCatching { nsd.stopServiceDiscovery(this) }
    }
    fun resolve(service: NsdServiceInfo, connect: (InetSocketAddress) -> Unit) {
        runCatching { nsd.resolveService(service,object : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, code: Int) {
                main.post { if(active) error("解析失败，请重新搜索") }
            }
            override fun onServiceResolved(info: NsdServiceInfo) {
                main.post {
                    if(active) {
                        val host = info.host
                        if (host == null || info.port !in 1..65535) error("无效地址，请重新搜索")
                        else connect(InetSocketAddress(host,info.port))
                    }
                }
            }
        }) }.onFailure { if(active) error("解析失败，请重新搜索") }
    }
    override fun onServiceFound(info: NsdServiceInfo) {
        main.post { if(active) { found[info.serviceName] = info; changed(found.values.toList()) } }
    }
    override fun onServiceLost(info: NsdServiceInfo) {
        main.post { if(active) { found.remove(info.serviceName); changed(found.values.toList()) } }
    }
    override fun onStartDiscoveryFailed(type: String, code: Int) {
        main.post { if(active) error("搜索失败，请重试") }
    }
    override fun onStopDiscoveryFailed(type: String, code: Int) {}
    override fun onDiscoveryStarted(type: String) {}
    override fun onDiscoveryStopped(type: String) {}
}

class Hub(private val onCode: () -> Unit, private val onConnected: () -> Unit,
          private val receive: (Kind,ByteArray) -> Unit,
          private val ended: (String) -> Unit, private val resume: ByteArray?,
          private val remember: (ByteArray) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val socket = Socket()
    private val writer = Executors.newSingleThreadExecutor()
    private val digits = ArrayBlockingQueue<String>(1)
    private lateinit var session: PhoneSession
    @Volatile private var closed = false
    private fun post(block: () -> Unit) { main.post { if(!closed) block() } }

    fun connect(address: InetSocketAddress) = thread(name="Olo Link") {
        var reason = "连接中断，请重新配对"
        try {
            session = PhoneSession(JvmCrypto(),resume,Effects.names.toList())
            socket.connect(address,7000)
            socket.tcpNoDelay = true
            val input = DataInputStream(socket.getInputStream())
            val output = socket.getOutputStream()
            while(!closed) {
                socket.soTimeout = session.timeoutSeconds * 1000
                val header = session.readSize(input.readUnsignedByte())
                val size = if(header == 4) session.extendedSize(input.readInt()) else header
                val record = ByteArray(size).also { input.readFully(it) }
                // Heartbeats and asynchronously queued payloads share one TX sequence.
                val step = synchronized(session) {
                    session.accept(record).also { it.outbound?.let(output::write) }
                }
                if(step.needsCode) {
                    post(onCode)
                    reason = "配对超时，请重试"
                    val pin = digits.poll(session.timeoutSeconds.toLong(),TimeUnit.SECONDS) ?: return@thread
                    if(closed) return@thread
                    reason = "配对码错误，请重新配对"
                    output.write(session.submit(pin))
                    reason = "Mac 未批准或配对超时"
                }
                if(step.connected) {
                    reason = "连接中断，请重新配对"
                    post(onConnected)
                }
                step.credential?.let { key -> post { remember(key) } }
                step.kind?.let { kind -> post { receive(kind,requireNotNull(step.payload)) } }
            }
        } catch (_: Exception) {
            // A pending read is also interrupted by a local disconnect.
        } finally {
            val message = reason
            post { close(); ended(message) }
        }
    }

    fun submit(code: String) { digits.offer(code) }
    fun send(kind: Kind, data: ByteArray = byteArrayOf()) {
        if(closed) return
        runCatching {
            writer.execute {
                try { synchronized(session) { socket.getOutputStream().write(session.send(kind,data)) } }
                catch (_: Exception) { runCatching { socket.close() } }
            }
        }
    }
    fun close() {
        closed = true
        digits.offer("")
        writer.shutdownNow()
        runCatching { socket.close() }
    }
}
