package local.olo.eyes

import android.annotation.SuppressLint
import android.content.Context
import android.media.*
import android.os.Handler
import android.os.Looper
import local.olo.core.wakeMatches
import org.json.JSONArray
import org.json.JSONObject
import org.vosk.Model
import org.vosk.Recognizer
import java.io.File
import java.util.concurrent.Executors
import java.util.zip.ZipInputStream

// Only an explicitly enabled foreground listener owns this recorder.
// All decoder operations are serialized, including cancellation and model release.
class Mandarin(private val context: Context) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var model: Model? = null
    @Volatile private var ticket = 0
    val bundled = context.assets.list("")?.contains("mandarin.zip") == true

    private fun model(): Model {
        model?.let { return it }
        val dir = File(context.noBackupFilesDir,"vosk-model-small-cn-0.22")
        val ready = File(dir,"installed")
        if(!ready.exists()) {
            ZipInputStream(context.assets.open("mandarin.zip").buffered()).use { zip ->
                while(true) {
                    val entry=zip.nextEntry ?: break
                    if(entry.isDirectory) continue
                    val f=File(dir,entry.name.substringAfter('/'))
                    require(f.canonicalPath.startsWith(dir.canonicalPath+"/"))
                    f.parentFile?.mkdirs()
                    f.outputStream().use { zip.copyTo(it) }
                }
            }
            ready.createNewFile()
        }
        return Model(dir.path).also { model=it }
    }
    private fun decoder(phrase: String?): Recognizer {
        if(phrase==null) return Recognizer(model(),16000f)
        val spaced=phrase.filter { it.isLetterOrDigit() }.toList().joinToString(" ")
        val grammar=JSONArray().put(spaced).put("[unk]")
        return Recognizer(model(),16000f,grammar.toString())
    }
    fun transcribe(bytes: ByteArray, phrase: String? = null): String = decoder(phrase).use { r ->
        val words = StringBuilder()
        var start=0
        while(start<bytes.size) {
            val end=minOf(start+4000,bytes.size)
            if(r.acceptWaveForm(bytes.copyOfRange(start,end),end-start)) words.append(JSONObject(r.result).optString("text"))
            start=end
        }
        words.append(JSONObject(r.finalResult).optString("text")).toString().replace(" ","")
    }
    fun decode(bytes: ByteArray, result: (String?) -> Unit) {
        val session=++ticket
        worker.execute {
            val text=runCatching { transcribe(bytes) }.getOrNull()
            main.post { if(ticket==session) result(text) }
        }
    }
    @SuppressLint("MissingPermission")
    fun awaitWake(phrase: String, result: (String?,String) -> Unit) {
        val session=++ticket
        worker.execute {
            val outcome=runCatching {
                decoder(phrase).use { r ->
                    if(session!=ticket) return@execute
                    val mono=AudioFormat.CHANNEL_IN_MONO
                    val format=AudioFormat.ENCODING_PCM_16BIT
                    val recorder=AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION,16000,mono,format,
                        maxOf(16384,AudioRecord.getMinBufferSize(16000,mono,format)*2))
                    try {
                        recorder.startRecording()
                        check(recorder.recordingState==AudioRecord.RECORDSTATE_RECORDING)
                        val buf=ShortArray(1600)
                        while(session==ticket) {
                            val count=recorder.read(buf,0,buf.size)
                            check(count>0)
                            val text=if(r.acceptWaveForm(buf,count)) JSONObject(r.result).optString("text")
                                else JSONObject(r.partialResult).optString("partial")
                            if(wakeMatches(text,phrase)) break
                        }
                    } finally { recorder.release() }
                }
            }
            main.post {
                if(ticket==session) {
                    if(outcome.isSuccess) result(phrase,"") else result(null,"离线唤醒暂不可用，请检查麦克风")
                }
            }
        }
    }
    fun cancel() { ticket++ }
    fun close() {
        cancel()
        worker.execute { model?.close(); model=null }
        worker.shutdown()
    }
}
