package local.olo.eyes

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Build
import android.speech.*
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import local.olo.core.wakeMatches
import okhttp3.*
import org.json.*
import java.security.KeyStore
import java.text.SimpleDateFormat
import java.util.*
import java.util.concurrent.TimeUnit
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec

object Vault {
    private fun key(): java.security.Key {
        val id = "olo.phone"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        return store.getKey(id,null) ?: KeyGenerator.getInstance("AES","AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(id,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
            generateKey()
        }
    }
    fun seal(value: String): String = Cipher.getInstance("AES/GCM/NoPadding").run {
        init(Cipher.ENCRYPT_MODE,key())
        Base64.encodeToString(iv + doFinal(value.encodeToByteArray()),Base64.NO_WRAP)
    }
    fun read(value: String): String = runCatching {
        val b = Base64.decode(value,Base64.NO_WRAP)
        Cipher.getInstance("AES/GCM/NoPadding").run {
            init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,b,0,12))
            doFinal(b,12,b.size-12).decodeToString()
        }
    }.getOrDefault("")
}

class Phone(private val context: Context) {
    private var recognizer: SpeechRecognizer? = null
    private val http = OkHttpClient.Builder().callTimeout(60,TimeUnit.SECONDS).followRedirects(false).build()
    val offline = Mandarin(context.applicationContext)
    private val nativeOffline get() = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
    val canWake get() = offline.bundled || nativeOffline
    fun finish() { recognizer?.stopListening() }
    fun cancel() {
        offline.cancel()
        recognizer?.destroy()
        recognizer = null
        http.dispatcher.cancelAll()
    }
    fun listen(phrase: String?, result: (String?,String) -> Unit) {
        cancel()
        if(phrase!=null && offline.bundled) return offline.awaitWake(phrase,result)
        if(!SpeechRecognizer.isRecognitionAvailable(context) && !nativeOffline)
            return result(null,"没有系统识别服务，请连接 Mac")
        val r = if(Build.VERSION.SDK_INT >= 31 && nativeOffline) SpeechRecognizer.createOnDeviceSpeechRecognizer(context)
            else if(phrase==null) SpeechRecognizer.createSpeechRecognizer(context)
            else return result(null,"当前系统不支持离线唤醒")
        recognizer = r
        fun finish(text: String?, error: String) {
            if(recognizer !== r) return
            recognizer = null
            r.destroy()
            result(text,error)
        }
        r.setRecognitionListener(object : RecognitionListener {
            override fun onResults(bundle: Bundle) {
                val text = bundle.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                finish(text?.takeIf { phrase==null || wakeMatches(it,phrase) },"")
            }
            override fun onPartialResults(bundle: Bundle) {
                if(phrase!=null) bundle.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull { wakeMatches(it,phrase) }?.let { finish(it,"") }
            }
            override fun onError(code: Int) = finish(null,if(code == 6 || code == 7) "" else "系统语音识别失败 ($code)")
            override fun onReadyForSpeech(params: Bundle?) {}
            override fun onRmsChanged(rms: Float) {}
            override fun onBeginningOfSpeech() {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
        r.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE,"zh-CN")
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS,true)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true)
        })
    }

    fun local(text:String):String? {
        val local = when(text.trim('。','？','?')) {
            "几点了","现在几点","现在几点了" -> "现在是HH点mm分"
            "今天几号","今天星期几","今天是几月几号" -> "今天是M月d日，EEEE"
            else -> null
        }
        return local?.let { SimpleDateFormat(it,Locale.CHINA).format(Date()) }
    }

    fun complete(base:String,model:String,token:String,payload:JSONObject):JSONObject {
        require(model.isNotBlank() && base.isNotBlank()) { "请先设置独立模型，或连接 Mac" }
        val url=endpoint(base,"/chat/completions")
        fun fetch(withTools:Boolean):JSONObject {
            val req=requestTo(url,token,payload.put("model",model.trim()))
            return http.newCall(req).execute().use { response ->
                if(withTools && response.code in listOf(400,422)) {
                    response.close()
                    payload.remove("tools")
                    return fetch(false)
                }
                check(response.isSuccessful) { "模型请求失败 · HTTP ${response.code}" }
                val source=checkNotNull(response.body).source()
                check(!source.request(1_048_577)) { "模型返回内容过大" }
                val root=JSONObject(source.readUtf8())
                root.getJSONArray("choices").getJSONObject(0).getJSONObject("message")
                    .put("usage",root.optJSONObject("usage"))
                    .put("context_window",root.opt("context_window"))
            }
        }
        return fetch(payload.has("tools"))
    }
}
