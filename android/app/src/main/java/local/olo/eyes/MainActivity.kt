package local.olo.eyes

import android.Manifest
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import kotlin.math.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.core.view.*
import kotlinx.coroutines.delay
import local.olo.core.*

private val lime=Color(0xffc9de78)
private val ink=Color(0xff161719)
private val panel=Color(0xff222326)
private val muted=Color(0xffb6b6bc)
private val rounded=RoundedCornerShape(16.dp)
private val pages=listOf("Olo Eyes","互动与动效","连接 Mac","语音对话","常驻与节能","Pi 助手","语音播报")

class MainActivity: ComponentActivity() {
    internal lateinit var m: CompanionState
        private set
    private var pending: (() -> Unit)? = null
    private val ask=registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        if(it) pending?.invoke() else m.say("权限未开启，可以在应用设置中允许")
        pending=null
    }
    fun permission(name: String, granted: () -> Unit) {
        if(m.permitted(name)) granted() else { pending=granted; ask.launch(name) }
    }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        m=CompanionState(this)
        WindowCompat.setDecorFitsSystemWindows(window,false)
        setContent {
            MaterialTheme(colorScheme=darkColorScheme(primary=lime,onPrimary=ink,background=ink,surface=panel)) {
                LaunchedEffect(m.keep) {
                    if(m.keep) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                LaunchedEffect(m.tracking,m.foreground,m.recover) {
                    if(m.foreground && m.tracking && m.permitted(Manifest.permission.CAMERA)) {
                        m.camera.start()
                        while(m.recover) {
                            delay(4000)
                            if(m.camera.stalled()) m.camera.start()
                        }
                    }
                    else m.camera.stop()
                }
                BackHandler(m.page!="" || m.expanded) { m.expanded=false; m.navigate("") }
                LanguageScope(m.language) {
                Box(Modifier.fillMaxSize().background(Color.Black)) {
                    if(m.page=="") Home(m) else Preferences(m)
                    if(m.tip!="" && (m.timer==null || m.page!="")) Text(tr(m.tip),Modifier.align(Alignment.TopCenter).padding(top=8.dp)
                        .background(panel,rounded).padding(horizontal=15.dp,vertical=6.dp),Color.White,fontSize=13.sp)
                }
            }
        }
    }
    }
    override fun onResume() {
        super.onResume()
        WindowCompat.getInsetsController(window,window.decorView).apply {
            systemBarsBehavior=WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        m.foreground=true
        m.touch=m.now()
        m.updateDiscovery()
        m.schedule()
    }
    override fun onPause() { m.pause(); super.onPause() }
    override fun onDestroy() { m.close(); super.onDestroy() }
}

@Composable private fun Pill(label: String, active: Boolean=false, action: () -> Unit) {
    Box(Modifier.clip(rounded).background(if(active) lime else panel).clickable(onClick=action)
        .padding(horizontal=15.dp,vertical=10.dp),contentAlignment=Alignment.Center) {
        Text(tr(label),color=if(active) ink else Color.White,fontSize=14.sp,fontWeight=FontWeight.Medium)
    }
}

