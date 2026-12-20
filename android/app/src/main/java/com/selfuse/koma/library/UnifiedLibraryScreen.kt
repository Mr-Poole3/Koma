package com.selfuse.koma.library

import androidx.compose.animation.Crossfade
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.selfuse.koma.anime.AnimeHistoryItem
import com.selfuse.koma.anime.AnimeStorage
import com.selfuse.koma.anime.AnimeSubject
import com.selfuse.koma.core.KVStore
import com.selfuse.koma.core.LocalArchive
import com.selfuse.koma.core.MangaArchiveEntry
import com.selfuse.koma.manga.HostResolver
import java.util.Locale
import kotlin.math.absoluteValue

enum class LibraryMode { HISTORY, FAVORITES }

private data class ShowcaseCardModel(
    val id: String,
    val title: String,
    val subtitle: String,
    val coverUrl: String,
    val badgeText: String,
    val scoreText: String,
    val progressTitle: String,
    val progressSub: String,
    val isFavorited: Boolean,
    val mangaEntry: MangaArchiveEntry? = null,
    val animeSubject: AnimeSubject? = null,
    val animeHistory: AnimeHistoryItem? = null
)

/**
 * Unified 3D Curved Cover Flow screen for both History and Favorites tabs,
 * mirroring iOS UnifiedLibraryViewController.
 */
