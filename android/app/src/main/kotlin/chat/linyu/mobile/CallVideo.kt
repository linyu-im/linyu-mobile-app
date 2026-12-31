package chat.linyu.mobile

import android.content.Context
import android.graphics.SurfaceTexture
import android.view.TextureView
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.utils.EglUtils
import org.webrtc.EglBase
import org.webrtc.EglRenderer
import org.webrtc.GlRectDrawer
import org.webrtc.VideoTrack

/** Attach a second video sink to an existing track. Never open another camera. */
internal class CallVideo(context: Context, private val track: VideoTrack, mirror: Boolean) :
    TextureView(context), TextureView.SurfaceTextureListener {
    private var renderer: EglRenderer? = null

    init {
        surfaceTextureListener = this
        scaleX = if (mirror) -1f else 1f
    }

    override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
        val sink = EglRenderer("LinyuCallWindow")
        renderer = sink
        try {
            sink.init(EglUtils.getRootEglBaseContext(), EglBase.CONFIG_PLAIN, GlRectDrawer())
            sink.createEglSurface(surface)
            sink.setLayoutAspectRatio(width.toFloat() / height.coerceAtLeast(1))
            sink.setFpsReduction(20f)
            track.addSink(sink)
        } catch (_: RuntimeException) {
            // The remote participant can leave before the surface is ready.
            release()
            visibility = GONE
        }
    }

    override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
        renderer?.setLayoutAspectRatio(width.toFloat() / height.coerceAtLeast(1))
    }

    override fun onSurfaceTextureUpdated(surface: SurfaceTexture) = Unit

    override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean {
        release()
        return true
    }

    private fun release() {
        val sink = renderer ?: return
        renderer = null
        runCatching { track.removeSink(sink) }
        sink.release()
    }

    companion object {
        fun find(id: String?): VideoTrack? = id?.let {
            runCatching {
                FlutterWebRTCPlugin.sharedSingleton?.getTrackForId(it, null) as? VideoTrack
            }.getOrNull()
        }
    }
}
