package local.olo.eyes

import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.TimeUnit

enum class Reader(val label:String) { HUB("Mac 合成"), SYSTEM("手机系统"), REMOTE("外部 TTS") }

internal fun endpoint(base:String, suffix:String): HttpUrl {
    val url=base.trim().trimEnd('/').toHttpUrl()
    val ip=url.host.split('.').mapNotNull { it.toIntOrNull() }
    val lan=url.host=="localhost" || url.host=="::1" || url.host.endsWith(".local") ||
        (url.host.split('.').size==4 && ip.size==4 && ip.all { it in 0..255 } &&
            (ip[0]==10 || ip[0]==127 || ip[0]==192 && ip[1]==168 || ip[0]==172 && ip[1] in 16..31))
    require((url.isHttps || lan) && url.username.isEmpty() && url.password.isEmpty() &&
        url.query==null && url.fragment==null) { "公网请使用 HTTPS，地址请勿包含凭据" }
    val path=url.encodedPath.trimEnd('/')
    return url.newBuilder().encodedPath(when {
        path.endsWith(suffix) -> path
        path.isEmpty() && suffix!="/synthesize" -> "/v1$suffix"
        else -> path+suffix
    }).build()
}

internal fun requestTo(url: HttpUrl,token:String,body:JSONObject):Request =
    Request.Builder().url(url).apply {
        if(token.isNotBlank()) header("Authorization","Bearer ${token.trim()}")
    }.post(body.toString().toRequestBody("application/json".toMediaType())).build()

data class SpeechConfig(val index:Boolean,val base:String,val model:String,val voice:String,val key:String,val timeout:Int=10)

class VoiceEndpoint {
    private val http=OkHttpClient.Builder()
        .followRedirects(false).followSslRedirects(false).build()

    fun cancel()=http.dispatcher.cancelAll()

    fun synthesize(config:SpeechConfig,text:String):ByteArray {
        require(config.base.isNotBlank()) { "请填写 TTS 服务地址" }
        val url=endpoint(config.base,if(config.index) "/synthesize" else "/audio/speech")
        val data=if(config.index) JSONObject().put("text",text).put("request_id",UUID.randomUUID().toString())
        else {
            require(config.model.isNotBlank() && config.voice.isNotBlank()) { "请填写语音模型和音色" }
            JSONObject().put("input",text).put("model",config.model.trim())
                .put("voice",config.voice.trim()).put("response_format","mp3")
        }
        val seconds=config.timeout.coerceIn(3,60).toLong()
        val client=http.newBuilder().callTimeout(seconds,TimeUnit.SECONDS)
            .readTimeout(seconds,TimeUnit.SECONDS).connectTimeout(seconds,TimeUnit.SECONDS).build()
        return client.newCall(requestTo(url,config.key,data)).execute().use { response ->
            check(response.isSuccessful) { "TTS 请求失败 · HTTP ${response.code}" }
            val body=checkNotNull(response.body)
            val max=8L*1024*1024
            val source=body.source()
            check(body.contentLength()<=max && !source.request(max+1)) { "语音超过 8 MB" }
            val bytes=source.readByteArray()
            check(bytes.size>=44 && (bytes.decodeToString(0,4)=="RIFF" ||
                bytes.decodeToString(0,3)=="ID3" || bytes[0].toInt()==-1 && bytes[1].toInt() and 224 == 224)) {
                "外部 TTS 需要返回 WAV 或 MP3 音频"
            }
            bytes
        }
    }
}