@Composable private fun Home(m: CompanionState) {
    var now by remember { mutableLongStateOf(m.now()) }
    LaunchedEffect(m.foreground) { while(m.foreground) { now=m.now(); delay(250) } }
    Box(Modifier.fillMaxSize()) {
        Eyes(m,Modifier.fillMaxSize())
        val settingsDescription=tr("互动设置")
        val show=now-m.touch<4000 || m.busy || m.expanded
        val opacity by animateFloatAsState(if(show) 1f else 0f,tween(320))
        if(opacity>0f || show) {
            Row(Modifier.align(Alignment.TopEnd).padding(end=58.dp,top=14.dp)
                .alpha(opacity * if(m.dim) .38f else 1f),horizontalArrangement=Arrangement.spacedBy(12.dp),
                verticalAlignment=Alignment.CenterVertically) {
                if(m.tracking) Text(tr(if(m.face==null) "寻找人脸" else "人脸跟随"),color=Color.White.copy(.8f),fontSize=12.sp)
                if(m.online) Row(Modifier.height(44.dp).clickable(enabled=show && !m.busy){m.navigate("连接 Mac")},
                    verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
                    Glyph("mac",lime,17)
                    Text("Mac",color=lime,fontSize=12.sp,fontWeight=FontWeight.Bold)
                }
                Box(Modifier.size(44.dp).clip(CircleShape).background(Color.White.copy(.11f))
                    .semantics { contentDescription=settingsDescription }
                    .clickable(enabled=show && !m.busy){m.navigate(m.lastPage)},contentAlignment=Alignment.Center) {
                    Glyph("gear",Color.White.copy(.85f),22)
                }
            }
            Row(Modifier.align(Alignment.BottomEnd).padding(end=60.dp,bottom=20.dp)
                .alpha(opacity * if(m.dim) .45f else 1f),verticalAlignment=Alignment.CenterVertically,
                horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                Column(horizontalAlignment=Alignment.End) {
                    if(m.hearing) LinearProgressIndicator(progress={m.level},modifier=Modifier.width(135.dp))
                    if(m.listening) Text(tr("唤醒词 · ")+m.phrase,color=lime,fontSize=12.sp)
                    val note=when {
                        m.speaking -> ""
                        m.generatingAudio || m.waiting && m.answer!="" -> "正在合成…"
                        m.waiting && m.question!="" -> "正在生成回复…"
                        m.waiting -> if(m.online) "Mac 正在转写…" else "手机正在转写…"
                        m.question!="" || m.answer!="" -> ""
                        else -> (if(m.online) tr("Mac · 内网明文 · ") else "Android · ")+tr(if(m.chat) "模型对话" else "仅转写")
                    }
                    if(note!="") Text(tr(note),color=if(m.waiting) lime else Color.White.copy(.55f),fontSize=12.sp)
                }
                TalkButton(m,show)
            }
            if(m.answer!="" || m.question!="") {
                val full=m.expanded
                Column(Modifier.align(Alignment.TopStart).padding(start=58.dp,top=20.dp)
                    .fillMaxWidth(if(full) .49f else .24f).heightIn(max=270.dp)
                    .alpha(opacity * if(full) 1f else .46f).clip(rounded)
                    .background(Color.Black.copy(if(full) .96f else .72f))
                    .border(1.dp,Color.White.copy(if(full) .2f else 0f),rounded)
                    .clickable(enabled=show) { m.expanded=!full; m.reveal() }
                    .verticalScroll(rememberScrollState()).padding(if(full) 16.dp else 9.dp),
                    verticalArrangement=Arrangement.spacedBy(if(full) 12.dp else 5.dp)) {
                    if(full) Text(tr("本次对话     ×"),fontSize=16.sp,color=Color.White,fontWeight=FontWeight.Bold)
                    for((name,msg) in listOf("你" to m.question,"小欧" to m.answer)) {
                        if(msg.isBlank()) continue
                        Row(horizontalArrangement=Arrangement.spacedBy(5.dp)) {
                            Text(tr(name),color=if(name=="你") Color.LightGray else lime,fontWeight=FontWeight.Bold,
                                fontSize=if(full) 13.sp else 11.sp,lineHeight=if(full) 22.sp else 14.sp)
                            Text(if(m.answerIsError && name=="小欧") tr(msg) else msg,color=Color.White,fontSize=if(full) 16.sp else 11.sp,
                                lineHeight=if(full) 22.sp else 14.sp,maxLines=if(full) Int.MAX_VALUE else if(name=="你") 1 else 2,
                                overflow=TextOverflow.Ellipsis)
                        }
                    }
                }
            }
        }
        if(m.showStatus) Text(
            listOf(if(m.tracking) tr(m.cameraStatus) else tr("相机关"),
                tr(if(m.hearing) "收音" else if(m.listening) "监听" else "麦克风关"),
                if(m.online) "Mac" else tr("独立")).joinToString(" · "),
            Modifier.align(Alignment.BottomStart).padding(start=58.dp,bottom=22.dp),
            color=Color.White.copy(.42f),fontSize=11.sp)
        m.timer?.let { timer ->
            val done=timer.remaining(now)==0L
            val tint=if(done) Color(0xffffa240) else lime
            Row(Modifier.align(Alignment.TopCenter).padding(top=14.dp).background(Color.Black,CircleShape)
                .border(1.dp,tint.copy(if(done) 1f else .28f),CircleShape).padding(horizontal=14.dp,vertical=9.dp),
                horizontalArrangement=Arrangement.spacedBy(8.dp),verticalAlignment=Alignment.CenterVertically) {
                CircularProgressIndicator(progress={if(done) 1f else timer.remaining(now)/(timer.duration*1000f)},
                    modifier=Modifier.size(16.dp),color=tint,strokeWidth=2.dp,trackColor=tint.copy(.22f))
                Text(tr(if(done) "时间到" else timer.label(now)),color=tint,fontSize=16.sp,fontWeight=FontWeight.SemiBold)
            }
        }
    }
}

