package local.olo.eyes

import android.content.Context
import androidx.compose.runtime.*
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

// One active thread. Keep automatic notes for other profiles out of the JS realm.
class Conversation(context:Context) {
    private val store=context.getSharedPreferences("olo-agent",Context.MODE_PRIVATE)
    private val pi=PiAgent(context.applicationContext)
    private var saved by mutableStateOf(load())
    val turns get()=saved.optJSONArray("turns")?.length() ?: 0
    val compactions get()=saved.optInt("compactions")
    val summary get()=saved.optString("summary")
    var note by mutableStateOf("")

    private fun load():JSONObject = runCatching {
        JSONObject(Vault.read(store.getString("thread","")!!))
    }.getOrElse { JSONObject() }

    private fun profile(base:String,model:String)=MessageDigest.getInstance("SHA-256")
        .digest((base.trim()+"\n"+model.trim()).encodeToByteArray()).joinToString("") { "%02x".format(it) }

    fun facts(base:String,model:String):List<String> {
        val list=saved.optJSONObject("bank")?.optJSONArray(profile(base,model)) ?: return emptyList()
        return List(list.length()) { list.getString(it) }
    }

    suspend fun answer(phone:Phone,base:String,model:String,key:String,text:String,persona:String,
                       memory:String,tools:Boolean,compact:Boolean,autoMemory:Boolean): PiReply {
        val id=profile(base,model)
        val prior=if(saved.optString("profile")==id) JSONObject(saved.toString()) else JSONObject()
        prior.remove("bank")
        if(autoMemory) prior.put("facts",JSONArray(facts(base,model)))
        val reply=pi.run(text,model,persona,memory,prior,tools,compact,autoMemory) { phone.complete(base,model,key,it) }
        val bank=JSONObject(saved.optJSONObject("bank")?.toString() ?: "{}")
        val updated=reply.session.remove("facts")
        if(autoMemory) bank.put(id,updated)
        reply.session.put("profile",id).put("bank",bank)
        return reply
    }

    private fun persist(next:JSONObject,status:String):Boolean =
        runCatching {
            val encrypted=Vault.seal(next.toString())
            check(store.edit().putString("thread",encrypted).commit())
            saved=next
            note=status
        }.onFailure { note="记忆未保存" }.isSuccess

    fun commit(result:PiReply):Boolean {
        val status=when(result.memoryAction) {
            "remember" -> "已添加一条记忆"
            "update" -> "已更新自动记忆"
            "forget" -> "已遗忘一条记忆"
            else -> if(result.compactFailed) "摘要失败，暂用最近几轮，下轮重试" else "Pi 处理 ${result.runtimeMs} ms（不含模型）"
        }
        return persist(result.session,status)
    }

    fun forget(base:String,model:String,index:Int) {
        val next=JSONObject(saved.toString())
        val id=profile(base,model)
        val list=next.optJSONObject("bank")?.optJSONArray(id) ?: return
        val old=list.remove(index) as? String ?: return
        if(next.optString("profile")==id) {
            val turns=next.optJSONArray("turns") ?: JSONArray()
            for(i in turns.length()-1 downTo 0) {
                val pair=turns.getJSONArray(i)
                if(pair.getString(0).contains(old) || pair.getString(1).contains(old)) turns.remove(i)
            }
            next.put("summary","").remove("tokens")
        }
        persist(next,"已遗忘一条记忆")
    }

    fun clear() = persist(JSONObject().put("bank",saved.optJSONObject("bank")),"")
}
