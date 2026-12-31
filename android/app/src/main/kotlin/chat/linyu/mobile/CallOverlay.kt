package chat.linyu.mobile

import android.animation.ValueAnimator
import android.app.ActivityManager
import android.app.KeyguardManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import android.text.TextUtils
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.widget.Chronometer
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Same lifetime as the cached Flutter engine and its LiveKit tracks. */
internal class CallOverlayPlugin : FlutterPlugin {
    lateinit var overlay: CallOverlay
        private set

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        overlay = CallOverlay(binding.applicationContext, binding.binaryMessenger)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        overlay.dispose()
    }
}

/** One non-focusable window for both in-app and cross-app multitasking. */
internal class CallOverlay(private val app: Context, messenger: BinaryMessenger) {
    private val bridge = MethodChannel(messenger, "chat.linyu.mobile/callWindow")
    @Suppress("DEPRECATION")
    private val type = if (Build.VERSION.SDK_INT >= 26)
        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else WindowManager.LayoutParams.TYPE_PHONE
    // Never use the Activity window token or its themed context for this view.
    private val context by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val display = app.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)
            app.createDisplayContext(display).createWindowContext(type, null)
        } else app
    }
    private val windows by lazy { context.getSystemService(WindowManager::class.java) }
    private var host: MainActivity? = null
    private var taskId = -1
    private var data: Map<*, *>? = null
    private var permission: OverlayPermission? = null
    private var card: FrameLayout? = null
    private var layout: WindowManager.LayoutParams? = null
    private var background = false
    private var dockRight = true
    private var startedAt = 0L
    private var vertical: Int? = null
    private var snap: ValueAnimator? = null
    private val screen = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == Intent.ACTION_SCREEN_OFF) hide() else refresh()
        }
    }

    private fun watchScreen() {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        if (Build.VERSION.SDK_INT >= 33) app.registerReceiver(screen, filter, Context.RECEIVER_NOT_EXPORTED)
        else app.registerReceiver(screen, filter)
    }

    private fun clearCall() {
        vertical = null
        if (permission != null) app.unregisterReceiver(screen)
        permission?.dispose()
        permission = null
        hide()
    }

    private fun dp(value: Int) = (context.resources.displayMetrics.density * value).roundToInt()
    private fun rounded(color: Int, radius: Int) = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(radius).toFloat()
    }

    init {
        bridge.setMethodCallHandler { call, result ->
            when (call.method) {
                "configure" -> {
                    val before = data
                    data = call.arguments as? Map<*, *>
                    startedAt = SystemClock.elapsedRealtime() - ((data?.get("elapsed") as? Number)?.toLong() ?: 0L)
                    if (data == null) {
                        clearCall()
                    } else {
                        if (permission == null) {
                            watchScreen()
                            permission = OverlayPermission(app) { refresh() }
                        }
                        permission?.video = data?.get("video") == true
                        permission?.dark = data?.get("dark") == true
                    }
                    val rebuild = listOf("local", "remote", "localFirst", "back", "video", "talking", "name", "dark")
                        .any { before?.get(it) != data?.get(it) }
                    result.success(refresh(rebuild))
                }
                "background" -> result.success(data != null && host?.moveTaskToBack(true) == true)
                "overlayNotice" -> {
                    val activity = host
                    if (background || activity == null || activity.isFinishing || activity.isDestroyed ||
                        data?.get("small") != true || refresh() != "permission") {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    if (runCatching { permission?.notifyOnce(activity) }.isSuccess) result.success(null)
                    else result.error("overlay", "Overlay prompt unavailable", null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun attach(activity: MainActivity) {
        host = activity
        taskId = activity.taskId
        bridge.invokeMethod("attached", null)
    }

    fun detach(activity: MainActivity) {
        if (activity !== host) return
        host = null
        background = true
        refresh()
    }

    fun visibility(activity: MainActivity, away: Boolean) {
        if (activity !== host) return
        background = away
        refresh()
    }

    private fun resize() {
        snap?.cancel()
        layout?.let { position(it, if (dockRight) Int.MAX_VALUE else 0, vertical ?: dp(68)) }
    }

    fun dispose() {
        host = null
        data = null
        clearCall()
        bridge.setMethodCallHandler(null)
    }

    private fun hide() {
        snap?.cancel()
        snap = null
        val view = card ?: return
        card = null
        layout = null
        runCatching { windows.removeViewImmediate(view) }
        bridge.invokeMethod("visible", false)
    }

    private fun refresh(rebuild: Boolean = false): String {
        val config = data
        if (config == null || (!background && config["small"] != true) ||
            !app.getSystemService(PowerManager::class.java).isInteractive ||
            app.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            hide()
            return "hidden"
        }
        if (!Settings.canDrawOverlays(app)) {
            hide()
            if (background) permission?.notifyOnce()
            return "permission"
        }
        permission?.clearNotice()
        if (card != null && !rebuild) return "visible"
        val video = config["video"] == true
        return try {
            val view = card ?: object : FrameLayout(context) {
                override fun onConfigurationChanged(newConfig: Configuration) {
                    super.onConfigurationChanged(newConfig)
                    // The other app can rotate while MainActivity is gone.
                    post { if (card === this) resize() }
                }
            }.apply {
                clipToOutline = true
                elevation = dp(7).toFloat()
                contentDescription = "返回通话"
                setOnClickListener { restore() }
                setOnTouchListener(dragListener())
            }
            view.removeAllViews()
            view.background = rounded(if (config["dark"] == true) Color.rgb(27, 38, 54) else Color.WHITE, 13)
            fill(view, config)
            if (card == null) {
                val params = WindowManager.LayoutParams(
                    dp(if (video) 98 else 84), dp(if (video) 147 else 96), type,
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                        WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                        WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
                    PixelFormat.TRANSLUCENT
                ).apply { gravity = Gravity.TOP or Gravity.LEFT }
                position(params, if (dockRight) Int.MAX_VALUE else 0, vertical ?: dp(68))
                windows.addView(view, params)
                layout = params
                card = view
                bridge.invokeMethod("visible", true)
            }
            "visible"
        } catch (error: RuntimeException) {
            Log.w("CallOverlay", "Cannot show window: ${error.javaClass.simpleName}")
            hide()
            "unavailable"
        }
    }

    private fun fill(view: FrameLayout, config: Map<*, *>) {
        val name = config["name"] as? String ?: "林语"
        val dark = config["dark"] == true
        val accent = if (dark) Color.rgb(125, 210, 188) else Color.rgb(20, 136, 106)
        val info = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(5), 0, dp(5), 0)
            addView(LinearLayout(context).apply {
                gravity = Gravity.CENTER
                setPadding(0, 0, 0, dp(5))
                for (h in listOf(6, 12, 18, 10, 7)) {
                    addView(View(context).apply { background = rounded(accent, 2) },
                        LinearLayout.LayoutParams(dp(3), dp(h)).apply {
                            marginStart = dp(1)
                            marginEnd = dp(1)
                        })
                }
            })
            addView(TextView(context).apply {
                text = name
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                setTextColor(if (dark) Color.WHITE else Color.rgb(27, 38, 54))
                textSize = 13f
            })
            addView(Chronometer(context).apply {
                setTextColor(accent)
                textSize = 12f
                gravity = Gravity.CENTER
                setPadding(0, dp(2), 0, 0)
                if (config["talking"] == true) {
                    base = startedAt
                    start()
                } else text = "呼叫中"
            })
        }
        view.addView(info)
        val peer = CallVideo.find(config["remote"] as? String)
        val self = CallVideo.find(config["local"] as? String)
        val swap = config["localFirst"] == true && self != null && peer != null
        val main = if (swap) self else peer
        val inset = if (swap) peer else self
        val mirror = config["back"] != true
        if (main != null) view.addView(CallVideo(context, main, swap && mirror))
        if (inset != null) {
            val box = FrameLayout(context).apply {
                background = rounded(Color.rgb(41, 54, 72), 5)
                clipToOutline = true
                addView(CallVideo(context, inset, !swap && mirror))
            }
            view.addView(box, FrameLayout.LayoutParams(dp(26), dp(37), Gravity.TOP or Gravity.END).apply {
                topMargin = dp(5)
                marginEnd = dp(5)
            })
        }
    }

    private fun restore() {
        if (background) {
            runCatching {
                val tasks = app.getSystemService(ActivityManager::class.java).appTasks
                @Suppress("DEPRECATION")
                val task = tasks.firstOrNull {
                    val info = it.taskInfo
                    (if (Build.VERSION.SDK_INT >= 29) info.taskId else info.id) == taskId
                }
                // Immediately after Home, moveToFront() can silently discard
                // the tap. An activity launch can be queued by the system.
                val intent = Intent(app, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                if (task != null) task.startActivity(app, intent, null)
                else app.startActivity(intent)
            }.onFailure {
                Log.w("CallOverlay", "Cannot restore task: ${it.javaClass.simpleName}")
                return
            }
        }
        bridge.invokeMethod("restore", null)
        if (!background) hide()
    }

    private fun position(p: WindowManager.LayoutParams, x: Int, y: Int) {
        val metrics = context.resources.displayMetrics
        p.x = x.coerceIn(dp(10), (metrics.widthPixels - p.width - dp(10)).coerceAtLeast(dp(10)))
        p.y = y.coerceIn(dp(6), (metrics.heightPixels - p.height - dp(48)).coerceAtLeast(dp(6)))
        card?.let { runCatching { windows.updateViewLayout(it, p) } }
    }

    private fun dragListener(): View.OnTouchListener {
        val slop = ViewConfiguration.get(context).scaledTouchSlop
        var originX = 0f
        var originY = 0f
        var x = 0
        var y = 0
        var dragging = false
        var pressed = false
        return View.OnTouchListener { v, e ->
            val p = layout ?: return@OnTouchListener false
            if (v !== card) return@OnTouchListener false
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    snap?.cancel()
                    pressed = true
                    originX = e.rawX
                    originY = e.rawY
                    x = p.x
                    y = p.y
                    dragging = false
                }
                MotionEvent.ACTION_POINTER_DOWN -> dragging = true
                MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (!pressed) return@OnTouchListener true
                    // A fast fling can be delivered as DOWN + UP with no MOVE.
                    val dx = (e.rawX - originX).roundToInt()
                    val dy = (e.rawY - originY).roundToInt()
                    if (e.actionMasked != MotionEvent.ACTION_CANCEL) {
                        if (dx * dx + dy * dy > slop * slop) dragging = true
                        if (dragging) position(p, x + dx, y + dy)
                    }
                    if (e.actionMasked == MotionEvent.ACTION_MOVE) return@OnTouchListener true
                    pressed = false
                    if (dragging) {
                        val width = context.resources.displayMetrics.widthPixels
                        dockRight = p.x + p.width / 2 >= width / 2
                        vertical = p.y
                        snap = ValueAnimator.ofInt(p.x, if (dockRight) width - p.width - dp(10) else dp(10)).apply {
                            duration = 150
                            addUpdateListener { position(p, it.animatedValue as Int, p.y) }
                            start()
                        }
                    } else if (e.actionMasked == MotionEvent.ACTION_UP &&
                        e.eventTime - e.downTime < ViewConfiguration.getLongPressTimeout()) {
                        v.performClick()
                    }
                }
            }
            true
        }
    }
}
