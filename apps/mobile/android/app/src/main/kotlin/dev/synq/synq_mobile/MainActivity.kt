package dev.synq.synq_mobile

import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ResultReceiver
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.security.MessageDigest
import java.net.Inet4Address
import java.net.NetworkInterface

class MainActivity : FlutterActivity() {
    private var linkChannel: MethodChannel? = null
    private var initialLink: String? = null
    private var discoveryLock: WifiManager.MulticastLock? = null

    override fun onStart() {
        super.onStart()
        try {
            discoveryLock = applicationContext.getSystemService(WifiManager::class.java)
                .createMulticastLock("Synq:discovery")
                .apply { setReferenceCounted(false); acquire() }
        } catch (_: RuntimeException) {
            // Broadcast and manual pairing remain available.
        }
    }

    override fun onStop() {
        discoveryLock?.takeIf { it.isHeld }?.release()
        discoveryLock = null
        super.onStop()
    }

    private fun lanAddresses(): Map<String, List<String>> {
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val interfaces = connectivity.allNetworks.flatMap { network ->
            val capabilities = connectivity.getNetworkCapabilities(network)
            if (capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) != true &&
                capabilities?.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) != true) {
                return@flatMap emptyList()
            }
            val name = connectivity.getLinkProperties(network)?.interfaceName
                ?: return@flatMap emptyList()
            NetworkInterface.getByName(name)?.interfaceAddresses.orEmpty()
        }
        return mapOf(
            "addresses" to interfaces.mapNotNull { (it.address as? Inet4Address)?.hostAddress }.distinct(),
            "broadcasts" to interfaces.mapNotNull { (it.broadcast as? Inet4Address)?.hostAddress }.distinct()
        )
    }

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
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "synq/digest", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            val bytes = call.arguments as? ByteArray
            if (call.method == "sha256" && bytes != null) {
                result.success(MessageDigest.getInstance("SHA-256").digest(bytes))
            } else {
                result.notImplemented()
            }
        }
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
                    "fileThumbnail" -> {
                        val path = call.argument<String>("path")!!
                        val type = call.argument<String>("type")!!
                        kotlin.concurrent.thread {
                            val preview = try {
                                fileThumbnail(path, type)
                            } catch (_: Exception) {
                                null
                            }
                            runOnUiThread { result.success(preview) }
                        }
                    }
                    "shareLink" -> {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                        }
                        try {
                            startActivity(Intent.createChooser(send, "Share invitation"))
                            result.success(null)
                        } catch (error: android.content.ActivityNotFoundException) {
                            result.error("share_link", error.message, null)
                        }
                    }
                    "deviceName" -> {
                        val model = Build.MODEL.trim()
                        val brand = Build.MANUFACTURER.trim().lowercase().replaceFirstChar { it.uppercase() }
                        result.success(when {
                            model.isBlank() || model.equals("unknown", true) -> "Android phone"
                            model.startsWith(brand, ignoreCase = true) -> model
                            else -> "$brand $model"
                        })
                    }
                    "storageDir" -> {
                        result.success(filesDir.absolutePath)
                    }
                    "lanAddresses" -> {
                        try {
                            result.success(lanAddresses())
                        } catch (_: Exception) {
                            result.success(emptyMap<String, List<String>>())
                        }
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
