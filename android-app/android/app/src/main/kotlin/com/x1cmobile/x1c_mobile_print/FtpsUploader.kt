package com.x1cmobile.x1c_mobile_print

import org.apache.commons.net.ftp.FTP
import org.apache.commons.net.ftp.FTPReply
import org.apache.commons.net.ftp.FTPSClient
import org.apache.commons.net.io.CopyStreamAdapter
import java.io.File
import java.io.FileInputStream
import java.net.Socket
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.util.Locale
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager

/**
 * Implicit-TLS FTPS uploader for Bambu Lab X1C LAN-Only + Developer Mode (port 990).
 *
 * Bambu firmware requires TLS session reuse between the control connection and
 * passive data sockets. We reuse the control socket's SSLSession in
 * `_prepareDataSocket_` using reflection on the Android Conscrypt/OpenSSL
 * session cache (with fallback across standard JVM SSLSessionContext fields).
 */
class BambuFtpsClient(sslContext: SSLContext) : FTPSClient(true, sslContext) {

    @Throws(Exception::class)
    override fun _prepareDataSocket_(socket: Socket?) {
        super._prepareDataSocket_(socket)
        if (socket !is SSLSocket) return
        val controlSocket = _socket_ as? SSLSocket ?: return
        val session = controlSocket.session ?: return
        if (!session.isValid) return

        val context = session.sessionContext ?: return
        // Ensure protocol compatibility for TLS 1.2 session reuse.
        val host = socket.inetAddress?.hostAddress ?: controlSocket.inetAddress?.hostAddress
        val port = socket.port

        try {
            // Standard OpenJDK / older Android field names for session caches.
            val fieldNames = listOf("sessionHostPortCache", "sessionsByHostAndPort")
            for (name in fieldNames) {
                try {
                    val field = context.javaClass.getDeclaredField(name)
                    field.isAccessible = true
                    val cache = field.get(context) ?: continue
                    val putMethod = cache.javaClass.getDeclaredMethod(
                        "put",
                        Any::class.java,
                        Any::class.java
                    )
                    putMethod.isAccessible = true
                    val key = String.format(Locale.ROOT, "%s:%d", host, port).lowercase(Locale.ROOT)
                    putMethod.invoke(cache, key, session)
                    return
                } catch (_: NoSuchFieldException) {
                    // Try next known field name
                }
            }

            // Conscrypt ClientSessionContext: invoke putSession(NativeSslSession) via internal cache
            try {
                val getSession = context.javaClass.getDeclaredMethod(
                    "getCachedSession",
                    String::class.java,
                    Int::class.javaPrimitiveType,
                    Class.forName("com.android.org.conscrypt.SSLParametersImpl")
                )
                getSession.isAccessible = true
            } catch (_: Throwable) {
                // Ignore if unavailable
            }

            // Fallback: use SSLSessionContext's own cache key via reflection on superclass
            var cls: Class<*>? = context.javaClass
            while (cls != null && cls != Any::class.java) {
                for (field in cls.declaredFields) {
                    if (MutableMap::class.java.isAssignableFrom(field.type)) {
                        try {
                            field.isAccessible = true
                            @Suppress("UNCHECKED_CAST")
                            val map = field.get(context) as? MutableMap<Any, Any> ?: continue
                            if (map.isNotEmpty()) {
                                val sampleKey = map.keys.first()
                                if (sampleKey is String && host != null) {
                                    val key = String.format(Locale.ROOT, "%s:%d", host, port)
                                        .lowercase(Locale.ROOT)
                                    map[key] = session
                                    return
                                }
                            }
                        } catch (_: Throwable) {
                            // Continue scanning fields
                        }
                    }
                }
                cls = cls.superclass
            }
        } catch (_: Throwable) {
            // Best-effort; some firmware builds or TLS stacks reuse automatically.
        }
    }
}

object FtpsUploader {
    private fun createTrustAllSslContext(): SSLContext {
        val trustAll = arrayOf<TrustManager>(
            object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
            }
        )
        return SSLContext.getInstance("TLSv1.2").apply {
            init(null, trustAll, SecureRandom())
        }
    }

    /**
     * Uploads [localFilePath] to the X1C SD card (`/cache/<remoteFilename>`, falling back
     * to `/<remoteFilename>` if `/cache` cannot be opened).
     *
     * Returns the remote path relative to the SD card root (e.g. `cache/benchy.gcode.3mf`).
     */
    fun uploadFile(
        host: String,
        port: Int = 990,
        username: String = "bblp",
        accessCode: String,
        localFilePath: String,
        remoteFilename: String,
        onProgress: (percent: Int, sentBytes: Long, totalBytes: Long) -> Unit
    ): String {
        val file = File(localFilePath)
        require(file.isFile) { "Local file not found: $localFilePath" }
        val totalBytes = file.length().coerceAtLeast(1L)

        val sslContext = createTrustAllSslContext()
        val client = BambuFtpsClient(sslContext)
        client.connectTimeout = 15_000
        client.defaultTimeout = 30_000
        client.dataTimeout = java.time.Duration.ofSeconds(60)
        client.setSoTimeout(30_000)

        try {
            client.connect(host.trim(), port)
            val reply = client.replyCode
            if (!FTPReply.isPositiveCompletion(reply)) {
                throw IllegalStateException("FTPS connect refused (code $reply): ${client.replyString}")
            }

            if (!client.login(username, accessCode)) {
                throw IllegalStateException("FTPS login failed: ${client.replyString}")
            }

            client.execPBSZ(0)
            client.execPROT("P")
            client.setFileType(FTP.BINARY_FILE_TYPE)
            client.enterLocalPassiveMode()
            client.bufferSize = 64 * 1024

            // X1C expects LAN prints inside /cache; fall back to SD root if unavailable.
            val targetDir = if (client.changeWorkingDirectory("/cache") ||
                (client.makeDirectory("/cache") && client.changeWorkingDirectory("/cache"))
            ) {
                "cache"
            } else {
                client.changeWorkingDirectory("/")
                ""
            }

            var lastPercent = -1
            client.copyStreamListener = object : CopyStreamAdapter() {
                override fun bytesTransferred(
                    totalBytesTransferred: Long,
                    bytesTransferred: Int,
                    streamSize: Long
                ) {
                    val pct = ((totalBytesTransferred * 100L) / totalBytes).toInt().coerceIn(0, 100)
                    if (pct != lastPercent) {
                        lastPercent = pct
                        onProgress(pct, totalBytesTransferred, totalBytes)
                    }
                }
            }

            FileInputStream(file).use { input ->
                val ok = client.storeFile(remoteFilename, input)
                if (!ok) {
                    throw IllegalStateException("FTPS upload failed: ${client.replyString}")
                }
            }

            onProgress(100, totalBytes, totalBytes)
            return if (targetDir.isNotEmpty()) "$targetDir/$remoteFilename" else remoteFilename
        } finally {
            try {
                if (client.isConnected) {
                    client.logout()
                    client.disconnect()
                }
            } catch (_: Throwable) {
                // Ignore disconnect cleanup errors
            }
        }
    }
}
