package local.olo.eyes

import android.content.Context
import androidx.compose.runtime.*
import org.json.JSONObject
import java.security.MessageDigest

// Only one standalone thread is retained. No history is copied to Olo Hub.
class Conversation(context:Context) {
    private val store=context.getSharedPreferences("olo-agent",Context.MODE_PRIVATE)
    private val pi=PiAgent(context.applicationContext)
    private var state=mutableStateOf(load())
    private var saved by state
    val turns get()=saved.optJSONArray("turns")?.length() ?: 0
    val compactions get()=saved.optInt("compactions")
    val summary get()=saved.optString("summary")
    var note by mutableStateOf("")

    private fun load():JSONObject = runCatching {
        JSONObject(Vault.read(store.getString("thread","")!!))
    }.getOrElse { JSONObject() }

    suspend fun answer(phone:Phone,base:String,model:String,key:String,text:String,persona:String,
                       memory:String,tools:Boolean,limit:Int): PiReply {
        val id=MessageDigest.getInstance("SHA-256").digest((base.trim()+"\n"+model.trim()).encodeToByteArray())
            .joinToString("") { "%02x".format(it) }
        val prior=saved.takeIf { it.optString("profile")==id } ?: JSONObject()
        val reply=pi.run(text,model,persona,memory,prior,tools,limit) { phone.complete(base,model,key,it) }
        reply.session.put("profile",id)
        return reply
    }

    fun commit(result:PiReply) {
        saved=result.session
        note=if(result.compactFailed) "摘要失败，暂用最近几轮，下轮重试" else "Pi 处理 ${result.runtimeMs} ms（不含模型）"
        runCatching { store.edit().putString("thread",Vault.seal(saved.toString())).apply() }
            .onFailure { store.edit().remove("thread").apply(); note="会话保存失败，本次仅在内存中可用" }
    }
    fun clear() {
        saved=JSONObject()
        note=""
        store.edit().remove("thread").apply()
    }
}