@Composable private fun TalkButton(m: CompanionState, enabled: Boolean) {
    val stop=m.speaking || m.generatingAudio || m.waiting && m.answer.isNotEmpty()
    val action=stop || m.handsFree
    val label=when {
        stop -> "停止朗读"
        m.handsFree -> "结束对话"
        m.waiting -> "处理中"
        m.hearing -> "松开发送"
        else -> "按住说话"
    }
    val bg=when { m.hearing -> lime; stop -> lime.copy(.22f); else -> Color.White.copy(.12f) }
    val tint=if(m.hearing) Color.Black else Color.White
    val gesture=when {
        !enabled -> Modifier
        action -> Modifier.clickable { m.button() }
        m.waiting -> Modifier
        else -> Modifier.pointerInput(Unit) {
            detectTapGestures(onPress={ _ ->
                if(!m.permitted(Manifest.permission.RECORD_AUDIO)) {
                    m.app.permission(Manifest.permission.RECORD_AUDIO) { m.say("麦克风已开启，请重新按住说话") }
                } else {
                    m.button()
                    var sent=false
                    try { sent=tryAwaitRelease() } finally { m.releaseHold(sent) }
                }
            })
        }
    }
    Row(Modifier.size(124.dp,48.dp).clip(CircleShape).background(bg).then(gesture),
        horizontalArrangement=Arrangement.spacedBy(7.dp,Alignment.CenterHorizontally),verticalAlignment=Alignment.CenterVertically) {
        Glyph(if(stop) "stop" else if(m.handsFree) "wave" else "mic",tint,16)
        Text(tr(label),color=tint,fontSize=13.sp,fontWeight=FontWeight.Bold)
    }
}

