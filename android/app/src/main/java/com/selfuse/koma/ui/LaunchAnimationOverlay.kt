package com.selfuse.koma.ui

import android.net.Uri
import android.view.ViewGroup
import android.widget.VideoView
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.viewinterop.AndroidView
import com.selfuse.koma.R
import kotlinx.coroutines.delay

/**
 * Full-bleed muted manga launch animation overlay mirroring iOS LaunchAnimationOverlayView.
 */
@Composable
fun LaunchAnimationOverlay(onFinished: () -> Unit) {
    val context = LocalContext.current
    var fadingOut by remember { mutableStateOf(false) }
    val alpha by animateFloatAsState(
        targetValue = if (fadingOut) 0f else 1f,
        animationSpec = tween(durationMillis = 320),
        finishedListener = { if (fadingOut) onFinished() },
        label = "launch_fade"
    )

    // Failsafe timeout so launch overlay never blocks the app
    LaunchedEffect(Unit) {
        delay(2500L)
        fadingOut = true
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .alpha(alpha)
            .background(Color(0xFFBBBBBC))
    ) {
        Image(
            painter = painterResource(id = R.drawable.launch_first_frame),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize()
        )
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                VideoView(ctx).apply {
                    layoutParams = ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                    val uri = Uri.parse("android.resource://${context.packageName}/${R.raw.launch_animation}")
                    setVideoURI(uri)
                    setOnPreparedListener { mp ->
                        mp.setVolume(0f, 0f)
                        mp.isLooping = false
                        start()
                    }
                    setOnCompletionListener { fadingOut = true }
                    setOnErrorListener { _, _, _ ->
                        fadingOut = true
                        true
                    }
                }
            }
        )
    }
}
