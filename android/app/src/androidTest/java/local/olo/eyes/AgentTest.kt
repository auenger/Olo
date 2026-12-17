package local.olo.eyes

import androidx.test.platform.app.InstrumentationRegistry
import android.os.Debug
import android.util.Log
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Test
import org.junit.Assert.*
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class AgentTest {
    private val context=InstrumentationRegistry.getInstrumentation().targetContext

    @Test fun engine(): Unit = runBlocking {
        val pi=PiAgent(context)
        var session=JSONObject()
        val before=Debug.getPss()
        val times=mutableListOf<Long>()
        var peak=before
        repeat(6) { i ->
            val r=pi.run("第${i+1}轮","test","叫我老板","白猫",session,true,true,false) { payload ->
                peak=maxOf(peak,Debug.getPss())
                val msgs=payload.getJSONArray("messages")
                if(payload.has("max_tokens")) JSONObject().put("content","第一轮到第二轮的摘要")
                else {
                    assertTrue(msgs.getJSONObject(0).getString("content").contains("白猫"))
                    if(i>0) assertTrue(msgs.toString().contains("第${i}轮"))
                    if(i>=4) assertTrue(msgs.toString().contains("摘要"))
                    if(i==5) JSONObject("""{"tool_calls":[{"function":{"name":"play_expression","arguments":"{\"name\":\"下雪\",\"reply\":\"下雪啦\"}"}}]}""")
                    else JSONObject().put("content","你好")
                }
            }
            times.add(r.runtimeMs)
            session=r.session
            if(i==3) session.put("tokens",7200)
            if(i==5) assertEquals("下雪",r.cue)
        }
        assertEquals(1,session.getInt("compactions"))
        Log.i("OloTest","Pi ms=$times PSS KB before=$before peak=$peak after=${Debug.getPss()}")
    }

    @Test fun automaticNotes(): Unit = runBlocking {
        val pi=PiAgent(context)
        var session=JSONObject()
        for((action,quote,id) in listOf(Triple("remember","我喜欢绿茶",0),Triple("update","我改喝咖啡",1),Triple("forget","忘记饮品偏好",1))) {
            val r=pi.run(quote,"test","小欧","只读",session,false,true,true) { payload ->
                val fn=payload.getJSONArray("tools").getJSONObject(0).getJSONObject("function")
                assertEquals("manage_memory",fn.getString("name"))
                val args=JSONObject().put("action",action).put("id",id).put("quote",quote).put("reply","好的")
                val call=JSONObject().put("name","manage_memory").put("arguments",args.toString())
                JSONObject().put("tool_calls",org.json.JSONArray().put(JSONObject().put("function",call)))
            }
            assertEquals(action,r.memoryAction)
            session=r.session
            val facts=session.getJSONArray("facts")
            if(action=="forget") assertEquals(0,facts.length()) else assertEquals(quote,facts.getString(0))
        }
    }

    @Test fun live(): Unit = runBlocking {
        val args=InstrumentationRegistry.getArguments()
        val key=args.getString("qa")
        org.junit.Assume.assumeTrue(key!=null)
        val url="http://127.0.0.1:19543"
        val pi=PiAgent(context)
        val phone=Phone(context)
        var session=JSONObject()
        for((i,q) in listOf("我的宠物是一只猫，名叫栗子。请记住它的名字。","我的猫叫什么名字？","请调用工具让眼睛下雪。").withIndex()) {
            val r=pi.run(q,"local","你是小欧，称呼我为老板。","",session,true,true,false) {
                phone.complete(url,"local",key!!,it)
            }
            session=r.session
            Log.i("OloTest","Model turn=$i, reaction=${r.cue}, reply=${r.text.take(50)}")
            if(i==1) assertTrue(r.text.contains("栗子"))
            if(i==2) assertEquals("下雪",r.cue)
        }
    }

    @Test fun external() {
        val key=InstrumentationRegistry.getArguments().getString("qa")
        org.junit.Assume.assumeTrue(key!=null)
        val endpoint=VoiceEndpoint()
        val main=android.os.Handler(android.os.Looper.getMainLooper())
        for(isIndex in listOf(true,false)) {
            val cfg=SpeechConfig(isIndex,"http://127.0.0.1:19543","qa-model","qa-voice",key!!)
            val speech=endpoint.synthesize(cfg,if(isIndex) "外部语音测试成功。" else "手机已收到第二段音频。")
            val done=CountDownLatch(1)
            var started=false
            var error=""
            lateinit var speaker:Speaker
            main.post {
                speaker=Speaker(context) { playing,err -> if(!playing) { error=err; done.countDown() } }
                speaker.play(speech) { started=it }
            }
            val ended=done.await(15,TimeUnit.SECONDS)
            main.post { speaker.close() }
            Log.i("OloTest","Index=$isIndex bytes=${speech.size} started=$started ended=$ended")
            assertTrue(started && ended && error.isEmpty())
        }
    }

    @Test fun speech() {
        val main=android.os.Handler(android.os.Looper.getMainLooper())
        val done=CountDownLatch(1)
        lateinit var speaker:Speaker
        var started=false
        var error=""
        main.post {
            speaker=Speaker(context) { active,err ->
                if(!active) { error=err; done.countDown() }
            }
            main.postDelayed({speaker.play(null,"你好，我是小欧。这是手机系统朗读测试。") { started=it }},2200)
        }
        val ended=done.await(18,TimeUnit.SECONDS)
        main.post { speaker.close() }
        Log.i("OloTest","System TTS start=$started ended=$ended error=$error")
        assertTrue(ended && (started || error.isNotBlank()))
    }
}
