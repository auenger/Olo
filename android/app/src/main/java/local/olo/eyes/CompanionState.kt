package local.olo.eyes

import android.Manifest
import android.content.pm.PackageManager
import android.net.nsd.*
import android.os.*
import android.util.Base64
import java.security.MessageDigest
import androidx.activity.ComponentActivity
import androidx.compose.runtime.*
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.*
import local.olo.core.*
import org.json.JSONObject

class CompanionState(val app: MainActivity) {
    private val prefs = app.getSharedPreferences("olo",0)
    private fun <T:Any> setting(key: String, default: T): MutableState<T> {
        @Suppress("UNCHECKED_CAST")
        val base = mutableStateOf((prefs.all[key] as? T) ?: default)
        return object: MutableState<T> by base {
            override var value: T
                get() = base.value
                set(v) {
                    base.value = v
                    prefs.edit().apply {
                        when(v) {
                            is Int -> putInt(key,v)
                            is Boolean -> putBoolean(key,v)
                            is String -> putString(key,v)
                        }
                    }.apply()
                }
        }
    }
    var language by setting("interfaceLanguage","system")
    var style by setting("style","柔和")
    var habits by setting("habits",true)
    var showStatus by setting("showStatus",false)
    var recover by setting("recover",true)
    var keep by setting("keep",true)
    var eco by setting("eco",true)
    var fps by setting("fps",30)
    var idleFps by setting("idleFps",15)
    var absent by setting("absent",30)
    var slow by setting("slow",1000)
    var fast by setting("fast",300)
    var tracking by setting("tracking",false)
    var read by setting("read",true)
    val session=Conversation(app)
    var piEnabled by setting("piEnabled",true)
    var piTools by setting("piTools",true)
    var compact by setting("autoCompact",true)
    var autoMemory by setting("autoMemory",false)
    var persona by setting("persona","你是小欧，活泼、好奇的桌面伙伴。称呼我为老板，日常尽量用一句话回答。")
    var memory by mutableStateOf(Vault.read(prefs.getString("memory","")!!))
        private set
    fun saveMemory(text:String) {
        runCatching {
            prefs.edit().putString("memory",Vault.seal(text)).apply()
            memory=text
            say("记忆已保存")
        }.onFailure { say("记忆未保存") }
    }
    var phoneSource by setting("phoneSource","SYSTEM")
    var pairedSource by setting("pairedSource",if(prefs.getBoolean("tts",true)) "HUB" else "SYSTEM")
    val reader get() = Reader.valueOf(if(online) pairedSource else phoneSource)
    var index by setting("indexTts",false)
    var ttsBase by setting("ttsBase","")
    var ttsModel by setting("ttsModel","tts-1")
    var ttsVoice by setting("ttsVoice","alloy")
    var ttsKey by mutableStateOf(Vault.read(prefs.getString("ttsCipher","")!!))
        private set
    fun saveTtsKey(value:String) {
        runCatching {
            prefs.edit().putString("ttsCipher",Vault.seal(value)).apply()
            ttsKey=value
        }.onFailure { say("无法保存语音密钥") }
    }
    fun changeAddress(text:String,tts:Boolean) {
        if(tts) {
            if(ttsBase!=text) { prefs.edit().remove("ttsCipher").apply(); ttsKey="" }
            ttsBase=text
        } else {
            if(base!=text) { prefs.edit().remove("cipher").apply(); key="" }
            base=text
        }
    }
    var macChat by setting("macChat",true)
    var phoneChat by setting("phoneChat",false)
    var base by setting("base","")
    var model by setting("model","")
    var key by mutableStateOf(Vault.read(prefs.getString("cipher","")!!))
    fun saveKey(value: String) {
        runCatching {
            prefs.edit().putString("cipher",Vault.seal(value)).apply()
            key = value
        }.onFailure { say("无法保存密钥") }
    }
    var wake by setting("wake",false)
    var phrase by setting("phrase","小欧小欧")
    var follow by setting("follow",8)
    var foreground by mutableStateOf(false)
    var page by mutableStateOf("")
    var lastPage="Olo Eyes"
    var dim by mutableStateOf(false)
    var handsFree by mutableStateOf(false)
    fun reveal() { touch=now(); dim=false }
    private var expression=0
    fun tap() {
        val advance=!busy && !expanded && now()-touch<4000
        expanded=false
        reveal()
        if(advance) play(Effects.expressions[expression++%5])
    }
    var tip by mutableStateOf("")
    var touch by mutableLongStateOf(now())
    var effect by mutableStateOf<Effect?>(null)
    val bag=ShuffleBag()
    var intro by mutableLongStateOf(now())
    var started by mutableLongStateOf(now())
    var face by mutableStateOf<Pair<Float,Float>?>(null)
    var cameraStatus by mutableStateOf("")
    var question by mutableStateOf("")
    var answer by mutableStateOf("")
    var answerIsError by mutableStateOf(false)
    var expanded by mutableStateOf(false)
    var timer by mutableStateOf<Timer?>(null)
    var hearing by mutableStateOf(false)
    var level by mutableFloatStateOf(0f)
    var waiting by mutableStateOf(false)
    var speaking by mutableStateOf(false)
    var listening by mutableStateOf(false)
    var status by mutableStateOf("未连接")
    var devices by mutableStateOf(listOf<NsdServiceInfo>())
    var pin by mutableStateOf("")
    val online get() = status == "已连接"
    val busy get() = hearing || waiting || speaking || generatingAudio
    val chat get() = if(online) macChat else phoneChat
    val camera = Tracking(app,this)
    val phone = Phone(app)
    private var discovery: Discovery? = null
    private var hub: Hub? = null
    private var mic: Mic? = null
    private var muted = false
    private var nextTurn = false
    private var epoch = 0
    private var auto: Job? = null
    private var tipJob: Job? = null
    private val scope = app.lifecycleScope
    var ttsTimeout by setting("ttsTimeout",10)
    var ttsRetry by setting("ttsRetry",60)
    private val retry=SpeechRetry()
    private var lastSpeech:SpeechConfig?=null
    private val voice=VoiceEndpoint()
    private var speechJob:Job?=null
    var voiceNote by mutableStateOf("")
    val systemStatus get()=speaker.systemStatus
    var generatingAudio by mutableStateOf(false)
    private val speaker = Speaker(app) { active,error ->
        speaking = active
        if(error.isNotEmpty()) { voiceNote=error; say(error); nextTurn = false }
        if(!active) schedule()
    }
    fun stopOutput() {
        speechJob?.cancel()
        speechJob=null
        generatingAudio=false
        voice.cancel()
        speaker.stop()
    }
    fun readText(text:String, source: Reader = reader, preview:Boolean=false) {
        voiceNote=""
        if(source!=Reader.REMOTE) {
            speaker.play(null,text)
            return
        }
        val config=SpeechConfig(index,ttsBase,ttsModel,ttsVoice,ttsKey,ttsTimeout)
        if(lastSpeech!=config) { retry.success(); lastSpeech=config }
        if(!preview && retry.paused(now(),ttsRetry)) {
            voiceNote="外部语音暂不可用，改用系统朗读"
            speaker.play(null,text)
            return
        }
        fun failed(reason:String) {
            if(preview) {
                voiceNote=reason
                say(reason)
                schedule()
            } else {
                retry.failure(now())
                voiceNote="外部语音暂不可用，改用系统朗读"
                speaker.play(null,text)
            }
        }
        generatingAudio=true
        voiceNote="正在请求外部 TTS…"
        speechJob=scope.launch {
            val audio=runCatching { withContext(Dispatchers.IO) { voice.synthesize(config,text.take(1000)) } }
            ensureActive()
            generatingAudio=false
            audio.onSuccess {
                voiceNote="已收到外部音频"
                speaker.play(it,completed={ ok ->
                    if(ok) retry.success() else failed("音频播放失败")
                })
            }.onFailure {
                failed(if(it is IllegalStateException) it.message ?: "外部合成失败" else "请检查外部 TTS 地址、密钥和网络")
            }
        }
    }
    fun preview(source: Reader) {
        if(speaking || generatingAudio) { stopOutput(); return }
        if(!busy) readText("你好，我是小欧。这是语音试听。",source,preview=true)
    }
    fun now() = SystemClock.elapsedRealtime()
    fun say(s: String) {
        tip = s
        tipJob?.cancel()
        tipJob = scope.launch { delay(3800); tip = "" }
    }
    fun play(e: Effect?) { intro=0; started = now(); effect = e }
    fun navigate(target: String) {
        if(page=="语音播报" && target!=page && (speaking || generatingAudio)) stopOutput()
        if(target.isNotEmpty()) { cancelListening(); dim=false }
        if(target.isNotEmpty()) lastPage=target
        page = target
        touch = now()
        if(target.isEmpty()) schedule()
        updateDiscovery()
    }