@Composable private fun Glyph(name: String,tint: Color,dpSize: Int) {
    Canvas(Modifier.size(dpSize.dp)) {
        val u=size.width/24
        val line=Stroke(1.85f*u,cap=StrokeCap.Round,join=StrokeJoin.Round)
        fun pos(x:Float,y:Float)=Offset(x*u,y*u)
        fun bar(x:Float,y:Float,r:Float,b:Float)=drawLine(tint,pos(x,y),pos(r,b),1.9f*u,StrokeCap.Round)
        when(name) {
            "gear" -> {
                val path=Path()
                repeat(8) { i ->
                    listOf(-.5f to 8f,-.31f to 8f,-.19f to 10.6f,.19f to 10.6f,.31f to 8f).forEach { (step,r) ->
                        val angle=(i+step)*PI.toFloat()/4
                        val pt=center+Offset(cos(angle),sin(angle))*r*u
                        if(i==0 && step==-.5f) path.moveTo(pt.x,pt.y) else path.lineTo(pt.x,pt.y)
                    }
                }
                path.close()
                drawPath(path,tint,style=line)
                drawCircle(tint,u*3.35f,style=line)
            }
            "mic" -> {
                drawRoundRect(tint,pos(8f,1f),Size(8*u,14*u),CornerRadius(4*u))
                drawArc(tint,0f,180f,false,pos(5f,5f),Size(14*u,13*u),style=line)
                bar(12f,18f,12f,22f); bar(9f,22f,15f,22f)
            }
            "mac" -> {
                drawRoundRect(tint,pos(1f,3f),Size(22*u,14*u),CornerRadius(2*u),style=line)
                bar(12f,17f,12f,21f); bar(7f,21f,17f,21f)
            }
            "wave" -> listOf(4f,8f,11f,7f,3f).forEachIndexed { i,h -> bar(2f+i*5,12-h,2f+i*5,12+h) }
            else -> drawRoundRect(tint,pos(4f,4f),Size(16*u,16*u),CornerRadius(2*u))
        }
    }
}

// Each tap starts a fresh timeline, even for the same effect.
private class MotionSample(val effect: Effect)

@Composable private fun SettingsSidebar(m: CompanionState, sample: MotionSample?) {
    Column(Modifier.width(190.dp).fillMaxHeight().background(Color(0xff101113))
        .padding(horizontal=14.dp,vertical=8.dp)) {
        Row(Modifier.height(40.dp),verticalAlignment=Alignment.CenterVertically,
            horizontalArrangement=Arrangement.spacedBy(9.dp)) {
            Canvas(Modifier.size(28.dp,16.dp)) {
                val ring=Stroke(1.6.dp.toPx())
                drawOval(Color.White,Offset.Zero,Size(13.dp.toPx(),size.height),style=ring)
                drawOval(Color.White,Offset(17.dp.toPx(),1.dp.toPx()),Size(11.dp.toPx(),14.dp.toPx()),style=ring)
                drawCircle(lime,2.dp.toPx(),Offset(22.5.dp.toPx(),8.dp.toPx()))
            }
            Text("Olo",color=Color.White,fontWeight=FontWeight.Bold,fontSize=20.sp)
        }
        val previewHeight = (LocalConfiguration.current.screenHeightDp.dp * .23f).coerceAtMost(112.dp)
        key(sample) {
            Eyes(m,Modifier.padding(top=4.dp).fillMaxWidth().height(previewHeight)
                .clip(rounded).testTag("settingsPreview"),preview=true,animated=true,previewEffect=sample?.effect)
        }
        Spacer(Modifier.height(10.dp))
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()),
            verticalArrangement=Arrangement.spacedBy(4.dp)) {
            pages.forEach { name ->
                val selected=m.page==name
                val target=remember { BringIntoViewRequester() }
                if(selected) LaunchedEffect(name) { target.bringIntoView() }
                Box(Modifier.fillMaxWidth().bringIntoViewRequester(target).testTag("settingsPage:$name").clip(rounded)
                    .background(if(selected) panel else Color.Transparent)
                    .clickable { m.navigate(name) }.heightIn(min=44.dp).padding(horizontal=14.dp),
                    contentAlignment=Alignment.CenterStart) {
                    Text(tr(name),color=if(selected) lime else muted,fontSize=15.sp,fontWeight=FontWeight.Medium)
                }
            }
        }
    }
}

