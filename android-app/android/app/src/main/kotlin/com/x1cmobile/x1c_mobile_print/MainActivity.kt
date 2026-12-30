package com.x1cmobile.x1c_mobile_print

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val ftpsChannel = "com.x1cmobile/ftps"
    private val progressChannel = "com.x1cmobile/ftps_progress"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var progressSink: EventChannel.EventSink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, progressChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    progressSink = events
                }

                override fun onCancel(arguments: Any?) {
                    progressSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ftpsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "uploadFile" -> {
                        val host = call.argument<String>("host")
                        val port = call.argument<Int>("port") ?: 990
                        val accessCode = call.argument<String>("accessCode")
                        val localPath = call.argument<String>("localPath")
                        val remoteFilename = call.argument<String>("remoteFilename")

                        if (host.isNullOrBlank() || accessCode.isNullOrBlank() ||
                            localPath.isNullOrBlank() || remoteFilename.isNullOrBlank()
                        ) {
                            result.error("INVALID_ARGS", "Missing FTPS upload parameters", null)
                            return@setMethodCallHandler
                        }

                        executor.execute {
                            try {
                                val remotePath = FtpsUploader.uploadFile(
                                    host = host,
                                    port = port,
                                    accessCode = accessCode,
                                    localFilePath = localPath,
                                    remoteFilename = remoteFilename,
                                ) { percent, sentBytes, totalBytes ->
                                    mainHandler.post {
                                        progressSink?.success(
                                            mapOf(
                                                "percent" to percent,
                                                "sentBytes" to sentBytes,
                                                "totalBytes" to totalBytes,
                                            )
                                        )
                                    }
                                }
                                mainHandler.post {
                                    result.success(remotePath)
                                }
                            } catch (exc: Exception) {
                                mainHandler.post {
                                    result.error(
                                        "FTPS_ERROR",
                                        exc.message ?: exc.javaClass.simpleName,
                                        null
                                    )
                                }
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }
}
