<div align="center">
  <img src="Koma/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" height="112" alt="Koma App Icon" style="border-radius: 24px;" />
  <p><strong>純淨無廣告 · 漫畫與動漫一體化原生用戶端</strong></p>
  <p>為熱愛漫畫與動畫的使用者打造，涵蓋 macOS、iOS 與 Android 全平台，融合極簡視覺與沉浸式 3D 封面畫廊</p>

  <p>
    <a href="README.md">English</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.fr.md">Français</a> ·
    <strong>繁體中文</strong> ·
    <a href="README.zh-CN.md">简体中文</a>
  </p>

  <p>
    <a href="https://github.com/Mr-Poole3/Koma/releases/latest">
      <img src="https://img.shields.io/badge/Download-Latest%20Release-111111?style=for-the-badge&logo=github&logoColor=white" alt="Download Latest Release" />
    </a>
    <a href="https://github.com/Mr-Poole3/Koma/releases/latest">
      <img src="https://img.shields.io/badge/macOS-Apple%20Silicon%20DMG-0A84FF?style=for-the-badge&logo=macos&logoColor=white" alt="macOS DMG" />
    </a>
    <a href="https://github.com/Mr-Poole3/Koma/releases/latest">
      <img src="https://img.shields.io/badge/iOS-15.0%2B%20IPA-34C759?style=for-the-badge&logo=ios&logoColor=white" alt="iOS IPA" />
    </a>
    <a href="https://github.com/Mr-Poole3/Koma/releases/latest">
      <img src="https://img.shields.io/badge/Android-8.0%2B%20APK-3DDC84?style=for-the-badge&logo=android&logoColor=white" alt="Android APK" />
    </a>
  </p>

  <p>
    <img src="https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 5.9" />
    <img src="https://img.shields.io/badge/Kotlin-Compose-7F52FF?style=flat-square&logo=kotlin&logoColor=white" alt="Kotlin Compose" />
    <img src="https://img.shields.io/badge/Zero%20Ads-100%25%20Pure-111111?style=flat-square" alt="Zero Ads" />
    <img src="https://img.shields.io/badge/Open%20Source-Full%20Code-2EA44F?style=flat-square" alt="Open Source" />
  </p>

  <p>
    <a href="#立即下載與安裝">立即下載</a> ·
    <a href="#核心特色">核心特色</a> ·
    <a href="#介面預覽">介面預覽</a> ·
    <a href="#mac-快捷鍵與觸控式軌跡板">快捷操作</a> ·
    <a href="#從原始碼建置">原始碼建置</a>
  </p>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/mac-manga.jpg" width="100%" alt="Koma macOS 漫畫首頁" />
  <br />
  <sub><strong>Koma for macOS</strong> — 漫畫首頁 · 頂部置中膠囊欄 · 最近在看續讀卡片 · 自適應多欄完整封面格線</sub>
</div>

---

## 為什麼選擇 Koma？

**Koma**（意為漫畫的「一格 / コマ」）是一款完全開源、零廣告、零追蹤的跨平台漫畫與動漫一體化原生用戶端，**為熱愛漫畫與動畫的使用者打造**。它以原生 Swift 驅動 **iPhone / iPad / Apple Silicon Mac**，並以原生 Kotlin + Jetpack Compose + Media3 驅動 **Android**，將看漫畫與追番收斂進一個克制、高速、純粹的黑白極簡介面之中。