@Composable private fun Preferences(m: CompanionState) {
    var sample by remember(m.page,m.foreground) { mutableStateOf<MotionSample?>(null) }
    LaunchedEffect(sample) {
        val current = sample ?: return@LaunchedEffect
        delay(current.effect.ms.toLong())
        if (sample === current) sample = null
    }
    Row(Modifier.fillMaxSize().background(ink)) {
        SettingsSidebar(m,sample)
        Column(Modifier.weight(1f).imePadding().padding(horizontal=20.dp,vertical=10.dp)) {
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween) {
                Text(tr(m.page),Modifier.weight(1f),fontSize=21.sp,fontWeight=FontWeight.Bold,color=Color.White)
                var menu by remember { mutableStateOf(false) }
                Box(Modifier.padding(end=8.dp)) {
                    Pill("中 / EN") { menu=true }
                    DropdownMenu(expanded=menu,onDismissRequest={menu=false}) {
                        for((code,label) in listOf("system" to tr("跟随系统"), "zh" to "简体中文", "en" to "English")) {
                            DropdownMenuItem(text={Text(label,color=if(code==m.language) lime else Color.White)},
                                onClick={m.language=code; menu=false})
                        }
                    }
                }
                Pill("完成",true) { m.navigate("") }
            }
            Spacer(Modifier.height(10.dp))
            key(m.page) {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
                    verticalArrangement=Arrangement.spacedBy(9.dp)) {
                    when(m.page) {
                        "Olo Eyes" -> {
                            Note("眼睛样式 · 点击后立即应用")
                            listOf("柔和","全息","经典","霓虹","极简","复古").chunked(3).forEach { group ->
                                Row(horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                                    group.forEach { name ->
                                        Column(Modifier.weight(1f).clip(rounded).background(panel)
                                            .border(1.dp,if(m.style==name) lime else panel,rounded)
                                            .clickable { m.style=name },horizontalAlignment=Alignment.CenterHorizontally) {
                                            Eyes(m,Modifier.fillMaxWidth().height(73.dp),true,name)
                                            Text(tr(name),Modifier.padding(5.dp),if(m.style==name) lime else Color.White,fontSize=13.sp)
                                        }
                                    }
                                }
                            }
                            Toggle("人脸跟随 · 本机检测",m.tracking) { on ->
                                if(on) m.app.permission(Manifest.permission.CAMERA) { m.tracking=true } else m.tracking=false
                            }
                        }
                        "互动与动效" -> {
                            var tab by remember { mutableIntStateOf(0) }
                            Toggle("待机动效 · 随机播放 55 项",m.habits) { m.habits=it }
                            Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                                listOf("待机","表情与状态","天气与主题").forEachIndexed { i,t -> Pill(t,tab==i){ if(tab!=i) sample=null; tab=i } }
                            }
                            val items=when(tab) { 0 -> Effects.idle; 1 -> Effects.expressions+Effects.states; else -> Effects.weather }
                            items.chunked(3).forEach { row ->
                                Row(horizontalArrangement=Arrangement.spacedBy(7.dp)) {
                                    row.forEach { e ->
                                        val playing = sample?.effect == e
                                        Text(tr(e.label),Modifier.weight(1f).clip(rounded)
                                            .background(if(playing) lime.copy(alpha=.18f) else panel)
                                            .semantics { selected = playing }
                                            .clickable { sample=MotionSample(e) }.padding(13.dp),
                                            if(playing) lime else Color.White,fontSize=14.sp)
                                    }
                                }
                            }
                        }
                        "连接 Mac" -> PairPage(m)
                        "语音对话" -> VoicePage(m)
                        "Pi 助手" -> PiPage(m)
                        "语音播报" -> ReaderPage(m)
                        else -> {
                            Toggle("常驻模式 · 保持屏幕点亮",m.keep){m.keep=it}
                            Toggle("自适应节能",m.eco){m.eco=it}
                            Toggle("相机与唤醒异常自动恢复",m.recover){m.recover=it}
                            Toggle("显示运行状态",m.showStatus){m.showStatus=it}
                            Choice("活跃帧率",m.fps,listOf(24,30,60)){m.fps=it}
                            Choice("待机帧率",m.idleFps,listOf(10,15,24)){m.idleFps=it}
                            Choice("无人时长（秒）",m.absent,listOf(15,30,60)){m.absent=it}
                            Choice("常规检测（ms）",m.fast,listOf(150,300,500)){m.fast=it}
                            Choice("低频检测（ms）",m.slow,listOf(500,1000,2000)){m.slow=it}
                            Note(tr("相机 · ")+tr(if(m.tracking) m.cameraStatus else "关闭"))
                            Note(tr("麦克风 · ")+tr(if(m.hearing || m.listening) "收音中" else "空闲"))
                            Note("Olo Link · "+tr(m.status))
                        }
                    }
                    Spacer(Modifier.height(15.dp))
                }
            }
        }
    }
}

