package com.selfuse.koma.anime

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

@Composable
fun AnimeRulesScreen(onBack: () -> Unit) {
    BackHandler { onBack() }

    val scope = rememberCoroutineScope()
    var tabIdx by remember { mutableIntStateOf(0) } // 0 = 已安装, 1 = 规则商店
    var installed by remember { mutableStateOf(AnimeRuleStore.installedRules()) }
    var catalog by remember { mutableStateOf<List<AnimeRuleSummary>>(emptyList()) }
    var isLoadingCatalog by remember { mutableStateOf(false) }
    var downloadingName by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(tabIdx) {
        if (tabIdx == 1 && catalog.isEmpty()) {
            isLoadingCatalog = true
            catalog = AnimeRuleStore.fetchCatalog()
            isLoadingCatalog = false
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
            Text("动漫规则源管理", color = onBg, fontSize = 18.sp, fontWeight = FontWeight.Bold)
        }

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 6.dp)
                .height(38.dp)
                .clip(RoundedCornerShape(19.dp))
                .background(surfaceColor)
                .padding(3.dp)
        ) {
            listOf("已安装 (${installed.size})", "规则仓库").forEachIndexed { idx, label ->
                val selected = tabIdx == idx
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxSize()
                        .clip(RoundedCornerShape(16.dp))
                        .background(if (selected) bgColor else Color.Transparent)
                        .clickable { tabIdx = idx },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = label,
                        color = if (selected) onBg else onBg.copy(alpha = 0.6f),
                        fontSize = 13.sp,
                        fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium
                    )
                }
            }
        }

        if (tabIdx == 0) {
            LazyColumn(
                contentPadding = PaddingValues(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                items(installed, key = { it.name }) { rule ->
                    var enabled by remember(rule.name) { mutableStateOf(AnimeRuleStore.isEnabled(rule.name)) }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(surfaceColor)
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(rule.name, color = onBg, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                            Text(
                                text = "${if (rule.isApiSearch) "API" else "XPath"} · v${rule.version}",
                                color = onBg.copy(alpha = 0.55f),
                                fontSize = 12.sp
                            )
                        }
                        Switch(
                            checked = enabled,
                            onCheckedChange = {
                                enabled = it
                                AnimeRuleStore.setEnabled(it, rule.name)
                            }
                        )
                        IconButton(onClick = {
                            AnimeRuleStore.removeRule(rule.name)
                            installed = AnimeRuleStore.installedRules()
                        }) {
                            Icon(Icons.Default.Delete, contentDescription = "删除", tint = onBg.copy(alpha = 0.6f))
                        }
                    }
                }
            }
        } else {
            if (isLoadingCatalog) {
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = onBg, strokeWidth = 2.5.dp)
                }
            } else {
                val installedNames = installed.map { it.name.lowercase() }.toSet()
                LazyColumn(
                    contentPadding = PaddingValues(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.fillMaxSize()
                ) {
                    items(catalog, key = { it.name }) { item ->
                        val isInstalled = item.name.lowercase() in installedNames
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(surfaceColor)
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text(item.name, color = onBg, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                Text(
                                    text = "v${item.version} · ${item.author.ifBlank { "KazumiRules" }}",
                                    color = onBg.copy(alpha = 0.55f),
                                    fontSize = 12.sp
                                )
                            }
                            if (downloadingName == item.name) {
                                CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp, color = onBg)
                            } else if (isInstalled) {
                                Icon(Icons.Default.Check, contentDescription = "已安装", tint = onBg)
                            } else {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(onBg)
                                        .clickable {
                                            scope.launch {
                                                downloadingName = item.name
                                                AnimeRuleStore.downloadRule(item.name)
                                                installed = AnimeRuleStore.installedRules()
                                                downloadingName = null
                                            }
                                        }
                                        .padding(horizontal = 12.dp, vertical = 6.dp)
                                ) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Icon(Icons.Default.Add, contentDescription = null, tint = bgColor, modifier = Modifier.size(14.dp))
                                        Spacer(Modifier.width(2.dp))
                                        Text("安装", color = bgColor, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
