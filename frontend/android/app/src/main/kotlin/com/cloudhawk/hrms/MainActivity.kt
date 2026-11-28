package com.cloudhawk.hrms

import android.view.WindowManager
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.InstallStateUpdatedListener
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Lets sensitive screens (payslip, HR letters, documents) turn on
        // FLAG_SECURE while they are open: no screenshots or screen
        // recordings, and a blank preview in the recent-apps switcher.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.cloudhawk.hrms/secure_screen")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        val secure = call.arguments as? Boolean ?: false
                        runOnUiThread {
                            if (secure) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Download progress of a Google Play flexible update (bytes so far
        // and total) for the update banner; the in_app_update plugin only
        // reports the stage.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.cloudhawk.hrms/update_progress")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private val manager = AppUpdateManagerFactory.create(applicationContext)
                private var listener: InstallStateUpdatedListener? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val sink = events ?: return
                    listener?.let { manager.unregisterListener(it) }
                    val next = InstallStateUpdatedListener { state ->
                        runOnUiThread {
                            sink.success(
                                mapOf(
                                    "status" to state.installStatus(),
                                    "downloaded" to state.bytesDownloaded(),
                                    "total" to state.totalBytesToDownload(),
                                )
                            )
                        }
                    }
                    listener = next
                    manager.registerListener(next)
                }

                override fun onCancel(arguments: Any?) {
                    listener?.let { manager.unregisterListener(it) }
                    listener = null
                }
            })
    }
}