@Composable private fun PairPage(m: CompanionState) {
    if(m.status=="输入配对码") {
        Row(horizontalArrangement=Arrangement.spacedBy(15.dp)) {
            Column(Modifier.weight(1f)) {
                Note("输入 Mac 上的四位码")
                Text(m.pin.padEnd(4,'–').toList().joinToString(" "),color=lime,fontSize=28.sp)
                Spacer(Modifier.height(16.dp))
                Pill("取消") { m.disconnect() }
            }
            Column(Modifier.weight(1.35f),verticalArrangement=Arrangement.spacedBy(6.dp)) {
                listOf("1","2","3","4","5","6","7","8","9","删除","0","确认").chunked(3).forEach { row ->
                    Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                        row.forEach { k ->
                            Box(Modifier.weight(1f).height(51.dp).clip(rounded).background(panel).clickable {
                                when(k) {
                                    "删除" -> m.pin=m.pin.dropLast(1)
                                    "确认" -> m.submit()
                                    else -> if(m.pin.length<4) m.pin+=k
                                }
                            },contentAlignment=Alignment.Center) { Text(tr(k),color=if(k=="确认") lime else Color.White,fontSize=18.sp) }
                        }
                    }
                }
            }
        }
    } else {
        Text(tr(m.status),color=lime,fontSize=17.sp)
        when {
            m.online -> Pill("断开连接") { m.disconnect() }
            m.status=="等待 Mac 允许" || m.status=="连接中" -> Pill("取消") { m.disconnect() }
            else -> {
                m.devices.forEach { item -> Pill(item.serviceName,true) { m.pair(item) } }
                Pill("重新搜索") { m.search() }
            }
        }
        if(m.remembered) {
            Note(if(m.paused) "已暂停自动重连" else "已记住 Mac，前台自动重连")
            Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                if(!m.online && m.status!="连接中" && m.status!="等待 Mac 允许") {
                    if(m.paused) Pill("恢复连接") { m.resumeConnection() }
                    else Pill("暂停重连") { m.disconnect() }
                }
                Pill("忘记 Mac") { m.forget() }
            }
        }
        if(m.trustError.isNotEmpty()) Note(m.trustError)
        Note("两台设备需在同一可信局域网。连接后由 Mac 处理语音，音频和文字未加密。")
    }
}

@Composable private fun VoicePage(m: CompanionState) {
    Note(if(m.online) "Olo Hub 已接管语音识别和模型" else if(m.phone.offline.bundled) "独立模式 · 中文识别在手机本地完成" else "独立模式 · 识别由系统提供，可能联网")
    Toggle("模型对话 · 关闭后仅转写",m.chat) { if(m.online) m.macChat=it else m.phoneChat=it }
    Toggle("朗读回复与通知",m.read){m.read=it; if(!it) m.stopOutput()}
    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Pill(tr("语音来源 · ")+tr(m.reader.label)) { m.navigate("语音播报") }
        Pill("Pi 助手") { m.navigate("Pi 助手") }
    }
    if(m.phone.canWake) {
        Toggle("前台离线唤醒",m.wake) { on ->
            if(on) m.app.permission(Manifest.permission.RECORD_AUDIO) { m.wake=true } else m.wake=false
        }
        Field("唤醒词",m.phrase){m.phrase=it.take(16)}
        Choice("连续对话（秒）",m.follow,listOf(0,5,8,12)){m.follow=it}
    } else Note("当前系统没有端侧唤醒接口，请点按说话。")
    if(!m.online) {
        Field("OpenAI 兼容地址",m.base){m.changeAddress(it,false)}
        Field("模型 ID",m.model){m.model=it}
        Field("API Key",m.key,true){m.saveKey(it)}
    }
}

