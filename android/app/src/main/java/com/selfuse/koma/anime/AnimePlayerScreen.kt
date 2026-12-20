package com.selfuse.koma.anime

import android.app.Activity
import android.content.pm.ActivityInfo
import android.view.ViewGroup
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.delay
import okhttp3.OkHttpClient
import java.util.Locale
import java.util.concurrent.TimeUnit

private val PLAYBACK_SPEEDS = listOf(0.75f, 1.0f, 1.25f, 1.5f, 2.0f)

@OptIn(UnstableApi::class)
@Composable
fun AnimePlayerScreen(
    request: PlaybackRequest,
    onClose: () -> Unit
) {
    val context = LocalContext.current
    val activity = context as? Activity

    var currentEpisodeIdx by remember { mutableIntStateOf(request.episodeIndex) }
    val activeRoad = request.roads[request.roadIndex]
    val activeEpisode = activeRoad.episodes[currentEpisodeIdx]

    var statusText by remember { mutableStateOf("正在嗅探高清视频流…") }
    var isBuffering by remember { mutableStateOf(true) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var showControls by remember { mutableStateOf(true) }
    var isPlaying by remember { mutableStateOf(true) }
    var positionMs by remember { mutableLongStateOf(0L) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var speedIdx by remember { mutableIntStateOf(1) } // 1.0x

    val sniffer = remember { VideoSniffer(context.applicationContext) }
    var playerRef by remember { mutableStateOf<ExoPlayer?>(null) }

    fun saveProgressNow() {
        val p = playerRef ?: return
        val pos = p.currentPosition / 1000.0
        val dur = (p.duration.takeIf { it > 0 } ?: 0L) / 1000.0
        AnimeStorage.recordProgress(
            subject = request.subject,
            ruleName = request.rule.name,
            detailURL = request.detailUrl,
            roadIndex = request.roadIndex,
            episodeIndex = currentEpisodeIdx,
            episodeName = activeEpisode.name,
            positionSeconds = pos,
            durationSeconds = dur
        )
    }

    BackHandler {
        saveProgressNow()
        onClose()
    }

    // Enter fullscreen landscape + keep screen on while playing
    DisposableEffect(Unit) {
        val prevOrientation = activity?.requestedOrientation ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        activity?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val controller = activity?.window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        controller?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller?.hide(WindowInsetsCompat.Type.systemBars())

        onDispose {
            saveProgressNow()
            sniffer.cancel()
            playerRef?.release()
            playerRef = null
            controller?.show(WindowInsetsCompat.Type.systemBars())
            activity?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            activity?.requestedOrientation = prevOrientation
        }
    }

    // Sniff stream URL & configure Media3 ExoPlayer whenever episode changes
    LaunchedEffect(currentEpisodeIdx) {
        errorMessage = null
        isBuffering = true
        statusText = "正在解析 ${activeEpisode.name}…"
        playerRef?.stop()

        val result = sniffer.sniff(activeEpisode.url, request.rule)
        if (result == null) {
            isBuffering = false
            errorMessage = "未嗅探到可播放视频流，建议切换其他播放线路或播放源。"
            return@LaunchedEffect
        }

        statusText = "正在缓冲视频…"
        val okClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()
        val dataSourceFactory = OkHttpDataSource.Factory(okClient)
            .setDefaultRequestProperties(result.headers)

        val exo = playerRef ?: ExoPlayer.Builder(context)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSourceFactory))
            .build().also { newPlayer ->
                newPlayer.addListener(object : Player.Listener {
                    override fun onPlaybackStateChanged(state: Int) {
                        isBuffering = (state == Player.STATE_BUFFERING)
                        if (state == Player.STATE_ENDED && currentEpisodeIdx + 1 < activeRoad.episodes.size) {
                            saveProgressNow()
                            currentEpisodeIdx += 1
                        }
                    }

                    override fun onIsPlayingChanged(playing: Boolean) {
                        isPlaying = playing
                    }
                })
                playerRef = newPlayer
            }

        val mediaSource = DefaultMediaSourceFactory(dataSourceFactory)
            .createMediaSource(MediaItem.fromUri(result.url))
        exo.setMediaSource(mediaSource)
        exo.playbackParameters = PlaybackParameters(PLAYBACK_SPEEDS[speedIdx])
        exo.prepare()

        // Resume previous position if same episode
        val prev = AnimeStorage.historyItem(request.subject.id)
        if (prev != null && prev.episodeIndex == currentEpisodeIdx && prev.positionSeconds > 5.0) {
            exo.seekTo((prev.positionSeconds * 1000).toLong())
        }
        exo.playWhenReady = true
    }

    // Progress polling & periodic save
    LaunchedEffect(playerRef) {
        var tick = 0
        while (true) {
            val p = playerRef
            if (p != null) {
                positionMs = p.currentPosition.coerceAtLeast(0L)
                durationMs = p.duration.coerceAtLeast(0L)
                if (tick % 10 == 0 && positionMs > 0) saveProgressNow()
            }
            tick++
            delay(500L)
        }
    }

    // Auto-hide overlay controls
    LaunchedEffect(showControls, isPlaying) {
        if (showControls && isPlaying) {
            delay(4000L)
            showControls = false
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null
            ) { showControls = !showControls }
    ) {
        if (playerRef != null) {
            AndroidView(
                modifier = Modifier.fillMaxSize(),
                factory = { ctx ->
                    PlayerView(ctx).apply {
                        layoutParams = ViewGroup.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.MATCH_PARENT
                        )
                        useController = false
                        player = playerRef
                    }
                },
                update = { view ->
                    if (view.player !== playerRef) view.player = playerRef
                }
            )
        }

        if (isBuffering && errorMessage == null) {
            Column(
                modifier = Modifier.align(Alignment.Center),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                CircularProgressIndicator(color = Color.White, strokeWidth = 2.5.dp)
                Spacer(Modifier.height(10.dp))
                Text(statusText, color = Color.White.copy(alpha = 0.85f), fontSize = 13.sp)
            }
        }

        if (errorMessage != null) {
            Column(
                modifier = Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(errorMessage!!, color = Color.White, fontSize = 14.sp)
                Spacer(Modifier.height(14.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color.White)
                        .clickable { onClose() }
                        .padding(horizontal = 18.dp, vertical = 8.dp)
                ) {
                    Text("返回选源", color = Color.Black, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                }
            }
        }

        // Custom minimalist monochrome overlay controls
        AnimatedVisibility(
            visible = showControls,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.fillMaxSize()
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.35f))
                    .padding(horizontal = 20.dp, vertical = 14.dp)
            ) {
                // Top bar
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.TopCenter),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    IconButton(onClick = { saveProgressNow(); onClose() }) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "退出", tint = Color.White)
                    }
                    Text(
                        text = "${request.subject.displayTitle} · ${activeEpisode.name}",
                        color = Color.White,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    // Speed toggle
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(Color.White.copy(alpha = 0.18f))
                            .clickable {
                                speedIdx = (speedIdx + 1) % PLAYBACK_SPEEDS.size
                                playerRef?.playbackParameters = PlaybackParameters(PLAYBACK_SPEEDS[speedIdx])
                            }
                            .padding(horizontal = 10.dp, vertical = 5.dp)
                    ) {
                        Text(
                            text = "${PLAYBACK_SPEEDS[speedIdx]}x",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }

                // Center transport controls
                Row(
                    modifier = Modifier.align(Alignment.Center),
                    horizontalArrangement = Arrangement.spacedBy(28.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    IconButton(onClick = { playerRef?.seekTo((positionMs - 10_000L).coerceAtLeast(0L)) }) {
                        Icon(Icons.Default.Replay10, contentDescription = "快退10秒", tint = Color.White, modifier = Modifier.size(34.dp))
                    }
                    IconButton(
                        onClick = {
                            val p = playerRef ?: return@IconButton
                            if (p.isPlaying) p.pause() else p.play()
                        },
                        modifier = Modifier.size(56.dp)
                    ) {
                        Icon(
                            imageVector = if (isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow,
                            contentDescription = "播放/暂停",
                            tint = Color.White,
                            modifier = Modifier.size(44.dp)
                        )
                    }
                    IconButton(onClick = { playerRef?.seekTo(positionMs + 10_000L) }) {
                        Icon(Icons.Default.Forward10, contentDescription = "快进10秒", tint = Color.White, modifier = Modifier.size(34.dp))
                    }
                }

                // Bottom seekbar + Next episode
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.BottomCenter)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(formatTime(positionMs), color = Color.White, fontSize = 12.sp)
                        Slider(
                            value = if (durationMs > 0) positionMs.toFloat() / durationMs.toFloat() else 0f,
                            onValueChange = { frac ->
                                if (durationMs > 0) {
                                    val target = (frac * durationMs).toLong()
                                    positionMs = target
                                    playerRef?.seekTo(target)
                                }
                            },
                            colors = SliderDefaults.colors(
                                thumbColor = Color.White,
                                activeTrackColor = Color.White,
                                inactiveTrackColor = Color.White.copy(alpha = 0.3f)
                            ),
                            modifier = Modifier
                                .weight(1f)
                                .padding(horizontal = 10.dp)
                        )
                        Text(formatTime(durationMs), color = Color.White, fontSize = 12.sp)
                        if (currentEpisodeIdx + 1 < activeRoad.episodes.size) {
                            Spacer(Modifier.width(8.dp))
                            IconButton(onClick = {
                                saveProgressNow()
                                currentEpisodeIdx += 1
                            }) {
                                Icon(Icons.Default.SkipNext, contentDescription = "下一集", tint = Color.White)
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun formatTime(ms: Long): String {
    val totalSec = (ms / 1000L).coerceAtLeast(0L)
    val min = totalSec / 60L
    val sec = totalSec % 60L
    return String.format(Locale.US, "%02d:%02d", min, sec)
}