    private var credential = runCatching {
        val value = prefs.getString("hubTrust",null) ?: return@runCatching null
        Base64.decode(Vault.read(value),Base64.NO_WRAP).takeIf { it.size == 32 }
    }.getOrNull()
    var remembered by mutableStateOf(credential != null)
        private set
    var paused by mutableStateOf(false)
        private set
    var trustError by mutableStateOf("")
        private set
    private var retryDiscovery: Job? = null
    private var delaySeconds = 1
    private var resolving = false
    private var restoring = false
    private val autoConnect get() = remembered && !paused

    private fun remember(key: ByteArray) {
        val saved = runCatching {
            val token = Vault.seal(Base64.encodeToString(key,Base64.NO_WRAP))
            prefs.edit().putString("hubTrust",token).commit()
        }.getOrDefault(false)
        if(!saved) { trustError="无法保存配对凭据"; return }
        credential = key
        remembered = true
        trustError = ""
    }
    fun forget() {
        if(!prefs.edit().remove("hubTrust").commit()) { trustError="无法删除配对凭据"; return }
        credential=null
        remembered=false
        trustError=""
        disconnect("已忘记 Mac")
    }
    fun resumeConnection() {
        paused=false
        delaySeconds=1
        search()
    }
    private fun stopDiscovery() {
        retryDiscovery?.cancel()
        retryDiscovery=null
        resolving=false
        discovery?.stop()
        discovery=null
        devices=emptyList()
    }
    fun updateDiscovery() {
        if(!foreground || hub!=null || (page!="连接 Mac" && !autoConnect)) stopDiscovery()
        else if(discovery==null && retryDiscovery==null) search()
    }
    private fun retry() {
        stopDiscovery()
        if(!foreground || !autoConnect) return
        retryDiscovery=scope.launch {
            delay(delaySeconds*1000L)
            delaySeconds=(delaySeconds*2).coerceAtMost(30)
            retryDiscovery=null
            updateDiscovery()
        }
    }
    fun search() {
        stopDiscovery()
        if(!foreground || hub!=null || (page!="连接 Mac" && !autoConnect)) return
        status = if(autoConnect) "等待自动重连" else "正在搜索 · 请在 Olo Hub 开始配对"
        val target=credential?.let { key -> resumeName(key) { MessageDigest.getInstance("SHA-256").digest(it) } }
        discovery = Discovery(app.getSystemService(NsdManager::class.java),{ found ->
            devices = found.filterNot { it.serviceName.startsWith(RESUME_PREFIX) }
            if(autoConnect && !resolving) found.firstOrNull { it.serviceName==target }?.let {
                if(busy) retry() else pair(it,credential)
            }
        },{ status = it; resolving=false; if(autoConnect) retry() })
        discovery?.start()
    }
    fun pair(service: NsdServiceInfo, resume: ByteArray? = null) {
        if(hub != null || busy || resolving || !foreground) return
        val scan=discovery ?: return
        resolving=true
        status = "连接中"
        scan.resolve(service) { address ->
            if(!foreground || discovery!==scan) return@resolve
            stopDiscovery()
            if(busy) { retry(); return@resolve }
            pin = ""
            restoring=resume!=null
            hub = Hub({ state ->
                if(restoring && busy) {
                    disconnect("等待自动重连")
                } else {
                    status = state
                    if(online) {
                        paused=false
                        delaySeconds=1
                        if(!restoring) { navigate(""); dim=false; say("已连接 Olo Hub") }
                        restoring=false
                    }
                }
            },::receive,{ disconnect(it) },resume,::remember).also { it.connect(address) }
        }
    }
    fun submit() { if(pin.length==4) { status = "等待 Mac 允许"; hub?.submit(pin); pin="" } }
    fun disconnect() {
        paused=remembered
        disconnect("已断开")
    }
    private fun disconnect(message: String) {
        val failedResume=restoring && !online
        restoring=false
        stopDiscovery()
        hub?.close()
        hub = null
        status = message
        pin = ""
        if(!failedResume) {
            timer = null
            waiting = false
            cancelListening()
            stopOutput()
            if(foreground) say(if(autoConnect) "连接中断，正在尝试重连" else message)
        }
        if(failedResume && autoConnect) {
            status="等待自动重连"
            retry()
        } else updateDiscovery()
    }
    private fun push(data: ByteArray) {
        val split = data.indexOf(10)
        if(split !in 1..16384) return
        val json = JSONObject(data.decodeToString(0,split))
        val cmd = json.getJSONObject("command")
        val id = json.getString("id")
        val source = hub
        var sent = false
        fun receipt(ok: Boolean, message: String) {
            if(sent || hub !== source) return
            sent = true
            val r = JSONObject().put("id",id).put("accepted",ok).put("message",message)
            source?.send(Kind.RECEIPT,r.toString().encodeToByteArray())
        }
        if(!foreground) return receipt(false,"请切回前台")
        if(cmd.has("countdownSeconds")) {
            val s = cmd.getInt("countdownSeconds")
            if(s !in 0..86400) return receipt(false,"倒计时无效")
            timer = if(s>0) Timer(s,now()) else null
            return receipt(true,if(s==0) "倒计时已取消" else "Android 已开始倒计时")
        }
        if(busy || page!="") return receipt(false,"Android 忙碌，请稍后重试")
        val spoken = cmd.optBoolean("speak")
        if(spoken && !read) return receipt(false,"Android 已关闭朗读回复")
        val action = cmd.optString("reaction")
        if(action.isNotEmpty() && action !in Effects.names) return receipt(false,"未知动效")
        cancelListening()
        dim=true
        touch=now()
        Effects.find(action)?.let { play(it) }
        val text = cmd.optString("text")
        if(text.isNotBlank()) { question = ""; answer = text; answerIsError=false; expanded = false }
        if(spoken) {
            val wave = if(split+1<data.size) data.copyOfRange(split+1,data.size) else null
            speaker.play(wave,text) { ok ->
                receipt(ok,when { !ok -> "Android 播放失败"; wave!=null -> "Android 已开始播放 IndexTTS"; else -> "Android 已开始朗读" })
            }
        } else { receipt(true,"Android 已接收"); schedule() }
    }
    private fun receive(kind: Kind,data: ByteArray) {
        if(kind == Kind.EYES) return play(Effects.find("开心"))
        if(kind == Kind.PUSH) { runCatching { push(data) }.onFailure { say("推送格式无效") }; return }
        if(!waiting) return
        when(kind) {
            Kind.TRANSCRIPT -> { question=data.decodeToString(); if(macChat) return }
            Kind.REACTION -> { if(!muted) play(Effects.find(data.decodeToString())); return }
            Kind.SYNTHESIZING -> { answer=data.decodeToString(); return }
            Kind.REPLY, Kind.TAIL -> {
                val text=data.decodeToString()
                if(kind==Kind.REPLY) answer=text
                if(read && !muted) readText(text)
            }
            Kind.WAVE, Kind.PART -> {
                if(!muted && read) speaker.play(data)
                if(kind==Kind.PART) return
            }
            Kind.END -> Unit
            Kind.FAILURE -> { answerIsError=true; nextTurn=false; answer=data.decodeToString() }
            else -> return
        }
        waiting=false
        schedule()
    }

