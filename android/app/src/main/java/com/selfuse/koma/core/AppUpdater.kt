package com.selfuse.koma.core

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Base64
import androidx.core.content.FileProvider
import com.selfuse.koma.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.TimeUnit

/**
 * Android 国内源（Gitee Releases）程序内自动更新器：
 *   1. 读取 Gitee version.json（Contents API -> Raw 直链 -> Releases API 三级回退）
 *   2. 应用内流式下载 APK 并校验 SHA-256（如遇 Gitee 大文件网页校验自动回退浏览器）
 *   3. 通过 FileProvider 调起系统安装器完成覆盖安装（数据完整保留）
 */
object AppUpdater {
    private const val GITEE_OWNER = "Cooper31"
    private const val GITEE_REPO = "koma-anime-feed"
    private const val PREF_NAME = "koma_updater"
    private const val KEY_IGNORED_VERSION = "ignored_version"

    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()

    data class ReleaseInfo(
        val version: String,
        val build: Int,
        val notes: String,
        val downloadUrl: String,
        val releasePageUrl: String,
        val sha256: String?,
        val fileName: String
    )

    sealed class DownloadOutcome {
        data class ReadyToInstall(val apkFile: File) : DownloadOutcome()
        data class NeedsBrowserFallback(val reason: String, val releasePageUrl: String) : DownloadOutcome()
        data class Failed(val message: String) : DownloadOutcome()
    }

    fun isIgnored(context: Context, version: String): Boolean {
        val prefs = context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
        return prefs.getString(KEY_IGNORED_VERSION, null) == version
    }

    fun ignoreVersion(context: Context, version: String) {
        context.getSharedPreferences(PREF_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_IGNORED_VERSION, version)
            .apply()
    }

    suspend fun checkForUpdate(): ReleaseInfo? = withContext(Dispatchers.IO) {
        val release = fetchFromContentsApi()
            ?: fetchFromRawManifest()
            ?: fetchFromReleasesApi()
            ?: return@withContext null

        if (isNewer(release.version, release.build)) release else null
    }

    suspend fun downloadApk(
        context: Context,
        release: ReleaseInfo,
        onProgress: (Float) -> Unit
    ): DownloadOutcome = withContext(Dispatchers.IO) {
        try {
            val req = Request.Builder()
                .url(release.downloadUrl)
                .header("User-Agent", "Koma-Updater/1.0")
                .build()

            client.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) {
                    return@withContext DownloadOutcome.NeedsBrowserFallback(
                        reason = "服务器返回 HTTP ${resp.code}",
                        releasePageUrl = release.releasePageUrl
                    )
                }

                val contentType = resp.header("Content-Type").orEmpty().lowercase()
                if (contentType.contains("text/html")) {
                    return@withContext DownloadOutcome.NeedsBrowserFallback(
                        reason = "Gitee 当前要求在浏览器完成大文件下载校验",
                        releasePageUrl = release.releasePageUrl
                    )
                }

                val body = resp.body ?: return@withContext DownloadOutcome.Failed("响应体为空")
                val total = body.contentLength()
                val updateDir = File(context.cacheDir, "updates").apply { mkdirs() }
                val outFile = File(updateDir, release.fileName.ifBlank { "Koma-Android.apk" })
                if (outFile.exists()) outFile.delete()

                val digest = MessageDigest.getInstance("SHA-256")
                var written = 0L
                val buf = ByteArray(16 * 1024)
                var checkedMagic = false

                body.byteStream().use { input ->
                    FileOutputStream(outFile).use { output ->
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            if (!checkedMagic && n >= 4) {
                                checkedMagic = true
                                // APK 是 ZIP 格式，文件头必须为 PK (0x50 0x4B)
                                val isZip = (buf[0] == 0x50.toByte() && buf[1] == 0x4B.toByte())
                                if (!isZip) {
                                    outFile.delete()
                                    return@withContext DownloadOutcome.NeedsBrowserFallback(
                                        reason = "Gitee 返回了网页校验页，请改用浏览器下载",
                                        releasePageUrl = release.releasePageUrl
                                    )
                                }
                            }
                            output.write(buf, 0, n)
                            digest.update(buf, 0, n)
                            written += n
                            if (total > 0) {
                                onProgress((written.toFloat() / total.toFloat()).coerceIn(0f, 1f))
                            }
                        }
                    }
                }

                val expected = release.sha256?.trim()?.lowercase().orEmpty()
                if (expected.isNotEmpty()) {
                    val actual = digest.digest().joinToString("") { "%02x".format(it) }
                    if (actual != expected) {
                        outFile.delete()
                        return@withContext DownloadOutcome.Failed("安装包 SHA-256 校验未通过，请重试")
                    }
                }