## 核心特色

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 漫畫 × 動漫一體化</h3>
      <p>首頁四大核心入口（<strong>漫畫 · 動漫 · 歷史 · 收藏</strong>）無縫銜接。漫畫端支援熱門榜單、全分類篩選、關鍵字搜尋與條漫／翻頁閱讀；動漫端串接 Bangumi 評分與放送時間表，支援多來源規則訂閱與線上播放。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🧊 極簡純淨 · 零廣告干擾</h3>
      <p>Apple 裝置深度適配液態玻璃懸浮膠囊導覽列，Android 裝置採用原生 Compose 極簡懸浮膠囊與明暗自適應主題；去除所有彈窗、貼片、開屏廣告與視覺干擾，讓畫面回歸作品本身。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎞️ 3D 弧面封面畫廊</h3>
      <p>歷史與收藏頁採用統一的全螢幕封面彌散背景搭配 3D 弧面卡片輪播，自動擷取目前作品的封面色調，底部整合續看進度、劇集／章節資訊與一鍵操作。</p>
    </td>
    <td width="50%" valign="top">
      <h3>📱 全平台原生體驗</h3>
      <p>iOS / macOS 原生 Swift + AVPlayer 硬體解碼（Mac 支援 <code>⌘1</code>～<code>⌘4</code>、方向鍵與雙指觸控式軌跡板切換）；Android 原生 Kotlin + Jetpack Compose + Media3 ExoPlayer（倍速、手勢快進與自動續播）。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ 三級 CDN 對沖與離線快取</h3>
      <p>內建自訂攔截通道與磁碟封面快取，支援多網域自動探測與三級 CDN 並行回退，章節圖片載入更快、翻頁切換更穩定。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🔓 100% 開源 · 本機隱私</h3>
      <p>收藏書架、閱讀歷史、追番進度與動漫來源規則全部儲存在本機 SQLite／本機儲存空間中，無需註冊登入、無第三方統計 SDK，全部 Swift 與 Kotlin 原始碼完全公開。</p>
    </td>
  </tr>
</table>

---

## 介面預覽

### macOS（Apple Silicon）

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-showcase.jpg" width="100%" alt="Koma macOS 歷史與收藏畫廊" />
      <br />
      <sub><strong>歷史與收藏畫廊</strong> — 全螢幕彌散封面背景 · 3D 弧面輪播 · 漫畫與動漫統一收藏與歷史</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-anime.jpg" width="100%" alt="Koma macOS 動漫首頁" />
      <br />
      <sub><strong>動漫首頁</strong> — Bangumi 即時評分 · 熱門番劇與每日放送時間表 · 多來源規則管理</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mac-dmg.jpg" width="68%" alt="Koma macOS 漫畫風一鍵安裝包" />
  <br />
  <sub><strong>專屬漫畫風 DMG 安裝器</strong> — 開啟映像檔後點兩下「双击安装 Koma」即可自動部署至應用程式目錄</sub>
</div>

### 行動端（iOS / Android 同源極簡設計）

<table>
  <tr>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-manga.png" width="100%" alt="Koma 行動端漫畫首頁" />
      <br />
      <sub><strong>漫畫首頁</strong><br />底部懸浮膠囊導覽列</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-anime.png" width="100%" alt="Koma 行動端動漫首頁" />
      <br />
      <sub><strong>動漫首頁</strong><br />熱門番劇 · 搜尋與規則來源入口</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-showcase.png" width="100%" alt="Koma 行動端 3D 收藏畫廊" />
      <br />
      <sub><strong>3D 收藏畫廊</strong><br />手勢滑動切換 · 彌散氛圍背景</sub>
    </td>
  </tr>
</table>

---

## 立即下載與安裝

