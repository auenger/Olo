package local.olo.core

class ConnectionAttempt internal constructor(val secret: ByteArray?)

enum class DiscoveryAction { MANUAL, IGNORE, RETRY, RESUME }

// One instance per mobile app. Only the foreground UI thread mutates this policy.
// Keychain/Keystore, discovery callbacks and cancellable timers stay native.
class Reconnect {
    private var key: ByteArray? = null
    private var service: String? = null
    private var delaySeconds = 1
    var restoring = false
        private set
    var paused = false
        private set
    val remembered get() = key != null
    val enabled get() = remembered && !paused
    val credential get() = if (enabled) key?.copyOf() else null

    fun remember(secret: ByteArray, crypto: Crypto) {
        if (secret.size != 32) return
        key = secret.copyOf()
        service = resumeName(secret, crypto::hash)
        resume()
    }

    fun forget() {
        key?.fill(0)
        key = null
        service = null
        resume()
    }

    fun pause() { paused = remembered }
    fun resume() { paused = false; delaySeconds = 1 }
    // Recheck the candidate after asynchronous service resolution. Never fall
    // back to a PIN exchange with a stale or unrecognized resume advertisement.
    fun begin(name: String, busy: Boolean): ConnectionAttempt? {
        val attempt = when (inspect(name, busy)) {
            DiscoveryAction.MANUAL -> ConnectionAttempt(null)
            DiscoveryAction.RESUME -> ConnectionAttempt(credential)
            else -> return null
        }
        restoring = attempt.secret != null
        return attempt
    }

    fun connected(busy: Boolean): Boolean {
        if (restoring && busy) return false
        restoring = false
        resume()
        return true
    }

    // Failed automatic handshakes must not interrupt a standalone conversation.
    fun disconnected(): Boolean {
        val failedResume = restoring
        restoring = false
        return failedResume
    }

    fun shouldBrowse(foreground: Boolean, pairingPage: Boolean, active: Boolean) =
        foreground && !active && (enabled || pairingPage)

    fun inspect(name: String, busy: Boolean): DiscoveryAction = when {
        !name.startsWith(RESUME_PREFIX) -> DiscoveryAction.MANUAL
        !enabled || service != name -> DiscoveryAction.IGNORE
        busy -> DiscoveryAction.RETRY
        else -> DiscoveryAction.RESUME
    }

    fun nextRetry(foreground: Boolean, active: Boolean): Int {
        if (!enabled || !foreground || active) return 0
        val seconds = delaySeconds
        delaySeconds = (seconds * 2).coerceAtMost(30)
        return seconds
    }
}
