package com.selfuse.koma.anime

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.selfuse.koma.R
import kotlinx.coroutines.launch
import java.util.Calendar
import java.util.Locale

private val WEEKDAYS = listOf("周一", "周二", "周三", "周四", "周五", "周六", "周日")

@Composable
fun AnimeHomeScreen(
    onOpenDetail: (AnimeSubject) -> Unit,
    onOpenRules: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val lifecycleOwner = LocalLifecycleOwner.current
    var modeIndex by rememberSaveable { mutableIntStateOf(0) } // 0 = 热门, 1 = 时间表
    var selectedWeekday by rememberSaveable {
        mutableIntStateOf(
            when (Calendar.getInstance().get(Calendar.DAY_OF_WEEK)) {
                Calendar.MONDAY -> 1
                Calendar.TUESDAY -> 2
                Calendar.WEDNESDAY -> 3
                Calendar.THURSDAY -> 4
                Calendar.FRIDAY -> 5
                Calendar.SATURDAY -> 6
                else -> 7
            }
        )
    }

    var trending by remember { mutableStateOf(BangumiService.cachedTrending()) }
    var calendarMap by remember { mutableStateOf(BangumiService.cachedCalendar()) }
    var searchResults by remember { mutableStateOf<List<AnimeSubject>>(emptyList()) }
    var isSearchActive by remember { mutableStateOf(false) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var isLoading by remember { mutableStateOf(trending.isEmpty()) }
    var isLoadingMore by remember { mutableStateOf(false) }
    var hasMore by remember { mutableStateOf(true) }

    fun refreshIfNeeded(force: Boolean = false) {
        if (!force && trending.isNotEmpty() && calendarMap.isNotEmpty()) return
        scope.launch {
            if (trending.isEmpty()) isLoading = true
            if (force || trending.isEmpty()) {
                val freshTrending = BangumiService.fetchTrending()
                if (freshTrending.isNotEmpty()) trending = freshTrending
            }
            isLoading = false
            if (force || calendarMap.isEmpty()) {
                val freshCal = BangumiService.fetchCalendar()
                if (freshCal.isNotEmpty()) calendarMap = freshCal
            }
        }
    }

    LaunchedEffect(Unit) {
        refreshIfNeeded(force = true)
    }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                refreshIfNeeded(force = false)
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    val displayedItems: List<AnimeSubject> = when {
        isSearchActive && searchQuery.isNotBlank() -> searchResults
        modeIndex == 0 -> trending
        else -> calendarMap[selectedWeekday].orEmpty()
    }

    val bgColor = MaterialTheme.colorScheme.background
    val onBg = MaterialTheme.colorScheme.onBackground
    val surfaceColor = MaterialTheme.colorScheme.surfaceVariant

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(bgColor)
            .statusBarsPadding()
    ) {
        // Header row: 动漫 + Koma wordmark + Search + Rules
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .height(50.dp),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = "动漫",
                fontSize = 22.sp,
                fontWeight = FontWeight.ExtraBold,
                color = onBg,
                modifier = Modifier.align(Alignment.CenterStart)
            )
            Image(
                painter = painterResource(id = R.drawable.koma_logo),
                contentDescription = "Koma",
                modifier = Modifier.height(26.dp)
            )
            Row(
                modifier = Modifier.align(Alignment.CenterEnd),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Surface(
                    shape = CircleShape,
                    color = surfaceColor,
                    modifier = Modifier
                        .size(38.dp)
                        .clickable {
                            isSearchActive = !isSearchActive
                            if (!isSearchActive) {
                                searchQuery = ""
                                searchResults = emptyList()
                            }
                        }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = if (isSearchActive) Icons.Default.Close else Icons.Default.Search,
                            contentDescription = "搜索",
                            tint = onBg,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                }
                Surface(
                    shape = CircleShape,
                    color = surfaceColor,
                    modifier = Modifier
                        .size(38.dp)
                        .clickable { onOpenRules() }
                ) {
                    Box(contentAlignment = Alignment.Center) {
                        Icon(
                            imageVector = Icons.Default.Tune,
                            contentDescription = "规则源管理",
                            tint = onBg,
                            modifier = Modifier.size(20.dp)
                        )
                    }
                }
            }
        }

        // Search bar OR 热门 | 时间表 switcher
        if (isSearchActive) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 4.dp)
                    .height(42.dp)
                    .clip(RoundedCornerShape(21.dp))
                    .background(surfaceColor)
                    .padding(horizontal = 14.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Default.Search, contentDescription = null, tint = onBg.copy(alpha = 0.6f), modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                BasicTextField(
                    value = searchQuery,
                    onValueChange = { searchQuery = it },
                    singleLine = true,
                    textStyle = TextStyle(color = onBg, fontSize = 15.sp),
                    cursorBrush = SolidColor(onBg),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(
                        onSearch = {
                            val q = searchQuery.trim()
                            if (q.isNotEmpty()) {
                                scope.launch {
                                    isLoading = true
                                    searchResults = BangumiService.search(q)
                                    isLoading = false
                                }
                            }
                        }
                    ),
                    decorationBox = { inner ->
                        if (searchQuery.isEmpty()) {
                            Text("搜索番剧名（支持 Bangumi 与国内源）…", color = onBg.copy(alpha = 0.45f), fontSize = 14.sp)
                        }
                        inner()
                    },
                    modifier = Modifier.weight(1f)
                )
            }
        } else {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp)
                    .padding(bottom = 10.dp)
                    .height(40.dp)
                    .clip(RoundedCornerShape(20.dp))
                    .background(surfaceColor)
                    .padding(3.dp)
            ) {
                listOf("热门", "时间表").forEachIndexed { idx, label ->
                    val selected = modeIndex == idx
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxSize()
                            .clip(RoundedCornerShape(17.dp))
                            .background(if (selected) bgColor else Color.Transparent)
                            .clickable { modeIndex = idx },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = label,
                            fontSize = 14.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                            color = if (selected) onBg else onBg.copy(alpha = 0.6f)
                        )
                    }
                }
            }

            if (modeIndex == 1) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp)
                        .padding(bottom = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    WEEKDAYS.forEachIndexed { idx, dayName ->
                        val dayId = idx + 1
                        val selected = selectedWeekday == dayId
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(16.dp))
                                .background(if (selected) onBg else surfaceColor)
                                .clickable { selectedWeekday = dayId }
                                .padding(horizontal = 14.dp, vertical = 6.dp)
                        ) {
                            Text(
                                text = dayName,
                                fontSize = 13.sp,
                                fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                color = if (selected) bgColor else onBg.copy(alpha = 0.8f)
                            )
                        }
                    }
                }
            }
        }

        // Content Grid
        if (isLoading && displayedItems.isEmpty()) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = onBg, strokeWidth = 2.5.dp)
            }
        } else if (displayedItems.isEmpty()) {
            Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    text = if (isSearchActive) "输入关键词按回车搜索番剧" else "暂无番剧数据",
                    color = onBg.copy(alpha = 0.5f),
                    fontSize = 14.sp
                )
            }
        } else {
            LazyVerticalGrid(
                columns = GridCells.Fixed(3),
                contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 6.dp, bottom = 104.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                itemsIndexed(displayedItems, key = { idx, item -> "${item.id}_$idx" }) { idx, subject ->
                    // Infinite scroll pagination for 热门 tab
                    if (!isSearchActive && modeIndex == 0 && hasMore && !isLoadingMore && idx >= trending.size - 6) {
                        LaunchedEffect(trending.size) {
                            isLoadingMore = true
                            val more = BangumiService.fetchTrendingPage(offset = trending.size)
                            if (more.isEmpty()) {
                                hasMore = false
                            } else {
                                val existingIds = trending.map { it.id }.toSet()
                                trending = trending + more.filterNot { it.id in existingIds }
                            }
                            isLoadingMore = false
                        }
                    }
                    AnimePosterCard(subject = subject, onClick = { onOpenDetail(subject) })
                }
            }
        }
    }
}

@Composable
private fun AnimePosterCard(
    subject: AnimeSubject,
    onClick: () -> Unit
) {
    val onBg = MaterialTheme.colorScheme.onBackground
    val surfaceColor = MaterialTheme.colorScheme.surfaceVariant

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(0.72f)
                .clip(RoundedCornerShape(10.dp))
                .background(surfaceColor)
        ) {
            if (subject.imageURL.isNotBlank()) {
                AsyncImage(
                    model = subject.acceleratedCoverUrl,
                    contentDescription = subject.displayTitle,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Text(
                        text = subject.displayTitle.take(2),
                        color = onBg.copy(alpha = 0.45f),
                        fontSize = 18.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
            if (subject.score > 0.0) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.Black.copy(alpha = 0.72f))
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = String.format(Locale.US, "%.1f", subject.score),
                        color = Color.White,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(
            text = subject.displayTitle,
            color = onBg,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Text(
            text = if (subject.airDate.isNotBlank()) subject.airDate else "连载中",
            color = onBg.copy(alpha = 0.5f),
            fontSize = 11.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}
