package local.olo.core

import org.bouncycastle.math.ec.rfc7748.X25519
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

class JvmCrypto internal constructor(private val secret: ByteArray, nonce: ByteArray) : Crypto {
    constructor(): this(SecureRandom().generateSeed(32), SecureRandom().generateSeed(32))
    override val hello = ByteArray(32).also { X25519.generatePublicKey(secret,0,it,0) } + nonce
    override fun agree(remote: ByteArray) = ByteArray(32).also {
        require(X25519.calculateAgreement(secret,0,remote,0,it,0))
    }
    override fun hash(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)
    override fun mac(key: ByteArray, bytes: ByteArray): ByteArray =
        Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(key,"HmacSHA256")) }.doFinal(bytes)
    override fun equal(a: ByteArray,b: ByteArray) = MessageDigest.isEqual(a,b)
}
