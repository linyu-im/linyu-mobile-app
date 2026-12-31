package chat.linyu.mobile

import android.app.Activity
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import kotlin.math.roundToInt

/** A dialog owned by our activity, so the explanation itself needs no overlay permission. */
class OverlayPermissionActivity : Activity() {
    private fun dp(n: Int) = (resources.displayMetrics.density * n).roundToInt()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val guide = OverlayPermission.forIntent(intent)
        if (guide == null || Settings.canDrawOverlays(this)) {
            guide?.refresh?.invoke()
            finish()
            return
        }
        guide.attach(this)
        setFinishOnTouchOutside(true)
        val dark = guide.dark
        val ink = if (dark) 0xFFF0F3F8.toInt() else 0xFF19212B.toInt()
        val sub = if (dark) 0xFFB5C0D0.toInt() else 0xFF606B79.toInt()
        val accent = if (dark) 0xFF79B6FF.toInt() else 0xFF176BCB.toInt()
        val border = if (dark) 0xFF353D49.toInt() else 0xFFE7EAF0.toInt()
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = GradientDrawable().apply {
                cornerRadius = dp(16).toFloat()
                setColor(if (dark) 0xFF202630.toInt() else Color.WHITE)
            }
            clipToOutline = true
        }
        panel.addView(TextView(this).apply {
            text = "开启通话悬浮窗"
            gravity = Gravity.CENTER
            textSize = 17f
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(ink)
            setPadding(dp(20), dp(23), dp(20), dp(10))
        }, MATCH_PARENT, WRAP_CONTENT)
        panel.addView(TextView(this).apply {
            text = "请在林语设置中开启悬浮窗权限，\n允许在其他应用上层显示${guide.kind}。"
            gravity = Gravity.CENTER
            setTextColor(sub)
            textSize = 15f
            setLineSpacing(dp(4).toFloat(), 1f)
            setPadding(dp(22), 0, dp(22), dp(22))
        }, MATCH_PARENT, WRAP_CONTENT)
        fun divider() = View(this).apply { setBackgroundColor(border) }
        fun action(label: String, color: Int, click: () -> Unit) = Button(this).apply {
            text = label
            textSize = 16f
            setTextColor(color)
            minHeight = dp(50)
            setPadding(dp(4), dp(10), dp(4), dp(10))
            stateListAnimator = null
            background = RippleDrawable(ColorStateList.valueOf(0x18859ABA), null, null)
            layoutParams = LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f)
            setOnClickListener { click() }
        }
        panel.addView(divider(), MATCH_PARENT, 1)
        panel.addView(LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            addView(action("取消", ink) { finish() })
            addView(divider(), 1, MATCH_PARENT)
            addView(action("去设置", accent) { openSettings() }.apply {
                setTypeface(typeface, Typeface.BOLD)
            })
        }, MATCH_PARENT, WRAP_CONTENT)
        setContentView(ScrollView(this).apply { addView(panel, MATCH_PARENT, WRAP_CONTENT) })
        val width = resources.displayMetrics.widthPixels
        window.setLayout(minOf(dp(320), (width * 0.84f).roundToInt()), WRAP_CONTENT)
    }

    @Suppress("DEPRECATION")
    private fun openSettings() {
        val guide = OverlayPermission.forIntent(intent)
        if (guide == null || Settings.canDrawOverlays(this)) {
            guide?.refresh?.invoke()
            finish()
            return
        }
        val app = Uri.fromParts("package", packageName, null)
        // Android 11+ ignores the package on the standard overlay intent.
        // Use the public app-specific page, not a privileged Settings component.
        val overlay = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, app)
        val details = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
        val useDetails = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
        runCatching { startActivityForResult(if (useDetails) details else overlay, 1) }.recoverCatching {
            startActivityForResult(if (useDetails) overlay else details, 1)
        }.recoverCatching {
            startActivityForResult(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION), 1)
        }.onFailure {
            Toast.makeText(this, "请在系统设置中允许林语显示在其他应用上层", Toast.LENGTH_LONG).show()
            finish()
        }
    }

    @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 1) {
            OverlayPermission.forIntent(intent)?.refresh?.invoke()
            finish()
        }
    }
}
