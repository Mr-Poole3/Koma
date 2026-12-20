package com.selfuse.koma

import android.app.Application
import coil.ImageLoader
import coil.ImageLoaderFactory
import coil.disk.DiskCache
import coil.memory.MemoryCache
import com.selfuse.koma.anime.AnimeRuleStore
import com.selfuse.koma.core.KVStore
import com.selfuse.koma.manga.HostResolver
import com.selfuse.koma.manga.PageLoader
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import java.io.File
import java.util.concurrent.TimeUnit

class KomaApp : Application(), ImageLoaderFactory {

    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onCreate() {
        super.onCreate()
        KVStore.init(this)
        PageLoader.init(this)

        appScope.launch {
            HostResolver.refresh()
            PageLoader.prewarm(
                listOf(
                    HostResolver.pageUrl(HostResolver.fallbackHomePath),
                    HostResolver.pageUrl("/baozimhapp/classify")
                )
            )
            AnimeRuleStore.bootstrapIfNeeded()
        }
    }

    override fun newImageLoader(): ImageLoader {
        val client = OkHttpClient.Builder()
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .addInterceptor { chain ->
                val orig = chain.request()
                val req = orig.newBuilder()
                    .header(
                        "User-Agent",
                        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
                    )
                    .apply {
                        if (orig.url.host.contains("baozicdn") || orig.url.host.contains("baozimh")) {
                            header("Referer", "https://ioscn.baozimh.com/")
                        }
                    }
                    .build()
                chain.proceed(req)
            }
            .build()

        return ImageLoader.Builder(this)
            .okHttpClient(client)
            .memoryCache {
                MemoryCache.Builder(this)
                    .maxSizePercent(0.25)
                    .build()
            }
            .diskCache {
                DiskCache.Builder()
                    .directory(File(cacheDir, "koma-coil-cache"))
                    .maxSizeBytes(256L * 1024 * 1024)
                    .build()
            }
            .crossfade(true)
            .build()
    }
}
