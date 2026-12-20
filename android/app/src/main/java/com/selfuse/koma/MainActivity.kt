package com.selfuse.koma

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.SmartDisplay
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.selfuse.koma.anime.AnimeDetailScreen
import com.selfuse.koma.anime.AnimeHomeScreen
import com.selfuse.koma.anime.AnimePlayerScreen
import com.selfuse.koma.anime.AnimeRulesScreen
import com.selfuse.koma.anime.AnimeSubject
import com.selfuse.koma.anime.PlaybackRequest
import com.selfuse.koma.library.LibraryMode
import com.selfuse.koma.library.UnifiedLibraryScreen
import com.selfuse.koma.manga.MangaHomeScreen
import com.selfuse.koma.ui.KomaTheme
import com.selfuse.koma.ui.LaunchAnimationOverlay

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            KomaTheme {
                KomaRootApp()
            }
        }
    }
}

private data class NavTabItem(
    val title: String,
    val icon: ImageVector
)

private val NAV_TABS = listOf(
    NavTabItem("漫画", Icons.AutoMirrored.Filled.MenuBook),
    NavTabItem("动漫", Icons.Default.SmartDisplay),
    NavTabItem("历史", Icons.Default.History),
    NavTabItem("收藏", Icons.Default.Bookmark)
)

@Composable
private fun KomaRootApp() {
    var selectedTab by remember { mutableIntStateOf(0) }
    var showLaunchAnimation by remember { mutableStateOf(true) }
    var isMangaFullScreen by remember { mutableStateOf(false) }
    var pendingMangaUrl by remember { mutableStateOf<String?>(null) }

    // Secondary overlay screens
    var detailSubject by remember { mutableStateOf<AnimeSubject?>(null) }
    var activePlayback by remember { mutableStateOf<PlaybackRequest?>(null) }
    var showRulesManager by remember { mutableStateOf(false) }

    val hideBottomBar = isMangaFullScreen || detailSubject != null || activePlayback != null || showRulesManager

    Box(modifier = Modifier.fillMaxSize()) {
        // Keep MangaHomeScreen alive when switching tabs so WebView scroll & state persist
        Box(modifier = Modifier.fillMaxSize()) {
            if (selectedTab == 0) {
                MangaHomeScreen(
                    pendingDeepLinkUrl = pendingMangaUrl,
                    onDeepLinkConsumed = { pendingMangaUrl = null },
                    onFullScreenChanged = { isMangaFullScreen = it }
                )
            } else if (selectedTab == 1) {
                AnimeHomeScreen(
                    onOpenDetail = { detailSubject = it },
                    onOpenRules = { showRulesManager = true }
                )
            } else if (selectedTab == 2) {
                UnifiedLibraryScreen(
                    mode = LibraryMode.HISTORY,
                    onOpenMangaUrl = { url ->
                        pendingMangaUrl = url
                        selectedTab = 0
                    },
                    onOpenAnimeDetail = { detailSubject = it }
                )
            } else {
                UnifiedLibraryScreen(
                    mode = LibraryMode.FAVORITES,
                    onOpenMangaUrl = { url ->
                        pendingMangaUrl = url
                        selectedTab = 0
                    },
                    onOpenAnimeDetail = { detailSubject = it }
                )
            }
        }

        // Floating Translucent Glass Pill Bottom Tab Bar
        if (!hideBottomBar) {
            val isDarkSurface = isSystemInDarkTheme() || selectedTab >= 2
            val barBg = if (isDarkSurface) Color(0xE01C1C1F) else Color(0xEBFFFFFF)
            val borderCol = if (isDarkSurface) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.08f)
            val activePillBg = if (isDarkSurface) Color.White.copy(alpha = 0.18f) else Color.Black.copy(alpha = 0.08f)
            val activeFg = if (isDarkSurface) Color.White else Color(0xFF111111)
            val inactiveFg = if (isDarkSurface) Color.White.copy(alpha = 0.58f) else Color(0xFF66666B)

            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(horizontal = 20.dp, vertical = 12.dp)
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(62.dp)
                        .shadow(14.dp, RoundedCornerShape(31.dp), ambientColor = Color.Black.copy(alpha = 0.25f))
                        .clip(RoundedCornerShape(31.dp))
                        .background(barBg)
                        .border(1.dp, borderCol, RoundedCornerShape(31.dp))
                        .padding(horizontal = 6.dp, vertical = 5.dp),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    NAV_TABS.forEachIndexed { idx, tab ->
                        val selected = selectedTab == idx
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxSize()
                                .clip(RoundedCornerShape(26.dp))
                                .background(if (selected) activePillBg else Color.Transparent)
                                .clickable { selectedTab = idx },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            Icon(
                                imageVector = tab.icon,
                                contentDescription = tab.title,
                                tint = if (selected) activeFg else inactiveFg,
                                modifier = Modifier.size(22.dp)
                            )
                            Text(
                                text = tab.title,
                                color = if (selected) activeFg else inactiveFg,
                                fontSize = 11.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                            )
                        }
                    }
                }
            }
        }

        // Secondary overlays: Rules Manager -> Anime Detail -> Fullscreen Media3 Player
        if (showRulesManager) {
            AnimeRulesScreen(onBack = { showRulesManager = false })
        }

        detailSubject?.let { subject ->
            AnimeDetailScreen(
                initialSubject = subject,
                onBack = { detailSubject = null },
                onPlay = { req -> activePlayback = req }
            )
        }

        activePlayback?.let { req ->
            AnimePlayerScreen(
                request = req,
                onClose = { activePlayback = null }
            )
        }

        // Cold-start muted launch animation
        if (showLaunchAnimation) {
            LaunchAnimationOverlay(onFinished = { showLaunchAnimation = false })
        }
    }
}
