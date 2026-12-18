package local.olo.core

class SpeechGate(private val waitSeconds: Int) {
    private var last = 0
    private var voiced = 0
    val spoken get() = voiced >= 4
    fun finished(ms: Int, level: Float): Boolean {
        if(waitSeconds==0) { voiced=4; return false }
        if(level > .012f) {
            if(!spoken && ms-last > 200) voiced = 0
            voiced++
            last = ms
        }
        return if(spoken) ms-last >= 900 else ms >= waitSeconds*1000
    }
}

fun wakeMatches(text: String, phrase: String): Boolean {
    fun clean(v: String) = v.lowercase().filter { it.isLetterOrDigit() }
    val key = clean(phrase)
    var words = clean(text)
    if(key=="小欧小欧") words = words.replace("小鸥","小欧").replace("小哦","小欧").replace("小殴","小欧")
    return key.length in 2..16 && words.endsWith(key)
}