                onProgress(1f)
                DownloadOutcome.ReadyToInstall(outFile)
            }
        } catch (e: Exception) {
            DownloadOutcome.Failed(e.localizedMessage ?: "下载异常")
        }
    }

    fun canInstallPackages(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun openInstallPermissionSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(intent)
        }
    }

    fun installApk(context: Context, apkFile: File) {
        val uri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            apkFile
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(intent)
    }

    fun openInBrowser(context: Context, url: String) {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    }

    // MARK: - 内部解析

    private fun fetchString(url: String): String? {
        return try {
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "Koma-Updater/1.0")
                .header("Accept", "application/json")
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.isSuccessful) resp.body?.string() else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun fetchFromContentsApi(): ReleaseInfo? {
        val url = "https://gitee.com/api/v5/repos/$GITEE_OWNER/$GITEE_REPO/contents/version.json?ref=master"
        val raw = fetchString(url) ?: return null
        return try {
            val obj = JSONObject(raw)
            val b64 = obj.optString("content", "")
            if (b64.isBlank()) return null
            val decoded = String(Base64.decode(b64, Base64.DEFAULT), Charsets.UTF_8)
            parseManifest(decoded)
        } catch (_: Exception) {
            null
        }
    }

    private fun fetchFromRawManifest(): ReleaseInfo? {
        val url = "https://gitee.com/$GITEE_OWNER/$GITEE_REPO/raw/master/version.json"
        val raw = fetchString(url) ?: return null
        return parseManifest(raw)
    }

    private fun fetchFromReleasesApi(): ReleaseInfo? {
        val url = "https://gitee.com/api/v5/repos/$GITEE_OWNER/$GITEE_REPO/releases/latest"
        val raw = fetchString(url) ?: return null
        return try {
            val obj = JSONObject(raw)
            val tag = obj.optString("tag_name", "")
            val ver = normalizeVersion(tag)
            if (ver.isBlank()) return null
            val notes = obj.optString("body", "").trim()
            val assets = obj.optJSONArray("assets")
            var dlUrl = ""
            var fileName = "Koma-Android.apk"
            if (assets != null) {
                for (i in 0 until assets.length()) {
                    val item = assets.optJSONObject(i) ?: continue
                    val name = item.optString("name", "")
                    if (name.lowercase().endsWith(".apk")) {
                        dlUrl = item.optString("browser_download_url", "")
                        fileName = name
                        break
                    }
                }
            }
            val pageUrl = "https://gitee.com/$GITEE_OWNER/$GITEE_REPO/releases/tag/$tag"
            if (dlUrl.isBlank()) return null
            ReleaseInfo(
                version = ver,
                build = 0,
                notes = notes,
                downloadUrl = dlUrl,
                releasePageUrl = pageUrl,
                sha256 = null,
                fileName = fileName
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun parseManifest(jsonStr: String): ReleaseInfo? {
        return try {
            val root = JSONObject(jsonStr)
            val plat = root.optJSONObject("platforms")?.optJSONObject("android")
            val rawVer = plat?.optString("version").orEmpty()
                .ifBlank { root.optString("version", "") }
                .ifBlank { root.optString("tag", "") }
            val ver = normalizeVersion(rawVer)
            if (ver.isBlank()) return null

            val build = plat?.optInt("build", 0)?.takeIf { it > 0 } ?: root.optInt("build", 0)
            val notes = root.optString("notes", "").trim()
            val dlUrl = plat?.optString("url", "").orEmpty()
            if (dlUrl.isBlank()) return null

            val pageUrl = root.optString("release_page", "")
                .ifBlank { "https://gitee.com/$GITEE_OWNER/$GITEE_REPO/releases" }
            val sha256 = plat?.optString("sha256", "")?.trim()?.lowercase()?.ifBlank { null }
            val fileName = Uri.parse(dlUrl).lastPathComponent.orEmpty().ifBlank { "Koma-Android.apk" }

            ReleaseInfo(
                version = ver,
                build = build,
                notes = notes,
                downloadUrl = dlUrl,
                releasePageUrl = pageUrl,
                sha256 = sha256,
                fileName = fileName
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun normalizeVersion(raw: String): String {
        return raw.trim().removePrefix("v").removePrefix("V")
    }

    fun isNewer(remoteVersion: String, remoteBuild: Int): Boolean {
        val cmp = compareSemver(remoteVersion, BuildConfig.VERSION_NAME)
        if (cmp != 0) return cmp > 0
        return remoteBuild > 0 && remoteBuild > BuildConfig.VERSION_CODE
    }

    private fun compareSemver(a: String, b: String): Int {
        val pa = normalizeVersion(a).split(".").map { it.toIntOrNull() ?: 0 }
        val pb = normalizeVersion(b).split(".").map { it.toIntOrNull() ?: 0 }
        val n = maxOf(pa.size, pb.size)
        for (i in 0 until n) {
            val va = pa.getOrElse(i) { 0 }
            val vb = pb.getOrElse(i) { 0 }
            if (va != vb) return if (va > vb) 1 else -1
        }
        return 0
    }
}
