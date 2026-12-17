package local.olo.eyes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.pointerInput
import kotlinx.coroutines.delay
import local.olo.core.*
import kotlin.math.*

@Composable
fun Eyes(m: CompanionState, modifier: Modifier = Modifier, preview: Boolean = false, style: String = m.style, animated: Boolean = false, previewEffect: Effect? = null) {
    var tick by remember { mutableLongStateOf(m.now()) }
    var drag by remember { mutableStateOf<Pair<Float,Float>?>(null) }
    val trails = remember { listOf(mutableListOf<EyeShape>(),mutableListOf<EyeShape>()) }
    val look = remember(style) { Settings(style) }
    val gaze=remember { FloatArray(2) }
    val birth = remember { m.now() }
    LaunchedEffect(m.foreground,preview,animated) {
        if(!m.foreground) return@LaunchedEffect
        if(preview) {
            // Only the pinned settings preview moves. Never advance idle actions or timers here.
            while(animated) {
                tick = m.now()
                delay(1000L / if (previewEffect == null) 15 else 30)
            }
            return@LaunchedEffect
        }
        var next = m.now()+20000
        while(true) {
            tick = m.now()
            val effect = m.effect
            if(effect!=null && tick-m.started>=effect.ms) m.effect=null
            val timer=m.timer
            if(timer!=null && tick-timer.start>=timer.duration*1000L+8000) m.timer=null
            val quiet = !m.busy && m.effect==null && drag==null && tick-m.touch>4000 && m.face==null
            if(m.habits && !m.busy && m.effect==null && tick>=next && tick-m.touch>8000 && drag==null) {
                m.play(m.bag.next())
                next=tick+(if(m.face==null) (15..44).random() else (25..69).random())*1000
            }
            delay(1000L / if(quiet && m.eco) m.idleFps else m.fps)
        }
    }
    val input=if(preview) Modifier else Modifier.pointerInput(Unit) {
        detectTapGestures(onTap={ m.tap() },onLongPress={ if(!m.busy) { m.effect=null; m.intro=m.now(); m.reveal() } })
    }.pointerInput(Unit) {
        detectDragGestures(onDragStart={ m.effect=null },onDragEnd={drag=null;m.touch=m.now()},onDragCancel={drag=null}) { point,_ ->
            drag=(point.position.x*2/size.width-1f).coerceIn(-1f,1f) to (point.position.y*2/size.height-1f).coerceIn(-1f,1f)
        }
    }
    Canvas(modifier.background(Color.Black).then(input)) {
        val time = (tick-birth)/1000f
        if(!preview && !m.busy && drag==null && tick-m.intro in 0L..1399L) {
            intro((tick-m.intro)/1400f,look)
            return@Canvas
        }
        val e = if(preview) previewEffect else m.effect
        val p = if(e==null) 0f else ((tick - (if(preview) birth else m.started)).toFloat()/e.ms).coerceIn(0f,1f)
        val key = e?.key ?: when {
            preview -> ""
            m.hearing -> "hearing"
            m.speaking -> "speaking"
            m.waiting -> "thinking"
            else -> ""
        }
        val pose=Pose(1f,1f,1f)
        MOVES[key]?.invoke(p,pose)
        when(key) {
            "thinking" -> { pose.tilt=4f*sin(time*2); pose.look=.42f*cos(time*3) to -.28f+.15f*sin(time*3) }
            "hearing","listening" -> pose.grow=1.05f+m.level*.18f
            "speaking" -> pose.grow=1.03f+sin(time*12)*.035f
            "dozing" -> pose.squint=.25f
            "wind" -> pose.tilt=6*sin(time*2)
            "glitch" -> pose.shakeX=.05f*sin(time*8)
        }
        if(preview && animated && e==null) pose.look=.65f*tanh(sin(time*1.5f)*4) to .24f*sin(time*2)
        val (targetX,targetY)=drag ?: pose.look ?: (if(!preview) m.face else null) ?: (0f to 0f)
        val speed=if(drag!=null || pose.look!=null) .55f else .24f
        gaze[0] += speed*(targetX-gaze[0])
        gaze[1] += speed*(targetY-gaze[1])
        val x=gaze[0]
        val y=gaze[1]
        val base=eyeBase()
        val diameter=base*.42f*pose.grow.coerceIn(.6f,1.3f)*(1+.018f*sin(time*2))
        val ring=base*.42f*(if(look.name=="极简") .09f else .15f)
        val gap=diameter*(.7f-.25f*abs(x))
        val roomX=(center.x-gap/2-diameter-ring*1.4f).coerceAtLeast(0f)
        val roomY=(center.y-diameter*.58f-ring*1.4f).coerceAtLeast(0f)
        val mid=center + Offset((size.width*.22f*x+base*pose.shakeX*.25f).coerceIn(-roomX,roomX),
            (base*(.32f*y+pose.shakeY*.3f)).coerceIn(-roomY,roomY))
        val blink=if((!preview || animated) && e==null) (1-abs(time%4.6f-4.42f)/.105f).coerceIn(0f,1f) else 0f
        rotate(pose.tilt,mid) {
            for(side in listOf(-1,1)) {
                val shut=max(blink,if(side==1) pose.wink else pose.winkLeft)
                val d=diameter*(1-side*pose.sideBoost-side*x*.15f)
                val eye=EyeShape(mid.x+side*(gap+diameter)/2,mid.y+d*.25f*pose.smile,
                    d*(1-.3f*abs(x))*(1+.1f*pose.smile),max(.035f*d,d*(1-.35f*abs(y))*pose.squint*(1-.96f*shut)*(1-.4f*pose.smile)),
                    360f-200f*pose.smile)
                val trail=trails[(side+1)/2]
                drawEye(eye,trail,ring*(1-.55f*shut),pose.glow.coerceIn(.2f,1f),time,side,look)
                trail.add(eye)
                if(trail.size>if(look.name=="霓虹") 9 else 3) trail.removeAt(0)
                val c=Offset(eye.x,eye.y)
                when(key) {
                    "clear","cloudy","rain","snow","storm","fog","night" ->
                        drawWeather(eye,ring,if(key=="night") "clear" else key,key!="night",1f,time,side)
                    "birthday","newyear","christmas","halloween","valentine","celebrate" ->
                        drawOccasion(eye,ring,key,1f,time,side)
                    "music" -> drawMusicPlaying(c,d*.3f,time,1f,abs(sin(time*5)),Color.Cyan)
                    "timer" -> drawTimerRing(eye,ring,1-p,time,1f)
                    "privacy","reminder","focus","agent" -> drawTint(eye,ring,when(key) {
                        "privacy" -> Color(0xffff6868); "agent" -> Color(0xffbd94ff)
                        "reminder" -> Color(0xffffbc46); else -> Color(0xff88edaa)
                    },.85f)
                    "wind" -> repeat(4) {
                        val a=(time*.65f+it*.27f)%1f
                        val from=c+Offset((a-.55f)*d*.6f,(it-1.5f)*d*.1f)
                        drawLine(Color.White,from,from+Offset(.13f*d,0f),ring*.06f,alpha=sin(a*PI.toFloat())*.65f)
                    }
                    "fireworks" -> repeat(15) {
                        val a=it*2*PI.toFloat()/15
                        val u=(time*.85f+side*.2f+1)%1
                        drawCircle(Color.hsv(it*22f,.52f,1f),ring*.07f,c+Offset(cos(a),sin(a))*u*d*.42f,1-u)
                    }
                }
                if(!preview && side==1) m.timer?.let {
                    drawTimerRing(eye,ring,it.remaining(tick)/(it.duration*1000f),time,1f)
                }
            }
        }
        if(key=="thinking") drawThinking(Offset(size.width*.83f,base*.19f),base*.045f,time,1f)
        pose.spark?.let { (sx,sy,alpha) ->
            val loc=center+Offset(sx*size.width*.46f,sy*size.height*.45f)
            val tint=Color(0xffffef95)
            drawCircle(Brush.radialGradient(listOf(tint.copy(alpha=.65f),Color.Transparent),loc,base*.08f),
                base*.08f,loc,alpha)
            drawCircle(tint,base*.011f,loc,alpha)
        }
        if(look.name=="复古" || look.name=="全息") drawScanLines(base/120f,.35f)
    }
}

private fun DrawScope.intro(p: Float, look: Settings) {
    val d=eyeBase()*.42f
    val t=((p-.55f)/.45f).coerceIn(0f,1f)
    val settle=t*t*(3-2*t)
    val angle=2.5f*PI.toFloat()*(p-1)+.3f
    val back=sin(angle)<=0 && settle<=.5f
    val offset=.85f*d
    val fade=min(1f,p/.15f)
    val planet=EyeShape(center.x-offset*settle,center.y,d,d)
    val moonSize=d*(.3f*(.75f+.25f*sin(angle))*(1-settle)+settle)
    val moon=EyeShape((planet.x+cos(angle)*d*1.05f)*(1-settle)+(center.x+offset)*settle,
        center.y+sin(angle)*d*.28f*(1-settle),moonSize,moonSize)
    rotate(-15f*(1-settle)) {
        fun satellite() = drawEye(moon,emptyList(),d*.075f*(1+settle),if(back) fade*.7f else fade,p,1,look)
        if(back) satellite()
        drawEye(planet,emptyList(),d*.15f,fade,p,-1,look)
        if(!back) satellite()
    }
}
