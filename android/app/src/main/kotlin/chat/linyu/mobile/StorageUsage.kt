package chat.linyu.mobile

import android.app.usage.StorageStatsManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

internal object StorageUsage {
    fun bind(context: Context, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "chat.linyu.mobile/storage")
            .setMethodCallHandler { call, result ->
                if (call.method != "usage") {
                    result.notImplemented()
                } else {
                    val main = Handler(Looper.getMainLooper())
                    Thread({
                        try {
                            val disk = StatFs(context.filesDir.absolutePath)
                            val (app, data) = usage(context)
                            val bytes = mapOf("total" to disk.totalBytes, "free" to disk.availableBytes,
                                "resources" to app, "data" to data)
                            main.post { result.success(bytes) }
                        } catch (_: Exception) {
                            main.post { result.error("storage", "Cannot measure app storage", null) }
                        }
                    }, "linyu-storage").start()
                }
            }
    }

    private fun usage(context: Context): Pair<Long, Long> {
        if (Build.VERSION.SDK_INT >= 26) {
            try {
                val manager = context.getSystemService(StorageStatsManager::class.java)
                // Self only. Data already includes cache bytes.
                val stats = manager.queryStatsForUid(context.applicationInfo.storageUuid,
                    android.os.Process.myUid())
                if (stats.appBytes > 0) return stats.appBytes to stats.dataBytes
            } catch (_: Exception) {
                // Older/vendor systems may not provide storage stats.
            }
        }
        val info = context.applicationInfo
        val app = File(info.sourceDir).length() + info.splitSourceDirs.orEmpty().sumOf { File(it).length() }
        val root = File(info.dataDir).canonicalFile
        val data = root.walkTopDown()
            .onEnter { it.canonicalFile == it }
            .filter { it.isFile && it.canonicalFile == it }
            .sumOf { it.length() }
        return app to data
    }
}
