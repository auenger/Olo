package local.olo.eyes

import android.annotation.SuppressLint
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import android.content.Context
import android.media.*
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.io.ByteArrayOutputStream
import java.util.Locale
import kotlin.concurrent.thread
import kotlin.math.abs
import local.olo.core.SpeechGate

class Mic {
    @Volatile private var stopped = false
    @SuppressLint("MissingPermission")
    fun record(timeout: Int, level: (Float) -> Unit, result: (ByteArray?,String) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        thread(name="Olo mic") {
            var mic: AudioRecord? = null
            var error = ""
            var bytes: ByteArray? = null
            try {
                val mono = AudioFormat.CHANNEL_IN_MONO
                val pcm = AudioFormat.ENCODING_PCM_16BIT
                mic = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION,16000,mono,pcm,
                    maxOf(8192, AudioRecord.getMinBufferSize(16000,mono,pcm)*2))
                mic.startRecording()
                check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                val data = ByteArrayOutputStream()
                val block = ShortArray(800)
                val gate = SpeechGate(timeout)
                while (!stopped && data.size() < 480000) {
                    val n = mic.read(block,0,minOf(block.size,(480000-data.size())/2))
                    check(n > 0)
                    var energy = 0L
                    for (i in 0 until n) {
                        val x = block[i].toInt()
                        energy += abs(x)
                        data.write(x)
                        data.write(x shr 8)
                    }
                    val amplitude = energy.toFloat()/n/32768f
                    main.post { level((amplitude * 12).coerceAtMost(1f)) }
                    if(gate.finished(data.size()/32,amplitude)) break
                }
                if(data.size() >= 6400 && gate.spoken) bytes = data.toByteArray()
                else error = "未检测到语音"
            } catch (_: Exception) { error = "麦克风不可用，请检查权限或占用" }
            finally { mic?.release() }
            main.post { result(bytes,error) }
        }
    }
    fun stop() { stopped = true }
}

private class Wav(private val bytes: ByteArray): MediaDataSource() {
    override fun getSize() = bytes.size.toLong()
    override fun close() {}
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (position !in 0L until getSize()) return -1
        val count = minOf(size,bytes.size-position.toInt())
        bytes.copyInto(buffer,offset,position.toInt(),position.toInt()+count)
        return count
    }
}

class Speaker(context: Context, private val state: (Boolean,String) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var available = false
    private data class Clip(val audio: ByteArray?,val text: String,val report: ((Boolean)->Unit)?,val completed: ((Boolean)->Unit)?)
    private val queue = ArrayDeque<Clip>()
    private var player: MediaPlayer? = null
    private var active: Clip? = null
    private var serial = 0
    private var startedId = -1
    var systemStatus by androidx.compose.runtime.mutableStateOf("正在连接系统朗读服务")
        private set
    private fun watch(id:Int, delay:Long, onlyStart:Boolean) {
        main.postDelayed({
            if(serial==id && (!onlyStart || startedId!=id)) {
                systemStatus=if(onlyStart) "系统朗读未启动，请检查引擎联网权限或改用外部 TTS" else "系统朗读超时"
                tts?.stop()
                finish(systemStatus)
            }
        },delay)
    }
    init {
        tts = TextToSpeech(context.applicationContext) { code ->
            main.post {
                val engine = tts ?: return@post
                available = code == TextToSpeech.SUCCESS && engine.setLanguage(Locale.SIMPLIFIED_CHINESE) >= 0
                systemStatus=if(available) "中文引擎已连接 · 请试听" else "当前系统无可用中文引擎"
                engine.setOnUtteranceProgressListener(object: UtteranceProgressListener() {
                    override fun onStart(id: String) { main.post { if(id == serial.toString()) { startedId=serial; systemStatus="已开始系统朗读"; active?.report?.invoke(true) } } }
                    override fun onDone(id: String) { main.post { if(id == serial.toString()) { systemStatus="系统朗读完成"; finish() } } }
                    @Deprecated("Platform callback")
                    override fun onError(id: String) { main.post { if(id == serial.toString()) { systemStatus="系统朗读失败"; finish(systemStatus) } } }
                })
            }
        }
    }
    fun play(bytes: ByteArray?, text: String = "", completed: ((Boolean)->Unit)? = null, receipt: ((Boolean)->Unit)? = null) {
        queue.add(Clip(bytes,text,receipt,completed))
        if(active == null) next()
    }
    private fun next() {
        val item = queue.removeFirstOrNull() ?: return state(false,"")
        active = item
        val id = ++serial
        state(true,"")
        if (item.audio == null) {
            if (!available || tts?.speak(item.text.take(3900),TextToSpeech.QUEUE_FLUSH,null,id.toString()) != TextToSpeech.SUCCESS)
                finish("系统中文朗读不可用，请选择其他语音来源")
            else { watch(id,6000,true); watch(id,120000,false) }
            return
        }
        try {
            val p = MediaPlayer()
            player = p
            p.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            p.setDataSource(Wav(item.audio))
            p.setOnPreparedListener {
                if(serial == id) {
                    runCatching { it.start(); startedId=id }.onSuccess { item.report?.invoke(true) }.onFailure { finish("无法开始播放") }
                }
            }
            p.setOnCompletionListener { if(serial == id) finish() }
            p.setOnErrorListener { _,_,_ -> if(serial == id) finish("音频播放失败"); true }
            p.prepareAsync()
            main.postDelayed({ if(serial==id && startedId!=id) finish("无法开始播放") },6000)
        } catch (_: Exception) { finish("无法读取音频") }
    }
    private fun finish(error: String = "") {
        val completed=active?.completed
        serial++
        if(error.isNotEmpty()) active?.report?.invoke(false)
        player?.release()
        player = null
        active = null
        completed?.invoke(error.isEmpty())
        if(active==null) {
            if(queue.isEmpty()) state(false,if(completed==null) error else "") else next()
        }
    }
    fun stop() {
        queue.clear()
        tts?.stop()
        active=null
        finish()
    }
    fun close() { stop(); tts?.shutdown(); tts = null }
}
