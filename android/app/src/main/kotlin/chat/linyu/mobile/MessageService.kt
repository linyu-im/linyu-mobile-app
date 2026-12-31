package chat.linyu.mobile

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MessageService : Service() {
    private enum class Tone(val resource: String) {
        MESSAGE("linyu_message"), AUDIO("linyu_call"), VIDEO("linyu_video");

        val isCall get() = this != MESSAGE
        companion object {
            fun from(value: String?) = when (value) {
                "audio" -> AUDIO
                "video" -> VIDEO
                else -> MESSAGE
            }
        }
    }

    companion object {
        private const val SYNC = 1
        private const val CALL = 2
        private const val END_CALL = "chat.linyu.mobile.END_CALL"
        private var player: MediaPlayer? = null
        private var messageChannel = "message_v2"
        private var callChannel = "invite_v2"
        private var videoChannel = "video_invite_v2"

        private fun channelFor(tone: Tone) = when (tone) {
            Tone.MESSAGE -> messageChannel
            Tone.AUDIO -> callChannel
            Tone.VIDEO -> videoChannel
        }

        private fun attributes(call: Boolean) = AudioAttributes.Builder()
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .setUsage(if (call) AudioAttributes.USAGE_NOTIFICATION_RINGTONE else AudioAttributes.USAGE_NOTIFICATION)
            .build()

        private fun sound(context: Context, tone: Tone): Uri =
            Uri.parse("android.resource://${context.packageName}/raw/${tone.resource}")

        @android.annotation.TargetApi(26)
        private fun createChannel(context: Context, manager: NotificationManager, oldId: String,
                                  label: String, tone: Tone): String {
            val id = if (tone == Tone.VIDEO) "video_invite_v2" else "${oldId}_v2"
            if (manager.getNotificationChannel(id) != null) return id
            val old = manager.getNotificationChannel(oldId)
            // Respect channels the user has already silenced or customized.
            if (old != null && (old.importance < NotificationManager.IMPORTANCE_HIGH ||
                    old.sound == null || (Build.VERSION.SDK_INT >= 30 && old.hasUserSetSound()))) {
                return oldId
            }
            val channel = NotificationChannel(id, label, NotificationManager.IMPORTANCE_HIGH)
            channel.setSound(sound(context, tone), attributes(tone.isCall))
            manager.createNotificationChannel(channel)
            return id
        }

        private fun silence() {
            player?.release()
            player = null
        }

        private fun play(context: Context, manager: NotificationManager, tone: Tone) {
            silence()
            val call = tone.isCall
            val audio = context.getSystemService(AudioManager::class.java)
            if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
                manager.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL ||
                (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled())) return
            val uri = if (Build.VERSION.SDK_INT >= 26) {
                val channel = manager.getNotificationChannel(channelFor(tone)) ?: return
                if (channel.importance < NotificationManager.IMPORTANCE_DEFAULT) return
                val selected = channel.sound ?: return
                if (call && Build.VERSION.SDK_INT >= 30 && !channel.hasUserSetSound()) {
                    sound(context, tone)
                } else selected
            } else sound(context, tone)
            startPlayer(context, uri, attributes(call), call)
        }

        // The outgoing tone follows the in-call route and volume, not the
        // notification channel. LiveKit owns audio focus and device switching.
        private fun ringback(context: Context) {
            silence()
            val attributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            startPlayer(context, sound(context, Tone.AUDIO), attributes, true)
        }

        private fun startPlayer(context: Context, uri: Uri, attributes: AudioAttributes, loop: Boolean) {
            val next = MediaPlayer()
            player = next
            try {
                next.setAudioAttributes(attributes)
                next.setDataSource(context, uri)
                next.isLooping = loop
                next.setOnPreparedListener { if (player === it) it.start() }
                next.setOnCompletionListener { if (player === it) silence() }
                next.setOnErrorListener { p, _, _ -> if (player === p) silence(); true }
                next.prepareAsync()
            } catch (_: Exception) {
                silence()
            }
        }
        private var bridge: MethodChannel? = null
        private var ready = false
        private var pending: Any? = null

        fun open(intent: Intent) {
            val peer = intent.getStringExtra("linyuPeer") ?: return
            intent.removeExtra("linyuPeer")
            if (peer.isEmpty()) return
            val recipient = intent.getStringExtra("linyuRecipient")
            val target = if (recipient == null) peer else mapOf(
                "peer" to peer, "recipient" to recipient,
                "server" to intent.getStringExtra("linyuServer")
            )
            if (ready) bridge?.invokeMethod("open", target) else pending = target
        }

        private fun notificationSettings(context: Context, tone: Tone?) {
            val intents = mutableListOf<Intent>()
            if (Build.VERSION.SDK_INT >= 26) {
                if (tone != null) intents += Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, channelFor(tone))
                intents += Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
            }
            intents += Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${context.packageName}"))
            for (target in intents) {
                try {
                    context.startActivity(target.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    return
                } catch (_: android.content.ActivityNotFoundException) {
                    // Some vendor builds only provide the app settings screen.
                } catch (_: SecurityException) {
                    // Try the next public intent.
                }
            }
            throw IllegalStateException("Notification settings unavailable")
        }

        fun bind(context: Context, engine: FlutterEngine) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(
                    NotificationChannel("connection", "保持消息连接", NotificationManager.IMPORTANCE_LOW))
                messageChannel = createChannel(context, manager, "message", "新消息", Tone.MESSAGE)
                callChannel = createChannel(context, manager, "invite", "语音通话邀请", Tone.AUDIO)
                videoChannel = createChannel(context, manager, callChannel, "视频通话邀请", Tone.VIDEO)
            }
            bridge = MethodChannel(engine.dartExecutor.binaryMessenger, "chat.linyu.mobile/background")
            bridge!!.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "notificationSettings" -> notificationSettings(context,
                            (call.arguments as? String)?.let { Tone.from(it) })
                        "notificationStatus" -> {
                            val enabled = Build.VERSION.SDK_INT < 24 || manager.areNotificationsEnabled()
                            val status = mutableMapOf("app" to if (enabled) "enabled" else "off")
                            if (Build.VERSION.SDK_INT >= 26) {
                                for (tone in Tone.values()) {
                                    val channel = manager.getNotificationChannel(channelFor(tone))
                                    status[tone.name.lowercase()] = when {
                                        !enabled || channel?.importance == NotificationManager.IMPORTANCE_NONE -> "off"
                                        channel == null -> "unknown"
                                        channel.sound == null ||
                                            channel.importance < NotificationManager.IMPORTANCE_DEFAULT -> "silent"
                                        else -> "enabled"
                                    }
                                }
                            }
                            result.success(status)
                            return@setMethodCallHandler
                        }
                        "ready" -> {
                            ready = true
                            result.success(pending)
                            pending = null
                            return@setMethodCallHandler
                        }
                        "stop" -> {
                            silence()
                            pending = null
                            ready = false
                            context.stopService(Intent(context, MessageService::class.java))
                            manager.cancelAll()
                        }
                        "mode" -> {
                            ready = true
                            val intent = Intent(context, MessageService::class.java)
                                .putExtra("mode", call.argument<String>("mode"))
                                .putExtra("control", call.argument<String>("control"))
                            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
                            else context.startService(intent)
                        }
                        "tone" -> play(context, manager, Tone.from(call.arguments as? String))
                        "ringback" -> ringback(context)
                        "silence" -> silence()
                        "clearCall" -> manager.cancel(CALL)
                        "clear" -> manager.cancel(call.arguments as String, 3)
                        "alert" -> {
                            val peer = call.argument<String>("peer") ?: ""
                            val tone = Tone.from(call.argument<String>("tone"))
                            val invite = tone.isCall
                            val builder = notice(
                                context, channelFor(tone), peer,
                                call.argument<String>("recipient"), call.argument<String>("server")
                            )
                                .setContentTitle(call.argument<String>("title"))
                                .setContentText(call.argument<String>("body"))
                                .setAutoCancel(true)
                                .setCategory(if (invite) Notification.CATEGORY_CALL else Notification.CATEGORY_MESSAGE)
                                .setPriority(Notification.PRIORITY_HIGH)
                            if (Build.VERSION.SDK_INT < 26) builder.setSound(sound(context, tone), attributes(invite))
                            if (invite) {
                                if (Build.VERSION.SDK_INT >= 26) builder.setTimeoutAfter(45000)
                                val notification = builder.build()
                                notification.flags = notification.flags or Notification.FLAG_INSISTENT
                                manager.notify(CALL, notification)
                            } else manager.notify(peer, 3, builder.build())
                        }
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("notification", e.javaClass.simpleName, null)
                }
            }
        }

        @Suppress("DEPRECATION")
        private fun notice(
            context: Context, channel: String, peer: String,
            recipient: String? = null, server: String? = null
        ): Notification.Builder {
            val target = Intent(context, MainActivity::class.java)
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .setAction("$channel:$server:$recipient:$peer")
                .putExtra("linyuPeer", peer)
                .putExtra("linyuRecipient", recipient)
                .putExtra("linyuServer", server)
            val tap = PendingIntent.getActivity(context, 0, target,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel)
                else Notification.Builder(context)
            return builder.setSmallIcon(R.drawable.ic_message).setContentIntent(tap)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private var callControl: String? = null

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Removing the permission dialog's separate task must not end the call.
        if (rootIntent?.component?.className == MainActivity::class.java.name) {
            callControl?.let { bridge?.invokeMethod("taskRemoved", it) }
        }
        super.onTaskRemoved(rootIntent)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == END_CALL) {
            val token = intent.data?.schemeSpecificPart
            if (token != null && token == callControl) bridge?.invokeMethod("hangup", token)
            if (bridge == null) stopSelf(startId)
            return START_NOT_STICKY
        }
        val mode = intent?.getStringExtra("mode") ?: "sync"
        val token = intent?.getStringExtra("control")
        callControl = token
        val builder = notice(this, "connection", if (token == null) "" else "returnToCall")
            .setContentTitle("林语")
            .setContentText(if (token == null) "正在后台接收消息" else "通话中 · 点击返回通话")
            .setOnlyAlertOnce(true).setOngoing(true)
        if (token != null) {
            val end = Intent(this, MessageService::class.java)
                .setAction(END_CALL).setData(Uri.fromParts("linyu-call", token, null))
            val tap = PendingIntent.getService(this, CALL, end, PendingIntent.FLAG_IMMUTABLE)
            builder.addAction(Notification.Action.Builder(null, "挂断", tap).build())
        }
        val notice = builder.build()
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                var types = if (Build.VERSION.SDK_INT >= 34)
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING else 0
                if (mode == "audio" || mode == "video") types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                if (mode == "video" || mode == "camera") types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                startForeground(SYNC, notice, types)
            } else startForeground(SYNC, notice)
        } catch (e: SecurityException) {
            stopSelf()
            bridge?.invokeMethod("failed", null)
        }
        // A restarted JVM has no authenticated Dart session.
        return START_NOT_STICKY
    }
}