@Composable private fun Field(title: String,text: String,secret: Boolean=false,change: (String)->Unit) {
    OutlinedTextField(text,change,Modifier.fillMaxWidth(),singleLine=true,shape=rounded,
        label={Text(tr(title))},visualTransformation=if(secret) PasswordVisualTransformation() else VisualTransformation.None)
}
@Composable private fun Note(t: String) { Text(tr(t),color=muted,fontSize=13.sp) }
@Composable private fun Toggle(name: String,on: Boolean,change: (Boolean)->Unit) {
    Row(Modifier.fillMaxWidth().background(panel,rounded).padding(horizontal=14.dp),
        horizontalArrangement=Arrangement.SpaceBetween,verticalAlignment=Alignment.CenterVertically) {
        Text(tr(name),Modifier.weight(1f),color=Color.White,fontSize=14.sp)
        Switch(on,change)
    }
}
@Composable private fun Choice(name: String,n: Int,values: List<Int>,change: (Int)->Unit) {
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
        Text(tr(name),Modifier.weight(1f),Color.White,fontSize=14.sp)
        values.forEach { i -> Pill(i.toString(),i==n){change(i)} }
    }
}

@Composable private fun ReaderPage(m:CompanionState) {
    Toggle("朗读回复与通知",m.read){m.read=it; if(!it) m.stopOutput()}
    @Composable fun items(name:String, paired:Boolean) {
        Note(name)
        Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            for(r in Reader.entries) {
                if(!paired && r==Reader.HUB) continue
                Pill(r.label,(if(paired) m.pairedSource else m.phoneSource)==r.name) {
                    if(!m.busy) { if(paired) m.pairedSource=r.name else m.phoneSource=r.name }
                }
            }
        }
    }
    items("手机独立时",false)
    items("连接 Mac 后",true)
    Note("Mac 合成使用 IndexTTS 分句播放。主动推送优先播放 Hub 随消息发送的音频。")
    HorizontalDivider(color=panel)
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
        Pill(if(m.busy) "停止试听" else "试听系统语音") { m.preview(Reader.SYSTEM) }
        Note(m.systemStatus)
    }
    if(m.phoneSource=="REMOTE" || m.pairedSource=="REMOTE") {
        Text(tr("外部 TTS"),color=Color.White,fontSize=17.sp,fontWeight=FontWeight.Bold)
        Row(horizontalArrangement=Arrangement.spacedBy(7.dp)) {
            Pill("OpenAI 兼容",!m.index) { m.index=false }
            Pill("IndexTTS",m.index) { m.index=true }
        }
        Choice("请求超时（秒）",m.ttsTimeout,listOf(5,10,15,30,60)){m.ttsTimeout=it}
        Choice("重试间隔（秒）",m.ttsRetry,listOf(15,30,60,120,300)){m.ttsRetry=it}
        Note("失败时改用系统朗读。连续失败两次后暂停请求，间隔结束后在下次播报时重试。试听始终直连。")
        Note("服务商可能收费。")
        Note("选用后会向此地址发送回复文字。填写服务根地址或完整接口。更换地址会清除语音密钥。")
        Field(if(m.index) "服务地址 · /synthesize" else "服务地址 · /v1/audio/speech",m.ttsBase){m.changeAddress(it,true)}
        if(!m.index) {
            Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                Box(Modifier.weight(1f)) { Field("语音模型",m.ttsModel){m.ttsModel=it} }
                Box(Modifier.weight(1f)) { Field("音色",m.ttsVoice){m.ttsVoice=it} }
            }
        }
        Field("TTS API Key · 可选",m.ttsKey,true){m.saveTtsKey(it)}
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
            Pill(if(m.busy) "停止试听" else "试听外部语音",true) { m.preview(Reader.REMOTE) }
            Note(m.voiceNote)
        }
    }
}