所有預先編譯的安裝包皆統一發布於 [**GitHub Releases**](https://github.com/Mr-Poole3/Koma/releases/latest)：

| 平台 | 檔案名稱 | 系統需求 | 安裝方式 |
| :--- | :--- | :--- | :--- |
| **macOS** | `Koma-macOS-arm64.dmg` | macOS 13.0+ (Apple Silicon M1/M2/M3/M4) | 點兩下 `.dmg` → 執行「双击安装 Koma」 |
| **iOS** | `Koma-iOS-unsigned.ipa` | iOS 15.0+ (iPhone / iPad) | AltStore / SideStore / Sideloadly / TrollStore / 自簽憑證安裝 |
| **Android** | `Koma-Android.apk` | Android 8.0+ (API 26+) | 下載 `.apk` 直接安裝（已簽署，免上架直接側載） |

### 1. macOS 安裝步驟

1. 前往 [Releases 最新版本](https://github.com/Mr-Poole3/Koma/releases/latest) 下載 **`Koma-macOS-arm64.dmg`**。
2. 點兩下開啟 DMG 映像檔，點兩下中央的 **「双击安装 Koma」** 即可自動完成安裝並啟動（採用本機 ad-hoc 簽署，**永不過期**）。
3. **首次開啟提示處理**：由於未經 Apple 付費公證，首次執行若提示「無法驗證開發者」，請開啟 **系統設定 → 隱私權與安全性**，於底部點選 **「仍要打開」** 即可；或於終端機執行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/Koma.app
   ```

### 2. iOS 安裝步驟

> **說明**：iOS 原生獨立 App 需透過 `.ipa` 簽署安裝（而非僅供網頁捷徑使用的 `.mobileconfig` 描述檔）。

- **方式 A（推薦 · 側載工具）**：下載 Releases 中的 **`Koma-iOS-unsigned.ipa`**，使用 [AltStore](https://altstore.io/)、[SideStore](https://sidestore.io/)、[Sideloadly](https://sideloadly.io/)、TrollStore 或個人自簽憑證簽署安裝。
- **方式 B（Xcode 實機直裝）**：將 iPhone 連接至 Mac，在儲存庫內一鍵編譯並安裝：
  ```bash
  cd Koma
  ./scripts/auto-deploy-iphone.sh
  ```

### 3. Android 安裝步驟

1. 前往 [Releases 最新版本](https://github.com/Mr-Poole3/Koma/releases/latest) 下載 **`Koma-Android.apk`**（約 4.3 MB）。
2. 在手機檔案管理員或瀏覽器下載清單中點選安裝包，依系統提示允許「安裝未知應用程式」即可完成安裝。

---

## Mac 快捷鍵與觸控式軌跡板

| 操作 | 作用 | 適用頁面 |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | 快速切換 **漫畫 / 動漫 / 歷史 / 收藏** | 全域 |
| `←` / `→` 方向鍵 | 切換上一部／下一部作品 | 歷史／收藏 3D 畫廊 |
| 觸控式軌跡板雙指左右滑動 | 依滑動距離線性跟手切換（每 150pt 切 1 張） | 歷史／收藏 3D 畫廊 |
| 點擊左右懸浮箭頭 | 切換上一部／下一部作品 | 歷史／收藏 3D 畫廊 |

---

## 從原始碼建置

### macOS & iOS（Swift）
- 環境相依：macOS（Apple Silicon）+ Xcode 26+ + [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma/Koma
xcodegen generate
./scripts/build-mac-dmg.sh
```

### Android（Kotlin + Jetpack Compose）
- 環境相依：JDK 17 + Android SDK (API 35) + Gradle 8.10+

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma
gradle -p android :app:assembleRelease
# 輸出：android/app/build/outputs/apk/release/app-release.apk
```

---

## 專案結構

```text
├── README.md / README.*.md            多語言產品介紹與使用文件（EN / JA / FR / ZH-TW / ZH-CN）
├── docs/screenshots/                  實機介面截圖
├── .github/workflows/
│   ├── build-android.yml              GitHub Actions 自動編譯簽署 Android APK
│   ├── release-koma.yml               GitHub Actions 自動建置 Mac DMG 與 iOS IPA 並發布 Release
│   └── sync-anime-feed.yml            動漫榜單與時間表資料同步工作流程
├── Koma/                              iOS & macOS 完整原生專案（Swift / UIKit / WKWebView / Mac Catalyst）
│   ├── project.yml                    XcodeGen 專案宣告
│   ├── Resources/                     圖示、啟動動畫、DMG 背景與 Info.plist
│   ├── Sources/App/                   主框架、液態玻璃導覽列、閱讀器與主題引擎
│   ├── Sources/Anime/                 Bangumi 番劇、多來源規則引擎、3D 畫廊與播放器
│   ├── Sources/Bridge/                JS 橋接、本機 KV 儲存與閱讀互動層
│   ├── Sources/Core/                  本機儲存、觸覺回饋、HTML 解析橋接與 UA 設定
│   ├── Sources/Network/               多級 CDN 節點調度與圖片快取
│   └── scripts/                       Mac DMG 封裝、iPhone 自動部署與 Release 發布腳本
└── android/                           Android 完整原生專案（Kotlin / Jetpack Compose / Media3）
    └── app/src/main/
        ├── assets/                    漫畫極簡主題 CSS 與雙模式翻頁腳本
        ├── res/                       應用程式圖示、開屏動畫與主題設定
        └── java/com/selfuse/koma/     漫畫引擎、動漫規則與嗅探、Media3 播放器、3D 畫廊
```

---

## 開源聲明與免責說明

- 本專案完全開源，所有用戶端原始碼皆位於 `Koma/` 與 `android/`，僅供個人學習、UI／架構研究與自用體驗最佳化。
- Koma 不託管任何漫畫或影片內容，所有內容皆由使用者用戶端按需即時向公開網站或使用者自行訂閱的第三方規則來源取得；作品版權歸原作者及版權方所有。
- 請勿將本專案用於任何商業散佈或侵權用途。
