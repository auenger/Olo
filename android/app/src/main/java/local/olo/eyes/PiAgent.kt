package local.olo.eyes

import android.content.Context
import android.os.SystemClock
import com.dokar.quickjs.quickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import local.olo.core.Effects
import org.json.JSONArray
import org.json.JSONObject

data class PiReply(val text:String, val cue:String, val session:JSONObject, val compactFailed:Boolean, val runtimeMs:Long, val memoryAction:String)

class PiAgent(private val context: Context) {
    // Use a bounded, short-lived engine. Network requests stay in Kotlin, with no JS access to secrets.
    suspend fun run(question:String,model:String,persona:String,memory:String,previous:JSONObject,
                    tools:Boolean,compact:Boolean,autoMemory:Boolean,request:(JSONObject)->JSONObject): PiReply = withContext(Dispatchers.IO) {
        val start=SystemClock.elapsedRealtime()
        val args=JSONObject().put("question",question.take(2000)).put("model",model)
            .put("persona",persona).put("memory",memory).put("session",previous)
            .put("tools",tools).put("effects",JSONArray(Effects.names)).put("compact",compact).put("autoMemory",autoMemory)
        var network=0L
        var failure:Exception?=null
        val response=try {
            quickJs {
                memoryLimit=16L*1024*1024
                function<String>("oloInput") { args.toString() }
                function<String,String>("oloModel") { payload ->
                    val sent=SystemClock.elapsedRealtime()
                    try { request(JSONObject(payload)).toString() }
                    catch (e:Exception) { failure=e; "{}" }
                    finally { network+=SystemClock.elapsedRealtime()-sent }
                }
                val js=context.assets.open("pi.js").bufferedReader().use { it.readText() }
                var result: String?=null
                function<String,Unit>("oloDone") { result=it }
                evaluate<Any?>(js+"\noloDone(await oloTurn())",filename="olo-pi.js",asModule=true)
                checkNotNull(result)
            }
        } catch(e:Exception) { throw failure ?: e }
        val out=JSONObject(response)
        PiReply(out.getString("reply"),out.optString("cue"),out.getJSONObject("session"),
            out.optBoolean("compactFailed"),SystemClock.elapsedRealtime()-start-network,out.optString("memoryAction"))
    }
}
