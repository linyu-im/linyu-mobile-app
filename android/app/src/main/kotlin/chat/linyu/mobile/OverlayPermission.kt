package chat.linyu.mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.lang.ref.WeakReference
import java.util.UUID

/** Lives only as long as the active call. Never bring the task forward on Home. */
internal class OverlayPermission(private val context: Context, val refresh: () -> Unit) {
    companion object {
        private const val CHANNEL = "call_overlay"
        private const val NOTICE = 4
        private var current: WeakReference<OverlayPermission>? = null

        fun forIntent(intent: Intent) = current?.get()?.takeIf { it.token == intent.action }
    }

    private val manager = context.getSystemService(NotificationManager::class.java)
    private val token = UUID.randomUUID().toString()
    private var notified = false
    private var posted = false
    private var explained = false
    private var dialog: WeakReference<OverlayPermissionActivity>? = null
    var video = false
    var dark = false
    val kind get() = if (video) "视频通话" else "语音通话"

    init {
        current = WeakReference(this)
    }

    private fun intent() = Intent(context, OverlayPermissionActivity::class.java).setAction(token)

    private fun explain(host: MainActivity?) {
        if (host == null || host.isFinishing || host.isDestroyed || explained) return
        explained = true
        clearNotice()
        host.startActivity(intent())
    }

    fun attach(activity: OverlayPermissionActivity) {
        explained = true
        dialog = WeakReference(activity)
        clearNotice()
    }

    // A separate task for the notification tap keeps the current app underneath
    // the dialog. Cancelling returns to that app instead of opening the chat list.
    @Suppress("DEPRECATION")
    fun notifyOnce(foreground: MainActivity? = null) {
        if (notified || explained) return
        val blocked = (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) ||
            (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) ||
            (Build.VERSION.SDK_INT >= 26 &&
                manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE)
        if (blocked) {
            explain(foreground)
            return
        }
        val body = "切换应用后无法显示通话小窗，点此设置。"
        val target = intent().addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(context, NOTICE, target,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "通话悬浮窗提醒", NotificationManager.IMPORTANCE_HIGH).apply {
                    setSound(null, null)
                    enableVibration(false)
                }
            )
            Notification.Builder(context, CHANNEL).setTimeoutAfter(60000L)
        } else Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        val notice = builder.setSmallIcon(R.drawable.ic_message)
            .setContentTitle("${kind}未开启悬浮窗")
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setCategory(Notification.CATEGORY_STATUS)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .build()
        posted = runCatching { manager.notify(NOTICE, notice) }.isSuccess
        notified = posted
        if (!posted) explain(foreground)
    }

    fun clearNotice() {
        if (posted) manager.cancel(NOTICE)
        posted = false
    }

    fun dispose() {
        if (current?.get() === this) current = null
        clearNotice()
        dialog?.get()?.finish()
        dialog = null
    }
}
