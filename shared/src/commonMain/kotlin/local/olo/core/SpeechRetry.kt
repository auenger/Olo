package local.olo.core

// Use elapsed time. Never schedule network traffic while Olo is idle.
class SpeechRetry {
    private var failures=0
    private var lastFailure=0L
    fun failure(now:Long) { failures++; lastFailure=now }
    fun success() { failures=0 }
    fun paused(now:Long,seconds:Int)=failures>=2 && now-lastFailure < seconds*1000L
}
