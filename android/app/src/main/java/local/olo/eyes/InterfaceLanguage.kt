package local.olo.eyes

import android.content.Context
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import org.json.JSONObject

// This catalog is shared with Olo Hub and iPhone. Only translate display strings.
class InterfaceLanguage(context:Context) {
    private val en = context.assets.open("Interface.json").bufferedReader().use { JSONObject(it.readText()) }
    private val slot = Regex("""\{\d+\}""")
    private val templates by lazy {
        en.keys().asSequence().filter { "{0}" in it }.sortedByDescending { it.length }.map { key ->
            Regex(slot.split(key).joinToString("(.+?)") { Regex.escape(it) }) to en.getString(key)
        }.toList()
    }
    fun translate(value:String):String {
        if(en.has(value)) return en.getString(value)
        if(value.none { it in '一'..'鿿' }) return value
        for((pattern,format) in templates) {
            val match=pattern.matchEntire(value) ?: continue
            return slot.replace(format) { match.groupValues[it.value[1].digitToInt()+1] }
        }
        return value.split(" · ").joinToString(" · ") { en.optString(it,it) }
    }
}

private val interfaceStrings = staticCompositionLocalOf<InterfaceLanguage?> { null }
@Composable fun LanguageScope(language:String,content:@Composable ()->Unit) {
    val locale=LocalConfiguration.current.locales[0]
    val english=language=="en" || language=="system" && locale.language!="zh"
    val context=LocalContext.current
    val table=remember(context) { InterfaceLanguage(context) }
    CompositionLocalProvider(interfaceStrings provides if(english) table else null,content=content)
}
@Composable fun tr(value:String) = interfaceStrings.current?.translate(value) ?: value
