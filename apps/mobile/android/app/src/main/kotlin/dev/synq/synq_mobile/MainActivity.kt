package dev.synq.synq_mobile

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ResultReceiver
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var linkChannel: MethodChannel? = null
    private var initialLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        initialLink = intent?.dataString
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = intent.dataString
        if (!link.isNullOrEmpty()) {
            linkChannel?.invokeMethod("openLink", link)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "synq/updates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installed" -> {
                        @Suppress("DEPRECATION")
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(mapOf(
                            "version" to info.versionName,
                            "abi" to Build.SUPPORTED_ABIS.firstOrNull()
                        ))
                    }
                    "open" -> {
                        try {
                            val url = Uri.parse(call.arguments as String)
                            startActivity(Intent(Intent.ACTION_VIEW, url))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("open_update", "Could not open the download link.", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "synq/sharing")
            .setMethodCallHandler { call, result ->
                val intent = Intent(this, SharingService::class.java)
                when (call.method) {
                    "start" -> {
                        intent.putExtra("ready", object : ResultReceiver(Handler(Looper.getMainLooper())) {
                            override fun onReceiveResult(resultCode: Int, resultData: Bundle?) {
                                if (resultCode == 1) result.success(null)
                                else result.error("sharing_service", "Could not keep sharing active.", null)
                            }
                        })
                        try {
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent)
                            else startService(intent)
                        } catch (error: RuntimeException) {
                            result.error("sharing_service", error.message, null)
                        }
                    }
                    "stop" -> {
                        stopService(intent)
                        result.success(null)
                    }
                    "storageDir" -> {
                        result.success(filesDir.absolutePath)
                    }
                    else -> result.notImplemented()
                }
            }
        linkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "synq/links").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "initialLink" -> {
                        result.success(initialLink)
                        initialLink = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onDestroy() {
        if (isFinishing) stopService(Intent(this, SharingService::class.java))
        super.onDestroy()
    }
}