    fun schedule() {
        auto?.cancel()
        if(!foreground || busy || page!="" || listening) return
        touch=now()
        if(nextTurn && follow>0) {
            nextTurn=false
            auto=scope.launch { delay(450); startVoice(true) }
        } else if(wake && phone.canWake && permitted(Manifest.permission.RECORD_AUDIO)) {
            if(phrase.count { it.isLetterOrDigit() } !in 2..16) { say("唤醒词需 2 到 16 个字符"); return }
            auto=scope.launch {
                delay(850)
                listening=true
                phone.listen(phrase) { text,error ->
                    listening=false
                    if(error.isNotEmpty()) { say(error); if(recover) auto=scope.launch { delay(5000); schedule() } }
                    else if(text!=null) startVoice(true) else schedule()
                }
            }
        }
    }
    fun permitted(permission: String) = app.checkSelfPermission(permission)==PackageManager.PERMISSION_GRANTED
    private fun cancelListening() {
        auto?.cancel()
        epoch++
        mic?.stop()
        mic=null
        if(hearing || listening || !online) phone.cancel()
        if(!online) waiting=false
        hearing=false
        handsFree=false
        listening=false
        nextTurn=false
        level=0f
    }
    fun releaseHold(send: Boolean) {
        if(!hearing || handsFree) return
        if(!send) { cancelListening(); schedule() }
        else if(mic!=null) mic?.stop() else phone.finish()
    }
    fun button() {
        touch=now()
        when {
            hearing -> { cancelListening(); schedule() }
            speaking || waiting || generatingAudio -> {
                muted=true
                nextTurn=false
                if(waiting && online) hub?.send(Kind.STOP,byteArrayOf(1))
                else if(!online) cancelListening()
                stopOutput()
            }
            else -> startVoice(false)
        }
    }
    private fun startVoice(handsFree: Boolean) {
        if(!foreground || page!="" || busy || !permitted(Manifest.permission.RECORD_AUDIO)) return
        cancelListening()
        this.handsFree=handsFree
        dim=handsFree
        val round = epoch
        expanded=false
        muted=false
        question=""; answer=""; answerIsError=false
        effect=null
        hearing=true
        if(online || phone.offline.bundled) {
            val recorder=Mic()
            mic=recorder
            recorder.record(if(handsFree) follow.takeIf { it>0 } ?: 5 else 0,
                { if(epoch==round) level=it }) { audio,error ->
                if(epoch!=round) return@record
                this.handsFree=false
                hearing=false
                mic=null
                level=0f
                if(audio==null) { say(error); schedule(); return@record }
                waiting=true
                nextTurn=handsFree && chat
                if(!online) {
                    phone.offline.decode(audio) { result ->
                        if(epoch==round) respond(round,handsFree,result,"未识别到中文语音")
                    }
                    return@record
                }
                sendAudio(audio)
            }
        } else phone.listen(null) { text,error ->
            respond(round,handsFree,text,error)
        }
    }
    internal fun sendAudio(audio: ByteArray) {
        require(online && audio.size in 6400..480000 && audio.size%2==0)
        val round=epoch
        waiting=true
        val mode=when { !chat -> Kind.TRANSCRIBE; read && reader==Reader.HUB -> Kind.STREAM; else -> Kind.EXPRESSIVE }
        hub?.send(mode,audio)
        scope.launch {
            delay(120000)
            if(round==epoch && waiting) disconnect("等待超时，请重新配对")
        }
    }
    private fun respond(round: Int,handsFree: Boolean,text: String?,error: String) {
            if(round!=epoch) return
            waiting=false
            this.handsFree=false
            hearing=false
            if(text.isNullOrBlank()) { nextTurn=false; say(error.ifEmpty { "未识别到语音" }); schedule(); return }
            question=text
            if(!chat) { schedule(); return }
            waiting=true
            nextTurn=handsFree
        val move=Effects.names.firstOrNull { text.contains(it) && (text.contains("切换到") || text.contains("表情")) }
        scope.launch {
            var pi:PiReply?=null
            val result=runCatching {
                val local=phone.local(text)
                when {
                    local!=null -> local
                    move!=null && (!piEnabled || !piTools || base.isBlank()) -> {
                        play(Effects.find(move)); "好呀，换成${move}的表情。"
                    }
                    base.isBlank() || model.isBlank() -> error("请先设置独立模型，或连接 Mac")
                    piEnabled -> session.answer(phone,base,model,key,text,persona,memory,piTools,compact,autoMemory)
                        .also { pi=it }.text
                    else -> withContext(Dispatchers.IO) {
                        val body=JSONObject().put("messages",org.json.JSONArray()
                            .put(JSONObject().put("role","system").put("content",persona))
                            .put(JSONObject().put("role","user").put("content",text)))
                        phone.complete(base,model,key,body).getString("content").take(3900)
                    }
                }
            }
            if(round!=epoch) return@launch
            waiting=false
            pi?.let {
                if(!session.commit(it) && it.memoryAction.isNotEmpty()) {
                    answer="记忆未保存"
                    answerIsError=true
                    nextTurn=false
                    schedule()
                    return@launch
                }
                Effects.find(it.cue)?.let(::play)
            }
            answerIsError=result.isFailure
            answer=result.getOrElse { if(it is IllegalStateException) it.message ?: "模型请求失败" else "请检查独立模型配置与网络" }
            if(result.isFailure) nextTurn=false
            if(result.isSuccess && read) readText(answer)
            schedule()
        }
    }
    fun pause() {
        foreground=false
        camera.stop()
        stopDiscovery()
        if(hub!=null && !online) disconnect("未连接")
        cancelListening()
        muted=true
        if(waiting) hub?.send(Kind.STOP,byteArrayOf(1))
        stopOutput()
    }
    fun close() { pause(); hub?.close(); phone.offline.close(); speaker.close() }
}
