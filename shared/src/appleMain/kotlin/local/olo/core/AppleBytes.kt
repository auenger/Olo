@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class, kotlinx.cinterop.BetaInteropApi::class)
package local.olo.core

import kotlinx.cinterop.*
import platform.Foundation.*
import platform.posix.memcpy

// Copy entire audio buffers across the Swift boundary without per-byte callbacks.
object AppleBytes {
    fun fromData(data: NSData): ByteArray = ByteArray(data.length.toInt()).also { bytes ->
        if (bytes.isNotEmpty()) bytes.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
    }
    fun toData(bytes: ByteArray): NSData = if (bytes.isEmpty()) NSData() else bytes.usePinned {
        NSData.create(bytes = it.addressOf(0), length = bytes.size.toULong())
    }
}
