package chat.linyu.mobile

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Keep the authenticated socket alive while the notification service owns it.
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        return cache.get("linyu") ?: FlutterEngine(context.applicationContext).also {
            cache.put("linyu", it)
            MessageService.bind(context.applicationContext, it)
            StorageUsage.bind(context.applicationContext, it)
            it.plugins.add(CallOverlayPlugin())
            bindPolicies(context.applicationContext, it)
        }
    }

    override fun shouldDestroyEngineWithHost() = false

    // The engine outlives this Activity. Keep the screen flag on its current
    // window only and detach the handler when that window is destroyed.
    private var displayChannel: MethodChannel? = null
    private var callOverlay: CallOverlay? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val plugin = flutterEngine.plugins.get(CallOverlayPlugin::class.java) as CallOverlayPlugin
        callOverlay = plugin.overlay.also { it.attach(this) }
        displayChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chat.linyu.mobile/display")
        displayChannel?.setMethodCallHandler { call, result ->
            if (call.method != "keepScreenOn") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            findViewById<View>(android.R.id.content).keepScreenOn = call.arguments == true
            result.success(null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Android may discard the Activity as soon as Home is pressed. The
        // engine, call and system window must continue without this host.
        callOverlay?.detach(this)
        callOverlay = null
        displayChannel?.setMethodCallHandler(null)
        displayChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun bindPolicies(context: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "chat.linyu.mobile/policies")
            .setMethodCallHandler { call, result ->
                if (call.method !in setOf("terms", "privacy")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val link = Uri.parse("https://linyu.chat/${call.method}")
                val intent = Intent(Intent.ACTION_VIEW, link).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                result.success(runCatching { context.startActivity(intent) }.isSuccess)
            }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            // Observe the parent. FlutterView owns its own callback for per-frame insets.
            val channel = MethodChannel(flutterEngine!!.dartExecutor.binaryMessenger, "chat.linyu.mobile/ime")
            findViewById<View>(android.R.id.content).setWindowInsetsAnimationCallback(
                object : WindowInsetsAnimation.Callback(WindowInsetsAnimation.Callback.DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                    override fun onStart(
                        animation: WindowInsetsAnimation,
                        bounds: WindowInsetsAnimation.Bounds,
                    ): WindowInsetsAnimation.Bounds {
                        if ((animation.typeMask and WindowInsets.Type.ime()) != 0) {
                            channel.invokeMethod("height", bounds.upperBound.bottom)
                        }
                        return bounds
                    }

                    override fun onProgress(
                        insets: WindowInsets,
                        runningAnimations: MutableList<WindowInsetsAnimation>,
                    ) = insets
                },
            )
        }
        if (state == null) MessageService.open(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        MessageService.open(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        callOverlay?.visibility(this, true)
    }

    override fun onStop() {
        callOverlay?.visibility(this, true)
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        callOverlay?.visibility(this, false)
    }
}
