package com.seeder.seeder_player

import android.content.Context
import android.graphics.Color
import android.graphics.SurfaceTexture
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MergingMediaSource
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class SeederVideoViewFactory(
    private val messenger: BinaryMessenger
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val map = args as? Map<*, *>
        val initialCoverCrop = (map?.get("coverCrop") as? Boolean) ?: false
        return SeederVideoPlatformView(context, messenger, viewId, initialCoverCrop)
    }
}

@OptIn(UnstableApi::class)
class SeederVideoPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    initialCoverCrop: Boolean = false
) : PlatformView, MethodChannel.MethodCallHandler {

    companion object {
        private const val TAG = "SeederVideo"
    }

    private data class CandidateSource(val videoUrl: String, val audioUrl: String?)

    private val channel = MethodChannel(messenger, "com.seeder.seeder_player/native_video_$viewId")
    private val container = FrameLayout(context).apply {
        setBackgroundColor(Color.BLACK)
        clipChildren = true
        clipToPadding = true
        layoutParams = ViewGroup.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT
        )
    }
    private val textureView = TextureView(context).apply {
        layoutParams = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.MATCH_PARENT,
            Gravity.CENTER
        )
    }

    // Use ExoPlayer's native HTTP stack without spoofing desktop/Chrome UA so CDN tokens match Android clients
    private val httpFactory = DefaultHttpDataSource.Factory()
        .setAllowCrossProtocolRedirects(true)
        .setConnectTimeoutMs(10_000)
        .setReadTimeoutMs(12_000)

    private val player: ExoPlayer = ExoPlayer.Builder(context).build().apply {
        setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                .build(),
            false
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var videoWidth = 16
    private var videoHeight = 9
    private var coverCrop = initialCoverCrop
    private var isDisposed = false
    private var lastPreparedDuration = -1L

    private var candidateList: List<CandidateSource> = emptyList()
    private var candidateIndex = 0
    private var currentMuted = false
    private var currentStartMs = 0L
    private var currentAutoplay = true

    private val progressRunnable = object : Runnable {
        override fun run() {
            if (isDisposed) return
            val dur = player.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: 0L
            val pos = player.currentPosition.coerceAtLeast(0L)
            val buf = player.bufferedPosition.coerceAtLeast(0L)
            channel.invokeMethod(
                "onProgress",
                mapOf(
                    "positionMs" to pos,
                    "durationMs" to dur,
                    "bufferedMs" to buf,
                    "isPlaying" to player.isPlaying
                )
            )
            mainHandler.postDelayed(this, 350L)
        }
    }

    init {
        container.addView(textureView)
        container.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ ->
            applyAspectFit()
        }
        textureView.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(surface: SurfaceTexture, width: Int, height: Int) {
                if (!isDisposed) {
                    player.setVideoTextureView(textureView)
                    applyAspectFit()
                }
            }

            override fun onSurfaceTextureSizeChanged(surface: SurfaceTexture, width: Int, height: Int) {
                applyAspectFit()
            }

            override fun onSurfaceTextureDestroyed(surface: SurfaceTexture): Boolean = true
            override fun onSurfaceTextureUpdated(surface: SurfaceTexture) {}
        }

        player.setVideoTextureView(textureView)
        player.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(size: VideoSize) {
                if (size.width > 0 && size.height > 0) {
                    videoWidth = size.width
                    videoHeight = size.height
                    applyAspectFit()
                }
            }

            override fun onRenderedFirstFrame() {
                if (isDisposed) return
                Log.d(TAG, "onRenderedFirstFrame ${videoWidth}x$videoHeight")
                notifyPreparedIfNeeded()
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                if (isDisposed) return
                when (playbackState) {
                    Player.STATE_BUFFERING -> {
                        channel.invokeMethod("onBuffering", true)
                    }
                    Player.STATE_READY -> {
                        channel.invokeMethod("onBuffering", false)
                        Log.d(TAG, "STATE_READY duration=${player.duration}")
                        notifyPreparedIfNeeded()
                    }
                    Player.STATE_ENDED -> {
                        channel.invokeMethod("onBuffering", false)
                        channel.invokeMethod("onEnded", true)
                    }
                    Player.STATE_IDLE -> {
                        channel.invokeMethod("onBuffering", false)
                    }
                }
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (!isDisposed) {
                    channel.invokeMethod("onIsPlayingChanged", isPlaying)
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                if (isDisposed) return
                Log.w(TAG, "onPlayerError idx=$candidateIndex/${candidateList.size} msg=${error.message}")
                if (candidateIndex + 1 < candidateList.size) {
                    candidateIndex += 1
                    startCurrentCandidate()
                    return
                }
                channel.invokeMethod("onBuffering", false)
                channel.invokeMethod("onError", error.message ?: "Playback error")
            }
        })

        channel.setMethodCallHandler(this)
        mainHandler.post(progressRunnable)
    }

    private fun notifyPreparedIfNeeded() {
        val dur = player.duration.takeIf { it != C.TIME_UNSET && it > 0 } ?: 0L
        if (dur != lastPreparedDuration || lastPreparedDuration < 0L) {
            lastPreparedDuration = dur
            channel.invokeMethod("onBuffering", false)
            channel.invokeMethod(
                "onPrepared",
                mapOf(
                    "durationMs" to dur,
                    "width" to videoWidth,
                    "height" to videoHeight
                )
            )
        }
    }

    private fun startCurrentCandidate() {
        if (isDisposed || candidateIndex >= candidateList.size) return
        val item = candidateList[candidateIndex]
        Log.d(TAG, "Loading candidate $candidateIndex/${candidateList.size} hasAudio=${!item.audioUrl.isNullOrEmpty()}")

        lastPreparedDuration = -1L
        val sourceFactory = DefaultMediaSourceFactory(httpFactory)
        if (!item.audioUrl.isNullOrEmpty() && item.audioUrl != item.videoUrl) {
            val vSource = sourceFactory.createMediaSource(MediaItem.fromUri(item.videoUrl))
            val aSource = sourceFactory.createMediaSource(MediaItem.fromUri(item.audioUrl))
            player.setMediaSource(MergingMediaSource(vSource, aSource))
        } else {
            player.setMediaSource(sourceFactory.createMediaSource(MediaItem.fromUri(item.videoUrl)))
        }

        player.volume = if (currentMuted) 0f else 1f
        if (currentStartMs > 0L) {
            player.seekTo(currentStartMs)
        }
        player.prepare()
        player.playWhenReady = currentAutoplay
    }

    private fun applyAspectFit() {
        val cw = container.width
        val ch = container.height
        if (cw <= 0 || ch <= 0 || videoWidth <= 0 || videoHeight <= 0) return

        val containerRatio = cw.toFloat() / ch.toFloat()
        val videoRatio = videoWidth.toFloat() / videoHeight.toFloat()

        val targetW: Int
        val targetH: Int
        if (coverCrop) {
            if (videoRatio > containerRatio) {
                targetH = ch
                targetW = (ch * videoRatio).toInt().coerceAtLeast(1)
            } else {
                targetW = cw
                targetH = (cw / videoRatio).toInt().coerceAtLeast(1)
            }
        } else {
            if (videoRatio > containerRatio) {
                targetW = cw
                targetH = (cw / videoRatio).toInt().coerceAtLeast(1)
            } else {
                targetH = ch
                targetW = (ch * videoRatio).toInt().coerceAtLeast(1)
            }
        }

        val lp = textureView.layoutParams as? FrameLayout.LayoutParams ?: return
        if (lp.width != targetW || lp.height != targetH) {
            lp.width = targetW
            lp.height = targetH
            lp.gravity = Gravity.CENTER
            textureView.layoutParams = lp
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (isDisposed) {
            result.success(false)
            return
        }
        when (call.method) {
            "load", "loadCandidates" -> {
                currentMuted = call.argument<Boolean>("muted") ?: false
                currentStartMs = (call.argument<Number>("startMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                currentAutoplay = call.argument<Boolean>("autoplay") ?: true
                val nextCoverCrop = call.argument<Boolean>("coverCrop")
                if (nextCoverCrop != null && nextCoverCrop != coverCrop) {
                    coverCrop = nextCoverCrop
                    mainHandler.post { applyAspectFit() }
                }

                val rawCandidates = call.argument<List<*>>("candidates")
                val parsed = mutableListOf<CandidateSource>()
                if (rawCandidates != null) {
                    for (entry in rawCandidates) {
                        val map = entry as? Map<*, *> ?: continue
                        val vUrl = map["videoUrl"]?.toString()?.trim() ?: ""
                        val aUrl = map["audioUrl"]?.toString()?.trim()
                        if (vUrl.isNotEmpty()) {
                            parsed.add(CandidateSource(vUrl, aUrl))
                        }
                    }
                } else {
                    val vUrl = call.argument<String>("videoUrl")?.trim() ?: ""
                    val aUrl = call.argument<String>("audioUrl")?.trim()
                    if (vUrl.isNotEmpty()) {
                        parsed.add(CandidateSource(vUrl, aUrl))
                    }
                }

                if (parsed.isEmpty()) {
                    result.error("INVALID_URL", "Video URL is empty", null)
                    return
                }

                candidateList = parsed
                candidateIndex = 0
                startCurrentCandidate()
                result.success(true)
            }
            "play" -> {
                player.playWhenReady = true
                player.play()
                result.success(true)
            }
            "pause" -> {
                player.playWhenReady = false
                player.pause()
                result.success(true)
            }
            "seekTo" -> {
                val posMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                currentStartMs = posMs
                player.seekTo(posMs)
                result.success(true)
            }
            "setMuted" -> {
                currentMuted = call.argument<Boolean>("muted") ?: false
                player.volume = if (currentMuted) 0f else 1f
                result.success(true)
            }
            "setSpeed" -> {
                val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f).coerceIn(0.5f, 2.5f)
                player.playbackParameters = PlaybackParameters(speed)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        isDisposed = true
        mainHandler.removeCallbacks(progressRunnable)
        channel.setMethodCallHandler(null)
        try {
            player.stop()
            player.clearVideoTextureView(textureView)
            player.release()
        } catch (_: Exception) {}
    }
}