@Composable private fun PiPage(m:CompanionState) {
    Toggle("Pi Agent Core · 手机独立模式",m.piEnabled){m.piEnabled=it}
    Note(if(m.online) "当前由 Mac 接管，手机会话和记忆不会发送给 Hub。"
        else "使用「语音对话」中的兼容模型。开启后会将近期对话、摘要及保存的记忆发给该模型。")
    if(!m.online && (!m.phoneChat || m.base.isBlank() || m.model.isBlank()))
        Pill("设置独立模型对话") { m.navigate("语音对话") }
    if(!m.piEnabled) return
    Toggle("允许 Pi 调用表情与动效",m.piTools){m.piTools=it}
    Toggle("自动压缩上下文",m.compact){m.compact=it}
    Note("根据上下文用量自动摘要，关闭后仅保留最近 48 轮。")
    Toggle("允许 Pi 管理长期记忆",m.autoMemory){if(!m.busy) m.autoMemory=it}
    Note("Pi 可摘录你的原话，更新或遗忘自动记忆。按服务和模型分开保存，手动笔记不会被改动。关闭后不再使用自动记忆。")
    val facts=m.session.facts(m.base,m.model)
    if(facts.isNotEmpty()) {
        Text(tr("自动记忆"),color=Color.White,fontWeight=FontWeight.Bold)
        facts.forEachIndexed { index,fact ->
            Row(verticalAlignment=Alignment.CenterVertically) {
                Text(fact,Modifier.weight(1f),color=Color.White)
                Pill("遗忘"){ if(!m.busy) m.session.forget(m.base,m.model,index) }
            }
        }
    }
    Note(tr("最近 ${m.session.turns} 轮 · 已压缩 ${m.session.compactions} 次  ")+tr(m.session.note))
    var confirm by remember { mutableStateOf(false) }
    var show by remember { mutableStateOf(false) }
    Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
        if(m.session.summary.isNotBlank()) Pill(if(show) "收起摘要" else "查看摘要"){show=!show}
        Pill("新对话"){if(!m.busy) confirm=true}
    }
    if(show) Text(m.session.summary,color=Color.White,fontSize=14.sp)
    if(confirm) AlertDialog(onDismissRequest={confirm=false},title={ Text(tr("开始新对话？")) },
        text={ Text(tr("清除当前手机会话和摘要，保留人格和长期记忆。")) },
        confirmButton={ TextButton(onClick={
            m.session.clear(); m.question=""; m.answer=""; m.expanded=false; confirm=false
        }) { Text(tr("清除并开始")) } },
        dismissButton={ TextButton(onClick={confirm=false}) { Text(tr("取消")) } })
    OutlinedTextField(m.persona,{m.persona=it.take(800)},Modifier.fillMaxWidth(),
        minLines=2,maxLines=5,shape=rounded,label={Text(tr("人格与说话风格"))})
    var draft by remember(m.memory) { mutableStateOf(m.memory) }
    OutlinedTextField(draft,{draft=it.take(1600)},Modifier.fillMaxWidth(),
        minLines=2,maxLines=6,shape=rounded,label={Text(tr("长期记忆 · 手动编辑"))})
    Note("只填写愿意交给模型的信息。清空后保存即可删除。历史对话中已有的内容需另开新对话清除。")
    Pill("保存记忆",true){m.saveMemory(draft)}
}
