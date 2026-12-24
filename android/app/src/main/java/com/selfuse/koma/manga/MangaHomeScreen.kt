package com.selfuse.koma.manga

import android.annotation.SuppressLint
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.view.ViewGroup
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.selfuse.koma.R
import com.selfuse.koma.core.UserAgent
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.net.URLEncoder

data class MangaCategoryOption(
    val title: String,
    val queryKey: String,
    val queryValue: String
) {
    val classifyPath: String
        get() {
            val region = if (queryKey == "region") queryValue else "all"
            val type = if (queryKey == "type") queryValue else "all"
            return "/baozimhapp/classify?type=$type&region=$region&state=all&filter=*"
        }
}

private val MANGA_CATEGORIES = listOf(
    MangaCategoryOption("国漫", "region", "cn"),
    MangaCategoryOption("日本", "region", "jp"),
    MangaCategoryOption("韩国", "region", "kr"),
    MangaCategoryOption("欧美", "region", "en"),
    MangaCategoryOption("恋爱", "type", "lianai"),
    MangaCategoryOption("纯爱", "type", "chunai"),
    MangaCategoryOption("古风", "type", "gufeng"),
    MangaCategoryOption("异能", "type", "yineng"),
    MangaCategoryOption("悬疑", "type", "xuanyi"),
    MangaCategoryOption("剧情", "type", "juqing"),
    MangaCategoryOption("科幻", "type", "kehuan"),
    MangaCategoryOption("奇幻", "type", "qihuan"),
    MangaCategoryOption("玄幻", "type", "xuanhuan"),
    MangaCategoryOption("穿越", "type", "chuanyue"),
    MangaCategoryOption("冒险", "type", "mouxian"),
    MangaCategoryOption("推理", "type", "tuili"),
    MangaCategoryOption("武侠", "type", "wuxia"),
    MangaCategoryOption("格斗", "type", "gedou"),
    MangaCategoryOption("战争", "type", "zhanzheng"),
    MangaCategoryOption("热血", "type", "rexie"),
    MangaCategoryOption("搞笑", "type", "gaoxiao"),
    MangaCategoryOption("大女主", "type", "danuzhu"),
    MangaCategoryOption("都市", "type", "dushi"),
    MangaCategoryOption("总裁", "type", "zongcai"),
    MangaCategoryOption("后宫", "type", "hougong"),
    MangaCategoryOption("日常", "type", "richang"),
    MangaCategoryOption("韩漫", "type", "hanman"),
    MangaCategoryOption("少年", "type", "shaonian"),
    MangaCategoryOption("其它", "type", "qita")
)

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun MangaHomeScreen(
    pendingDeepLinkUrl: String?,
    onDeepLinkConsumed: () -> Unit,
    onFullScreenChanged: (Boolean) -> Unit,
    isTabVisible: Boolean = true
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val lifecycleOwner = LocalLifecycleOwner.current
    val isDark = isSystemInDarkTheme()

    var modeIndex by rememberSaveable { mutableIntStateOf(0) } // 0 = 热门, 1 = 分类
    var selectedCategoryIdx by rememberSaveable { mutableIntStateOf(0) }
    var isSearchActive by remember { mutableStateOf(false) }
    var searchQuery by remember { mutableStateOf("") }
    var activeSearchKeyword by rememberSaveable { mutableStateOf("") }
    var isLoading by remember { mutableStateOf(true) }
    var loadProgress by remember { mutableIntStateOf(0) }
    var currentUrl by rememberSaveable { mutableStateOf(HostResolver.pageUrl(HostResolver.fallbackHomePath)) }
    val urlStack = remember { mutableStateListOf<String>() }
    var webViewRef by remember { mutableStateOf<WebView?>(null) }

    // Renderer crash / background suspension recovery state
    var webViewGeneration by remember { mutableIntStateOf(0) }
    var loadFailed by remember { mutableStateOf(false) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var navFailureRetryCount by remember { mutableIntStateOf(0) }
    var renderRecoveryCount by remember { mutableIntStateOf(0) }
    var lastRenderRecoveryAt by remember { mutableLongStateOf(0L) }
    var pendingReloadOnResume by remember { mutableStateOf(false) }

    val isChapterPage = currentUrl.contains("/comic/chapter/")
    val isDetailPage = currentUrl.contains("/comic/") && !isChapterPage
    val isSearchResultPage = currentUrl.contains("/search")
    val showRootChrome = !isChapterPage && !isDetailPage && !isSearchResultPage

    LaunchedEffect(isChapterPage) {
        onFullScreenChanged(isChapterPage)
    }

    fun loadUrlSmart(
        url: String,
        pushStack: Boolean = true,
        forceRefresh: Boolean = false,
        targetWebView: WebView? = null
    ) {
        if (pushStack && (urlStack.isEmpty() || urlStack.last() != url)) {
            urlStack.add(url)
        }
        currentUrl = url
        isLoading = true
        loadFailed = false
        errorMessage = null
        scope.launch {
            val result = PageLoader.fetchPage(url, forceRefresh = forceRefresh)
            val wv = targetWebView ?: webViewRef ?: return@launch
            result.onSuccess { page ->
                wv.loadDataWithBaseURL(page.baseUrl, page.html, "text/html", "UTF-8", page.baseUrl)
            }.onFailure {
                wv.loadUrl(url, UserAgent.headers(HostResolver.referer))
            }
        }
    }

    fun recreateWebView() {
        val now = System.currentTimeMillis()
        if (now - lastRenderRecoveryAt > 10_000L) {
            renderRecoveryCount = 0
        }
        if (renderRecoveryCount >= 3) {
            isLoading = false
            loadFailed = true
            errorMessage = "渲染进程异常，请点击重新加载"
            return
        }
        renderRecoveryCount += 1
        lastRenderRecoveryAt = now
        val old = webViewRef
        webViewRef = null
        if (old != null) {
            runCatching {
                (old.parent as? ViewGroup)?.removeView(old)
                old.stopLoading()
                old.destroy()
            }
        }
        loadFailed = false
        errorMessage = null
        isLoading = true
        webViewGeneration += 1
    }

    fun verifyWebViewHealth() {
        if (pendingReloadOnResume) {
            pendingReloadOnResume = false
            if (webViewRef == null) {
                recreateWebView()
            } else {
                loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true)
            }
            return
        }
        if (loadFailed) {
            navFailureRetryCount = 0
            loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true)
            return
        }
        val wv = webViewRef
        if (wv == null) {
            recreateWebView()
            return
        }
        runCatching {
            wv.onResume()
            wv.resumeTimers()
        }
        if (isLoading) return
        val probeJs = "(function(){if(!document||!document.body)return 'empty';var h=(location&&location.href)||'';if(!h||h==='about:blank')return 'blank';var t=(document.body.innerText||'').trim().length;var i=document.images?document.images.length:0;var c=document.body.children?document.body.children.length:0;return (c===0&&t===0&&i===0)?'empty':'ok';})()"
        wv.evaluateJavascript(probeJs) { raw ->
            val v = raw?.trim()?.trim('"') ?: "empty"
            if (v == "null" || v == "empty" || v == "blank") {
                loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true)
            }
        }
    }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_PAUSE -> {
                    runCatching { webViewRef?.onPause() }
                }
                Lifecycle.Event.ON_RESUME -> {
                    verifyWebViewHealth()
                }
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
        }
    }

    LaunchedEffect(isTabVisible) {
        if (isTabVisible) {
            verifyWebViewHealth()
        }
    }

    fun goBackInternal(): Boolean {
        if (urlStack.size > 1) {
            urlStack.removeAt(urlStack.lastIndex)
            val prev = urlStack.last()
            loadUrlSmart(prev, pushStack = false)
            return true
        }
        val wv = webViewRef
        if (wv != null && wv.canGoBack()) {
            wv.goBack()
            return true
        }
        if (isSearchActive) {
            isSearchActive = false
            return true
        }
        return false
    }

    LaunchedEffect(pendingDeepLinkUrl) {
        if (!pendingDeepLinkUrl.isNullOrBlank()) {
            loadUrlSmart(pendingDeepLinkUrl, pushStack = true)
            onDeepLinkConsumed()
        }
    }

    BackHandler(enabled = isTabVisible && (!showRootChrome || isSearchActive)) {
        goBackInternal()
    }

    val bridge = remember {
        KomaWebBridge(
            context = context,
            webViewProvider = { webViewRef },
            scope = scope,
            onNavigateUrl = { url -> loadUrlSmart(url, pushStack = true) },
            onBack = { goBackInternal() },
            onGoHome = {
                urlStack.clear()
                modeIndex = 0
                isSearchActive = false
                loadUrlSmart(HostResolver.pageUrl(HostResolver.fallbackHomePath), pushStack = true)
            },
            onOpenSearch = { isSearchActive = true },
            onReload = { loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true) }
        )
    }

    val bgColor = MaterialTheme.colorScheme.background
    val onBg = MaterialTheme.colorScheme.onBackground
    val surfaceColor = MaterialTheme.colorScheme.surfaceVariant

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(bgColor)
    ) {
        // Native top chrome (hidden in chapter reader for pure full-bleed reading)
        if (!isChapterPage) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(bgColor)
                    .statusBarsPadding()
                    .padding(horizontal = 16.dp)
            ) {
                if (isDetailPage || isSearchResultPage) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        IconButton(onClick = { goBackInternal() }) {
                            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = onBg)
                        }
                        Text(
                            text = if (isSearchResultPage) "搜索：$activeSearchKeyword" else "漫画详情",
                            fontSize = 17.sp,
                            fontWeight = FontWeight.Bold,
                            color = onBg,
                            modifier = Modifier.weight(1f)
                        )
                        if (isSearchResultPage) {
                            IconButton(onClick = { isSearchActive = true }) {
                                Icon(Icons.Default.Search, contentDescription = "重新搜索", tint = onBg)
                            }
                        }
                    }
                } else {
                    // Header row: 漫画 + Koma wordmark + Search icon
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(50.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "漫画",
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
                        Surface(
                            shape = CircleShape,
                            color = surfaceColor,
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .size(38.dp)
                                .clickable { isSearchActive = !isSearchActive }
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
                    }

                    // Expandable search bar OR Segmented 热门 | 分类 pill
                    if (isSearchActive) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 10.dp)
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
                                            activeSearchKeyword = q
                                            isSearchActive = false
                                            val encoded = URLEncoder.encode(q, "UTF-8")
                                            loadUrlSmart(HostResolver.pageUrl("/baozimhapp/search?q=$encoded"))
                                        }
                                    }
                                ),
                                decorationBox = { inner ->
                                    if (searchQuery.isEmpty()) {
                                        Text("搜索漫画名或作者…", color = onBg.copy(alpha = 0.45f), fontSize = 14.sp)
                                    }
                                    inner()
                                },
                                modifier = Modifier.weight(1f)
                            )
                            if (searchQuery.isNotEmpty()) {
                                Icon(
                                    Icons.Default.Close,
                                    contentDescription = "清空",
                                    tint = onBg.copy(alpha = 0.6f),
                                    modifier = Modifier
                                        .size(18.dp)
                                        .clickable { searchQuery = "" }
                                )
                            }
                        }
                    } else {
                        // Segmented 热门 | 分类 switcher
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(bottom = 10.dp)
                                .height(40.dp)
                                .clip(RoundedCornerShape(20.dp))
                                .background(surfaceColor)
                                .padding(3.dp)
                        ) {
                            listOf("热门", "分类").forEachIndexed { idx, label ->
                                val selected = modeIndex == idx
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .fillMaxSize()
                                        .clip(RoundedCornerShape(17.dp))
                                        .background(if (selected) bgColor else androidx.compose.ui.graphics.Color.Transparent)
                                        .clickable {
                                            if (modeIndex != idx) {
                                                modeIndex = idx
                                                val targetPath = if (idx == 0) {
                                                    HostResolver.fallbackHomePath
                                                } else {
                                                    MANGA_CATEGORIES[selectedCategoryIdx].classifyPath
                                                }
                                                urlStack.clear()
                                                loadUrlSmart(HostResolver.pageUrl(targetPath))
                                            }
                                        },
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

                        // Horizontal scrollable category pills when in 分类 mode
                        AnimatedVisibility(visible = modeIndex == 1) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .horizontalScroll(rememberScrollState())
                                    .padding(bottom = 8.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                MANGA_CATEGORIES.forEachIndexed { idx, opt ->
                                    val selected = selectedCategoryIdx == idx
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(16.dp))
                                            .background(if (selected) onBg else surfaceColor)
                                            .clickable {
                                                selectedCategoryIdx = idx
                                                urlStack.clear()
                                                loadUrlSmart(HostResolver.pageUrl(opt.classifyPath))
                                            }
                                            .padding(horizontal = 14.dp, vertical = 6.dp)
                                    ) {
                                        Text(
                                            text = opt.title,
                                            fontSize = 13.sp,
                                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                                            color = if (selected) bgColor else onBg.copy(alpha = 0.8f)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        if (isLoading && loadProgress in 1..99) {
            LinearProgressIndicator(
                progress = { loadProgress / 100f },
                modifier = Modifier
                    .fillMaxWidth()
                    .height(2.dp),
                color = onBg,
                trackColor = surfaceColor
            )
        }

        // Embedded Manga WebView with renderer-crash recovery & native retry overlay
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
        ) {
            key(webViewGeneration) {
                AndroidView(
                    modifier = Modifier.fillMaxSize(),
                    factory = { ctx ->
                        WebView(ctx).apply {
                            layoutParams = ViewGroup.LayoutParams(
                                ViewGroup.LayoutParams.MATCH_PARENT,
                                ViewGroup.LayoutParams.MATCH_PARENT
                            )
                            setBackgroundColor(if (isDark) Color.BLACK else Color.WHITE)
                            settings.apply {
                                javaScriptEnabled = true
                                domStorageEnabled = true
                                databaseEnabled = true
                                loadsImagesAutomatically = true
                                mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
                                userAgentString = UserAgent.APP
                                cacheMode = WebSettings.LOAD_DEFAULT
                                useWideViewPort = true
                                loadWithOverviewMode = true
                                builtInZoomControls = false
                            }
                            addJavascriptInterface(bridge, "AndroidBridge")
                            webChromeClient = object : WebChromeClient() {
                                override fun onProgressChanged(view: WebView?, newProgress: Int) {
                                    loadProgress = newProgress
                                    if (newProgress >= 95) isLoading = false
                                }
                            }
                            webViewClient = object : WebViewClient() {
                                override fun shouldInterceptRequest(
                                    view: WebView?,
                                    request: WebResourceRequest?
                                ): WebResourceResponse? {
                                    val reqUrl = request?.url?.toString() ?: return null
                                    return PageLoader.interceptImageRequest(reqUrl)
                                }

                                override fun shouldOverrideUrlLoading(
                                    view: WebView?,
                                    request: WebResourceRequest?
                                ): Boolean {
                                    val target = request?.url?.toString() ?: return false
                                    if (target.contains("/baozimhapp/")) {
                                        loadUrlSmart(target, pushStack = true)
                                        return true
                                    }
                                    return false
                                }

                                override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                                    isLoading = true
                                    loadFailed = false
                                    errorMessage = null
                                    view?.evaluateJavascript(PageLoader.BOOTSTRAP_BRIDGE_JS, null)
                                }

                                override fun onPageFinished(view: WebView?, url: String?) {
                                    isLoading = false
                                    navFailureRetryCount = 0
                                    loadFailed = false
                                    errorMessage = null
                                    val wv = view ?: return
                                    wv.evaluateJavascript(PageLoader.BOOTSTRAP_BRIDGE_JS, null)
                                    wv.evaluateJavascript(PageLoader.COVER_BOOST_JS, null)
                                    val activeUrl = url ?: currentUrl
                                    if (activeUrl.contains("/comic/chapter/")) {
                                        wv.evaluateJavascript(PageLoader.getChapterPagerJs(), null)
                                    }
                                }

                                override fun onReceivedError(
                                    view: WebView?,
                                    request: WebResourceRequest?,
                                    error: WebResourceError?
                                ) {
                                    if (request?.isForMainFrame != true) return
                                    val failedHost = runCatching { Uri.parse(currentUrl).host }.getOrNull()
                                    if (!failedHost.isNullOrBlank()) {
                                        HostResolver.markFailure(failedHost)
                                    }
                                    if (navFailureRetryCount < 2) {
                                        navFailureRetryCount += 1
                                        val attempt = navFailureRetryCount
                                        scope.launch {
                                            delay(700L * attempt)
                                            loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true)
                                        }
                                    } else {
                                        isLoading = false
                                        loadFailed = true
                                        errorMessage = error?.description?.toString()?.takeIf { it.isNotBlank() }
                                            ?: "页面内容暂时无法加载，请检查网络后重试"
                                    }
                                }

                                override fun onRenderProcessGone(
                                    view: WebView?,
                                    detail: RenderProcessGoneDetail?
                                ): Boolean {
                                    if (view != null) {
                                        runCatching {
                                            (view.parent as? ViewGroup)?.removeView(view)
                                            view.destroy()
                                        }
                                    }
                                    if (webViewRef == view) {
                                        webViewRef = null
                                    }
                                    val isForeground = lifecycleOwner.lifecycle.currentState
                                        .isAtLeast(Lifecycle.State.RESUMED)
                                    if (isForeground) {
                                        recreateWebView()
                                    } else {
                                        pendingReloadOnResume = true
                                    }
                                    return true
                                }
                            }
                            webViewRef = this
                            loadUrlSmart(
                                url = currentUrl,
                                pushStack = urlStack.isEmpty(),
                                forceRefresh = false,
                                targetWebView = this
                            )
                        }
                    }
                )
            }

            if (loadFailed) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(bgColor)
                        .padding(horizontal = 32.dp),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text(
                        text = "页面内容暂时无法显示",
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Bold,
                        color = onBg
                    )
                    Spacer(Modifier.height(8.dp))
                    Text(
                        text = errorMessage ?: "网络连接异常或渲染进程已回收",
                        fontSize = 13.sp,
                        color = onBg.copy(alpha = 0.65f)
                    )
                    Spacer(Modifier.height(18.dp))
                    Button(
                        onClick = {
                            navFailureRetryCount = 0
                            renderRecoveryCount = 0
                            if (webViewRef == null) {
                                recreateWebView()
                            } else {
                                loadUrlSmart(currentUrl, pushStack = false, forceRefresh = true)
                            }
                        },
                        shape = RoundedCornerShape(20.dp),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = onBg,
                            contentColor = bgColor
                        )
                    ) {
                        Text("重新加载", fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}