@Composable
fun UnifiedLibraryScreen(
    mode: LibraryMode,
    onOpenMangaUrl: (String) -> Unit,
    onOpenAnimeDetail: (AnimeSubject) -> Unit
) {
    val libraryVersion by KVStore.shared.libraryVersion.collectAsState()
    var mediaTab by remember { mutableIntStateOf(0) } // 0 = 漫画, 1 = 动漫

    val cards: List<ShowcaseCardModel> = remember(libraryVersion, mode, mediaTab) {
        if (mediaTab == 0) {
            val entries = if (mode == LibraryMode.FAVORITES) LocalArchive.shelfEntries() else LocalArchive.historyEntries()
            entries.map { e ->
                ShowcaseCardModel(
                    id = "m_${e.slug}",
                    title = e.resolvedTitle,
                    subtitle = e.slug,
                    coverUrl = e.resolvedCoverUrl,
                    badgeText = "漫画",
                    scoreText = "",
                    progressTitle = "上次看到：第 ${e.slot + 1} 话",
                    progressSub = "点击继续阅读",
                    isFavorited = LocalArchive.isInShelf(e.slug),
                    mangaEntry = e
                )
            }
        } else {
            if (mode == LibraryMode.FAVORITES) {
                AnimeStorage.favorites().map { fav ->
                    val hist = AnimeStorage.historyItem(fav.subject.id)
                    val pct = if (hist != null && hist.durationSeconds > 1) {
                        ((hist.positionSeconds / hist.durationSeconds) * 100).toInt().coerceIn(0, 100)
                    } else 0
                    ShowcaseCardModel(
                        id = "af_${fav.subject.id}",
                        title = fav.subject.displayTitle,
                        subtitle = fav.subject.name,
                        coverUrl = fav.subject.acceleratedCoverUrl,
                        badgeText = "连载中",
                        scoreText = if (fav.subject.score > 0) "Bangumi 评分 ${String.format(Locale.US, "%.1f", fav.subject.score)}" else "",
                        progressTitle = if (hist != null) "上次看到：${hist.episodeName} · 已看 $pct%" else "尚未开始观看",
                        progressSub = if (hist != null) "播放源：${hist.ruleName}" else "点击进入选源播放",
                        isFavorited = true,
                        animeSubject = fav.subject,
                        animeHistory = hist
                    )
                }
            } else {
                AnimeStorage.history().map { hist ->
                    val pct = if (hist.durationSeconds > 1) {
                        ((hist.positionSeconds / hist.durationSeconds) * 100).toInt().coerceIn(0, 100)
                    } else 0
                    ShowcaseCardModel(
                        id = "ah_${hist.subject.id}",
                        title = hist.subject.displayTitle,
                        subtitle = hist.subject.name,
                        coverUrl = hist.subject.acceleratedCoverUrl,
                        badgeText = "追番记录",
                        scoreText = if (hist.subject.score > 0) "Bangumi 评分 ${String.format(Locale.US, "%.1f", hist.subject.score)}" else "",
                        progressTitle = "上次看到：${hist.episodeName} · 已看 $pct%",
                        progressSub = "播放源：${hist.ruleName}",
                        isFavorited = AnimeStorage.isFavorite(hist.subject.id),
                        animeSubject = hist.subject,
                        animeHistory = hist
                    )
                }
            }
        }
    }

    val pagerState = rememberPagerState(initialPage = 0, pageCount = { cards.size.coerceAtLeast(1) })
    val activeCard = cards.getOrNull(pagerState.currentPage)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF141416))
    ) {
        // Dynamic blurred atmospheric cover background
        Crossfade(targetState = activeCard?.coverUrl.orEmpty(), label = "bg_cover") { coverUrl ->
            if (coverUrl.isNotBlank()) {
                AsyncImage(
                    model = coverUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier
                        .fillMaxSize()
                        .blur(38.dp)
                )
            }
        }
        // Dark atmospheric vignette scrim
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        colors = listOf(
                            Color.Black.copy(alpha = 0.42f),
                            Color.Black.copy(alpha = 0.28f),
                            Color.Black.copy(alpha = 0.72f),
                            Color.Black.copy(alpha = 0.88f)
                        )
                    )
                )
        )

        Column(
            modifier = Modifier
                .fillMaxSize()
                .statusBarsPadding()
                .padding(bottom = 100.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.height(10.dp))

            // Top floating glass 漫画 | 动漫 switcher
            Row(
                modifier = Modifier
                    .width(210.dp)
                    .height(38.dp)
                    .clip(RoundedCornerShape(19.dp))
                    .background(Color.White.copy(alpha = 0.14f))
                    .border(1.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(19.dp))
                    .padding(3.dp)
            ) {
                listOf("漫画", "动漫").forEachIndexed { idx, label ->
                    val selected = mediaTab == idx
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxSize()
                            .clip(RoundedCornerShape(16.dp))
                            .background(if (selected) Color.White.copy(alpha = 0.28f) else Color.Transparent)
                            .clickable { mediaTab = idx },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = label,
                            color = if (selected) Color.White else Color.White.copy(alpha = 0.65f),
                            fontSize = 13.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                        )
                    }
                }
            }

            if (cards.isEmpty()) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = 32.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = if (mode == LibraryMode.FAVORITES) "暂无收藏作品" else "暂无观看历史",
                            color = Color.White,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = if (mediaTab == 0) "去「漫画」页阅读或收藏后会自动同步到这里" else "去「动漫」页追番或观看后会自动同步到这里",
                            color = Color.White.copy(alpha = 0.65f),
                            fontSize = 13.sp,
                            textAlign = TextAlign.Center
                        )
                    }
                }
            } else {
                Spacer(Modifier.weight(0.35f))

                // 3D Curved Cover Flow Pager
                HorizontalPager(
                    state = pagerState,
                    contentPadding = PaddingValues(horizontal = 76.dp),
                    pageSpacing = 14.dp,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(330.dp)
                ) { page ->
                    val item = cards[page]
                    val pageOffset = ((pagerState.currentPage - page) + pagerState.currentPageOffsetFraction)
                    val absOffset = pageOffset.absoluteValue.coerceIn(0f, 1f)
                    val scale = 1f - absOffset * 0.14f
                    val alpha = 1f - absOffset * 0.45f
                    val rotY = pageOffset.coerceIn(-1f, 1f) * 14f

                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .graphicsLayer {
                                scaleX = scale
                                scaleY = scale
                                this.alpha = alpha
                                rotationY = rotY
                                cameraDistance = 14f * density
                            }
                            .clip(RoundedCornerShape(18.dp))
                            .background(Color.White.copy(alpha = 0.08f))
                            .border(1.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(18.dp))
                            .clickable {
                                if (item.mangaEntry != null) {
                                    onOpenMangaUrl(HostResolver.pageUrl("/baozimhapp/comic/${item.mangaEntry.slug}"))
                                } else if (item.animeSubject != null) {
                                    onOpenAnimeDetail(item.animeSubject)
                                }
                            }
                    ) {
                        if (item.coverUrl.isNotBlank()) {
                            AsyncImage(
                                model = item.coverUrl,
                                contentDescription = item.title,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxSize()
                            )
                        } else {
                            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                Text(item.title, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, modifier = Modifier.padding(16.dp))
                            }
                        }
                    }
                }

                Spacer(Modifier.height(22.dp))

                // Active Item Details & Glass Action Controls
                if (activeCard != null) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 24.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Text(
                            text = activeCard.title,
                            color = Color.White,
                            fontSize = 20.sp,
                            fontWeight = FontWeight.ExtraBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        if (activeCard.subtitle.isNotBlank() && activeCard.subtitle != activeCard.title) {
                            Spacer(Modifier.height(3.dp))
                            Text(
                                text = activeCard.subtitle,
                                color = Color.White.copy(alpha = 0.65f),
                                fontSize = 12.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Spacer(Modifier.height(8.dp))
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(Color(0xFF0EA5E9).copy(alpha = 0.28f))
                                    .padding(horizontal = 8.dp, vertical = 2.dp)
                            ) {
                                Text(activeCard.badgeText, color = Color(0xFFBAE6FD), fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                            }
                            if (activeCard.scoreText.isNotBlank()) {
                                Text(activeCard.scoreText, color = Color.White.copy(alpha = 0.8f), fontSize = 12.sp)
                            }
                        }

                        Spacer(Modifier.height(16.dp))

                        // Two Frosted Glass Action Buttons
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(44.dp)
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(Color.White.copy(alpha = 0.14f))
                                    .border(1.dp, Color.White.copy(alpha = 0.2f), RoundedCornerShape(12.dp))
                                    .clickable {
                                        if (activeCard.mangaEntry != null) {
                                            onOpenMangaUrl(HostResolver.pageUrl("/baozimhapp/comic/${activeCard.mangaEntry.slug}"))
                                        } else if (activeCard.animeSubject != null) {
                                            onOpenAnimeDetail(activeCard.animeSubject)
                                        }
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = if (mediaTab == 0) "漫画详情" else "番剧详情",
                                    color = Color.White,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }

                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(44.dp)
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(Color.White.copy(alpha = 0.14f))
                                    .border(1.dp, Color.White.copy(alpha = 0.2f), RoundedCornerShape(12.dp))
                                    .clickable {
                                        if (activeCard.mangaEntry != null) {
                                            if (activeCard.isFavorited) {
                                                LocalArchive.removeShelf(activeCard.mangaEntry.slug)
                                            } else {
                                                LocalArchive.addShelf(activeCard.mangaEntry.slug, activeCard.mangaEntry.slot)
                                            }
                                        } else if (activeCard.animeSubject != null) {
                                            AnimeStorage.toggleFavorite(activeCard.animeSubject)
                                        }
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = if (activeCard.isFavorited) "移出收藏" else "加入收藏",
                                    color = Color.White,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }

                        Spacer(Modifier.height(10.dp))

                        // Resume Progress Bar Card
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(Color.White.copy(alpha = 0.12f))
                                .border(1.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(12.dp))
                                .clickable {
                                    if (activeCard.mangaEntry != null) {
                                        val m = activeCard.mangaEntry
                                        onOpenMangaUrl(HostResolver.pageUrl("/baozimhapp/comic/chapter/${m.slug}/0_${m.slot}.html"))
                                    } else if (activeCard.animeSubject != null) {
                                        onOpenAnimeDetail(activeCard.animeSubject)
                                    }
                                }
                                .padding(horizontal = 14.dp, vertical = 11.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = activeCard.progressTitle,
                                    color = Color.White,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    text = activeCard.progressSub,
                                    color = Color.White.copy(alpha = 0.6f),
                                    fontSize = 11.sp
                                )
                            }
                            Icon(
                                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                                contentDescription = null,
                                tint = Color.White.copy(alpha = 0.7f)
                            )
                        }
                    }
                }

                Spacer(Modifier.weight(0.65f))
            }
        }
    }
}
