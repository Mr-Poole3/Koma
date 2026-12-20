package com.selfuse.koma.anime

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.launch
import java.util.Locale

data class PlaybackRequest(
    val subject: AnimeSubject,
    val rule: AnimeRule,
    val detailUrl: String,
    val roads: List<AnimeRoad>,
    val roadIndex: Int,
    val episodeIndex: Int
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AnimeDetailScreen(
    initialSubject: AnimeSubject,
    onBack: () -> Unit,
    onPlay: (PlaybackRequest) -> Unit
) {
    BackHandler { onBack() }

    val scope = rememberCoroutineScope()
    var subject by remember { mutableStateOf(initialSubject) }
    var isFav by remember { mutableStateOf(AnimeStorage.isFavorite(initialSubject.id)) }
    val historyItem = remember(initialSubject.id) { AnimeStorage.historyItem(initialSubject.id) }

    var isSearchingSources by remember { mutableStateOf(true) }
    var sourceMatches by remember { mutableStateOf<List<AnimeSourceMatch>>(emptyList()) }
    var selectedMatchIdx by remember { mutableIntStateOf(0) }
    var roads by remember { mutableStateOf<List<AnimeRoad>>(emptyList()) }
    var selectedRoadIdx by remember { mutableIntStateOf(0) }
    var isLoadingRoads by remember { mutableStateOf(false) }

    fun loadRoadsForMatch(match: AnimeSourceMatch) {
        val rule = AnimeRuleStore.ruleNamed(match.ruleName) ?: return
        scope.launch {
            isLoadingRoads = true
            val fetched = AnimeRuleEngine.fetchRoads(rule, match.detailURL)
            roads = fetched
            selectedRoadIdx = if (historyItem != null && historyItem.ruleName.equals(match.ruleName, true)) {
                historyItem.roadIndex.coerceIn(0, (fetched.size - 1).coerceAtLeast(0))
            } else {
                0
            }
            isLoadingRoads = false
        }
    }

    LaunchedEffect(initialSubject.id) {
        // Fetch rich Bangumi detail in parallel
        launch {
            BangumiService.fetchDetail(initialSubject.id)?.let { detailed ->
                subject = detailed
            }
        }
        // Bootstrap rules & search all enabled sources
        isSearchingSources = true
        AnimeRuleStore.bootstrapIfNeeded()
        val keywords = initialSubject.searchKeywords
        val collected = mutableListOf<AnimeSourceMatch>()
        for (kw in keywords) {
            val map = AnimeRuleEngine.searchAllEnabled(kw)
            map.values.forEach { collected.addAll(it) }
            if (collected.isNotEmpty()) break
        }
        // Prioritize history rule match first
        val sorted = collected.sortedByDescending { m ->
            val histBoost = if (historyItem?.ruleName?.equals(m.ruleName, true) == true) 10 else 0
            val exactBoost = if (m.title.contains(initialSubject.displayTitle, true)) 5 else 0
            histBoost + exactBoost
        }
        sourceMatches = sorted
        isSearchingSources = false
        if (sorted.isNotEmpty()) {
            selectedMatchIdx = 0
            loadRoadsForMatch(sorted[0])
        }
    }

    val bgColor = MaterialTheme.colorScheme.background
    val onBg = MaterialTheme.colorScheme.onBackground
    val surfaceColor = MaterialTheme.colorScheme.surfaceVariant

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(bgColor)
            .statusBarsPadding()
            .navigationBarsPadding()
    ) {
        // Top bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(52.dp)
                .padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = onBg)
            }
            Text(
                text = subject.displayTitle,
                color = onBg,
                fontSize = 17.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f)
            )
            IconButton(
                onClick = { isFav = AnimeStorage.toggleFavorite(subject) }
            ) {
                Icon(
                    imageVector = if (isFav) Icons.Default.Bookmark else Icons.Default.BookmarkBorder,
                    contentDescription = "收藏",
                    tint = onBg
                )
            }
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp)
        ) {
            // Hero Card: Poster + Metadata
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Box(
                    modifier = Modifier
                        .width(116.dp)
                        .aspectRatio(0.72f)
                        .clip(RoundedCornerShape(12.dp))
                        .background(surfaceColor)
                ) {
                    if (subject.imageURL.isNotBlank()) {
                        AsyncImage(
                            model = subject.acceleratedCoverUrl,
                            contentDescription = subject.displayTitle,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                }
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = subject.displayTitle,
                        color = onBg,
                        fontSize = 19.sp,
                        fontWeight = FontWeight.ExtraBold,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (subject.name.isNotBlank() && subject.name != subject.displayTitle) {
                        Spacer(Modifier.height(3.dp))
                        Text(
                            text = subject.name,
                            color = onBg.copy(alpha = 0.55f),
                            fontSize = 12.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (subject.score > 0.0) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(onBg)
                                    .padding(horizontal = 8.dp, vertical = 3.dp)
                            ) {
                                Text(
                                    text = "Bangumi ${String.format(Locale.US, "%.1f", subject.score)}",
                                    color = bgColor,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                        if (subject.airDate.isNotBlank()) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(surfaceColor)
                                    .padding(horizontal = 8.dp, vertical = 3.dp)
                            ) {
                                Text(
                                    text = subject.airDate,
                                    color = onBg.copy(alpha = 0.75f),
                                    fontSize = 11.sp
                                )
                            }
                        }
                    }

                    Spacer(Modifier.height(12.dp))
                    // Quick Play / Resume button
                    val activeMatch = sourceMatches.getOrNull(selectedMatchIdx)
                    val activeRule = activeMatch?.let { AnimeRuleStore.ruleNamed(it.ruleName) }
                    val activeRoad = roads.getOrNull(selectedRoadIdx)
                    val resumeEpIdx = if (historyItem != null && activeRoad != null) {
                        historyItem.episodeIndex.coerceIn(0, (activeRoad.episodes.size - 1).coerceAtLeast(0))
                    } else 0

                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(40.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (activeRoad != null) onBg else surfaceColor)
                            .clickable(enabled = activeRoad != null && activeRule != null && activeMatch != null) {
                                onPlay(
                                    PlaybackRequest(
                                        subject = subject,
                                        rule = activeRule!!,
                                        detailUrl = activeMatch!!.detailURL,
                                        roads = roads,
                                        roadIndex = selectedRoadIdx,
                                        episodeIndex = resumeEpIdx
                                    )
                                )
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                Icons.Default.PlayArrow,
                                contentDescription = null,
                                tint = if (activeRoad != null) bgColor else onBg.copy(alpha = 0.4f),
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(Modifier.width(4.dp))
                            Text(
                                text = if (historyItem != null) "继续观看 ${historyItem.episodeName}" else "立即播放",
                                color = if (activeRoad != null) bgColor else onBg.copy(alpha = 0.4f),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                }
            }

            if (subject.summary.isNotBlank()) {
                Spacer(Modifier.height(14.dp))
                Text(
                    text = subject.summary.trim(),
                    color = onBg.copy(alpha = 0.72f),
                    fontSize = 13.sp,
                    lineHeight = 19.sp,
                    maxLines = 4,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Spacer(Modifier.height(18.dp))
            Text(
                text = "播放源（${sourceMatches.size}）",
                color = onBg,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold
            )
            Spacer(Modifier.height(8.dp))

            if (isSearchingSources) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
                    CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = onBg)
                    Spacer(Modifier.width(10.dp))
                    Text("正在并发检索已启用的播放源…", color = onBg.copy(alpha = 0.6f), fontSize = 13.sp)
                }
            } else if (sourceMatches.isEmpty()) {
                Text(
                    text = "暂未在已启用源中找到匹配资源，可前往右上角「规则源管理」添加更多源。",
                    color = onBg.copy(alpha = 0.55f),
                    fontSize = 13.sp
                )
            } else {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    sourceMatches.forEachIndexed { idx, match ->
                        val selected = idx == selectedMatchIdx
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .background(if (selected) onBg else surfaceColor)
                                .clickable {
                                    selectedMatchIdx = idx
                                    loadRoadsForMatch(match)
                                }
                                .padding(horizontal = 12.dp, vertical = 7.dp)
                        ) {
                            Text(
                                text = "${match.ruleName} · ${match.title.take(12)}",
                                color = if (selected) bgColor else onBg,
                                fontSize = 12.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                            )
                        }
                    }
                }
            }

            // Road switcher & Episodes
            if (isLoadingRoads) {
                Spacer(Modifier.height(16.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = onBg)
                    Spacer(Modifier.width(10.dp))
                    Text("正在解析剧集列表…", color = onBg.copy(alpha = 0.6f), fontSize = 13.sp)
                }
            } else if (roads.isNotEmpty()) {
                Spacer(Modifier.height(16.dp))
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    roads.forEachIndexed { idx, road ->
                        val selected = idx == selectedRoadIdx
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .border(
                                    width = 1.dp,
                                    color = if (selected) onBg else onBg.copy(alpha = 0.18f),
                                    shape = RoundedCornerShape(8.dp)
                                )
                                .background(if (selected) onBg.copy(alpha = 0.1f) else Color.Transparent)
                                .clickable { selectedRoadIdx = idx }
                                .padding(horizontal = 12.dp, vertical = 6.dp)
                        ) {
                            Text(
                                text = "${road.name} (${road.episodes.size})",
                                color = onBg,
                                fontSize = 12.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal
                            )
                        }
                    }
                }

                Spacer(Modifier.height(12.dp))
                val activeRoad = roads[selectedRoadIdx]
                val activeMatch = sourceMatches[selectedMatchIdx]
                val activeRule = AnimeRuleStore.ruleNamed(activeMatch.ruleName)

                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    activeRoad.episodes.forEachIndexed { epIdx, ep ->
                        val isLastWatched = historyItem != null &&
                            historyItem.ruleName.equals(activeMatch.ruleName, true) &&
                            historyItem.episodeIndex == epIdx
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(8.dp))
                                .background(if (isLastWatched) onBg else surfaceColor)
                                .clickable {
                                    if (activeRule != null) {
                                        onPlay(
                                            PlaybackRequest(
                                                subject = subject,
                                                rule = activeRule,
                                                detailUrl = activeMatch.detailURL,
                                                roads = roads,
                                                roadIndex = selectedRoadIdx,
                                                episodeIndex = epIdx
                                            )
                                        )
                                    }
                                }
                                .padding(horizontal = 14.dp, vertical = 9.dp)
                        ) {
                            Text(
                                text = ep.name,
                                color = if (isLastWatched) bgColor else onBg,
                                fontSize = 13.sp,
                                fontWeight = if (isLastWatched) FontWeight.Bold else FontWeight.Medium
                            )
                        }
                    }
                }
            }

            Spacer(Modifier.height(36.dp))
        }
    }
}
