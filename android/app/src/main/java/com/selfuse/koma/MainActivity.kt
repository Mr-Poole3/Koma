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
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.zIndex
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.selfuse.koma.anime.AnimeDetailScreen
import com.selfuse.koma.anime.AnimeHomeScreen
import com.selfuse.koma.anime.AnimePlayerScreen
import com.selfuse.koma.anime.AnimeRulesScreen
import com.selfuse.koma.anime.AnimeSubject
import com.selfuse.koma.anime.PlaybackRequest
import com.selfuse.koma.core.AppUpdater
import com.selfuse.koma.library.LibraryMode
import com.selfuse.koma.library.UnifiedLibraryScreen
import com.selfuse.koma.manga.MangaHomeScreen
import com.selfuse.koma.ui.KomaTheme
import com.selfuse.koma.ui.LaunchAnimationOverlay
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File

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
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var selectedTab by rememberSaveable { mutableIntStateOf(0) }
    var showLaunchAnimation by rememberSaveable { mutableStateOf(true) }
    var isMangaFullScreen by remember { mutableStateOf(false) }
    var pendingMangaUrl by remember { mutableStateOf<String?>(null) }

    // Secondary overlay screens
    var detailSubject by remember { mutableStateOf<AnimeSubject?>(null) }
    var activePlayback by remember { mutableStateOf<PlaybackRequest?>(null) }
    var showRulesManager by remember { mutableStateOf(false) }

    // Domestic (Gitee) in-app auto-update state
    var pendingRelease by remember { mutableStateOf<AppUpdater.ReleaseInfo?>(null) }
    var isDownloadingUpdate by remember { mutableStateOf(false) }
    var downloadProgress by remember { mutableFloatStateOf(0f) }
    var updateErrorMsg by remember { mutableStateOf<String?>(null) }
    var downloadedApk by remember { mutableStateOf<File?>(null) }
    var needsInstallPermission by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        delay(2800L)
        val rel = AppUpdater.checkForUpdate()
        if (rel != null && !AppUpdater.isIgnored(context, rel.version)) {
            pendingRelease = rel
        }
    }

    val hideBottomBar = isMangaFullScreen || detailSubject != null || activePlayback != null || showRulesManager

    Box(modifier = Modifier.fillMaxSize()) {
        // Keep MangaHomeScreen permanently composed so switching tabs never destroys WebView state
        Box(modifier = Modifier.fillMaxSize()) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .zIndex(if (selectedTab == 0) 1f else 0f)
                    .graphicsLayer { alpha = if (selectedTab == 0) 1f else 0f }
            ) {
                MangaHomeScreen(
                    isTabVisible = selectedTab == 0,
                    pendingDeepLinkUrl = pendingMangaUrl,
                    onDeepLinkConsumed = { pendingMangaUrl = null },
                    onFullScreenChanged = { isMangaFullScreen = it }
                )
            }
            if (selectedTab == 1) {
                Box(modifier = Modifier.fillMaxSize().zIndex(2f)) {
                    AnimeHomeScreen(
                        onOpenDetail = { detailSubject = it },
                        onOpenRules = { showRulesManager = true }
                    )
                }
            } else if (selectedTab == 2) {
                Box(modifier = Modifier.fillMaxSize().zIndex(2f)) {
                    UnifiedLibraryScreen(
                        mode = LibraryMode.HISTORY,
                        onOpenMangaUrl = { url ->
                            pendingMangaUrl = url
                            selectedTab = 0
                        },
                        onOpenAnimeDetail = { detailSubject = it }
                    )
                }
            } else if (selectedTab == 3) {
                Box(modifier = Modifier.fillMaxSize().zIndex(2f)) {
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

        // In-App Auto-Update Dialog (Gitee domestic release)
        pendingRelease?.let { rel ->
            AlertDialog(
                onDismissRequest = {
                    if (!isDownloadingUpdate) {
                        pendingRelease = null
                        updateErrorMsg = null
                        needsInstallPermission = false
                    }
                },
                title = {
                    Text(
                        text = if (isDownloadingUpdate) "正在下载 v${rel.version}" else "发现 Koma 新版本 v${rel.version}",
                        fontWeight = FontWeight.Bold
                    )
                },
                text = {
                    Column {
                        Text(
                            text = "当前 v${BuildConfig.VERSION_NAME} → 最新 v${rel.version}",
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium
                        )
                        if (rel.notes.isNotBlank()) {
                            Spacer(modifier = Modifier.height(8.dp))
                            Text(text = rel.notes, fontSize = 13.sp)
                        }
                        if (isDownloadingUpdate) {
                            Spacer(modifier = Modifier.height(14.dp))
                            LinearProgressIndicator(
                                progress = { downloadProgress },
                                modifier = Modifier.fillMaxWidth()
                            )
                            Spacer(modifier = Modifier.height(6.dp))
                            Text(
                                text = "国内 Gitee 节点下载中… ${(downloadProgress * 100).toInt()}%",
                                fontSize = 12.sp
                            )
                        }
                        if (needsInstallPermission) {
                            Spacer(modifier = Modifier.height(10.dp))
                            Text(
                                text = "安装包已就绪，请先在系统设置中允许 Koma 安装未知来源应用，然后返回点击「立即安装」。",
                                fontSize = 12.sp,
                                color = Color(0xFFD97706)
                            )
                        }
                        updateErrorMsg?.let { err ->
                            Spacer(modifier = Modifier.height(10.dp))
                            Text(text = err, fontSize = 12.sp, color = Color(0xFFDC2626))
                        }
                    }
                },
                confirmButton = {
                    when {
                        isDownloadingUpdate -> Unit
                        downloadedApk != null -> {
                            TextButton(onClick = {
                                val file = downloadedApk ?: return@TextButton
                                if (AppUpdater.canInstallPackages(context)) {
                                    needsInstallPermission = false
                                    AppUpdater.installApk(context, file)
                                } else {
                                    needsInstallPermission = true
                                    AppUpdater.openInstallPermissionSettings(context)
                                }
                            }) {
                                Text(if (needsInstallPermission) "去授权 / 安装" else "立即安装")
                            }
                        }
                        else -> {
                            TextButton(onClick = {
                                updateErrorMsg = null
                                isDownloadingUpdate = true
                                downloadProgress = 0f
                                scope.launch {
                                    when (val out = AppUpdater.downloadApk(context, rel) { p -> downloadProgress = p }) {
                                        is AppUpdater.DownloadOutcome.ReadyToInstall -> {
                                            isDownloadingUpdate = false
                                            downloadedApk = out.apkFile
                                            if (AppUpdater.canInstallPackages(context)) {
                                                AppUpdater.installApk(context, out.apkFile)
                                            } else {
                                                needsInstallPermission = true
                                                AppUpdater.openInstallPermissionSettings(context)
                                            }
                                        }
                                        is AppUpdater.DownloadOutcome.NeedsBrowserFallback -> {
                                            isDownloadingUpdate = false
                                            updateErrorMsg = out.reason
                                        }
                                        is AppUpdater.DownloadOutcome.Failed -> {
                                            isDownloadingUpdate = false
                                            updateErrorMsg = out.message
                                        }
                                    }
                                }
                            }) {
                                Text("立即更新")
                            }
                        }
                    }
                },
                dismissButton = {
                    if (!isDownloadingUpdate) {
                        Row {
                            TextButton(onClick = {
                                AppUpdater.openInBrowser(context, rel.releasePageUrl)
                            }) {
                                Text("浏览器下载")
                            }
                            TextButton(onClick = {
                                AppUpdater.ignoreVersion(context, rel.version)
                                pendingRelease = null
                                updateErrorMsg = null
                                downloadedApk = null
                                needsInstallPermission = false
                            }) {
                                Text("忽略")
                            }
                            TextButton(onClick = {
                                pendingRelease = null
                                updateErrorMsg = null
                                downloadedApk = null
                                needsInstallPermission = false
                            }) {
                                Text("稍后")
                            }
                        }
                    }
                }
            )
        }

        // Cold-start muted launch animation
        if (showLaunchAnimation) {
            LaunchAnimationOverlay(onFinished = { showLaunchAnimation = false })
        }
    }
}
