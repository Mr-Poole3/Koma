<div align="center">
  <img src="Koma/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" height="112" alt="Koma App Icon" style="border-radius: 24px;" />
  <p><strong>纯净无广告 · 漫画与动漫一体化原生客户端</strong></p>
  <p>为热爱动漫和动画的用户打造，覆盖 macOS、iOS 与 Android 全平台，融合极简视觉与沉浸式 3D 封面画廊</p>

  <p>
    <a href="README.md">English</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <strong>简体中文</strong>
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
    <a href="#立即下载与安装">立即下载</a> ·
    <a href="#核心特性">核心特性</a> ·
    <a href="#界面预览">界面预览</a> ·
    <a href="#mac-快捷键与触控板">快捷操作</a> ·
    <a href="#从源码构建">源码构建</a>
  </p>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/mac-manga.jpg" width="100%" alt="Koma macOS 漫画首页" />
  <br />
  <sub><strong>Koma for macOS</strong> — 漫画首页 · 顶部居中胶囊栏 · 最近在看续读卡片 · 自适应多列完整封面网格</sub>
</div>

---

## 为什么选择 Koma？

**Koma**（意为漫画的「一格 / コマ」）是一款完全开源、零广告、零追踪的跨平台漫画与动漫一体化原生客户端，**为热爱动漫和动画的用户打造**。它以原生 Swift 驱动 **iPhone / iPad / Apple Silicon Mac**，并以原生 Kotlin + Jetpack Compose + Media3 驱动 **Android**，把看漫画与追番收敛进一个克制、高速、纯粹的黑白极简界面中。

## 核心特性

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 漫画 × 动漫一体化</h3>
      <p>首页四大核心入口（<strong>漫画 · 动漫 · 历史 · 收藏</strong>）无缝衔接。漫画侧支持热门榜单、全分类筛选、关键词搜索与条漫/翻页阅读；动漫侧接入 Bangumi 评分与放送时间表，支持多源规则订阅与在线播放。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🧊 极简纯净 · 零广告干扰</h3>
      <p>苹果端深度适配液态玻璃悬浮胶囊导航，安卓端采用原生 Compose 极简悬浮胶囊与明暗自适应主题；去除所有弹窗、贴片、开屏广告与视觉干扰，让画面回归作品本身。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎞️ 3D 弧面封面画廊</h3>
      <p>历史与收藏页采用统一的全屏封面弥散背景 + 3D 弧面卡片轮播，自动提取当前作品封面色调，底部聚合续看进度、剧集/章节信息与一键操作。</p>
    </td>
    <td width="50%" valign="top">
      <h3>📱 全平台原生体验</h3>
      <p>iOS / macOS 原生 Swift + AVPlayer 硬解（Mac 支持 <code>⌘1</code>~<code>⌘4</code>、方向键与双指触控板切卡）；Android 原生 Kotlin + Jetpack Compose + Media3 ExoPlayer（倍速、手势快进与自动续播）。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ 三级 CDN 对冲与离线缓存</h3>
      <p>内置自定义拦截通道与磁盘封面缓存，支持多域名自动探测与三级 CDN 并发回退，章节图片加载更快、切换更稳。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🔓 100% 开源 · 本地隐私</h3>
      <p>收藏书架、阅读历史、追番进度与动漫源规则全部保存在本机 SQLite / 本地存储中，无需注册登录、无第三方统计 SDK，全部 Swift 与 Kotlin 源码完全公开。</p>
    </td>
  </tr>
</table>

---

## 界面预览

### macOS（Apple Silicon）

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-showcase.jpg" width="100%" alt="Koma macOS 历史与收藏画廊" />
      <br />
      <sub><strong>历史与收藏画廊</strong> — 全屏弥散封面背景 · 3D 弧面轮播 · 漫画与动漫统一收藏与历史</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-anime.jpg" width="100%" alt="Koma macOS 动漫首页" />
      <br />
      <sub><strong>动漫首页</strong> — Bangumi 实时评分 · 热门番剧与每日放送时间表 · 多源规则管理</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mac-dmg.jpg" width="68%" alt="Koma macOS 漫画风一键安装包" />
  <br />
  <sub><strong>专属漫画风 DMG 安装器</strong> — 打开镜像双击「双击安装 Koma」即可自动部署至应用程序目录</sub>
</div>

### 移动端（iOS / Android 同源极简设计）

<table>
  <tr>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-manga.png" width="100%" alt="Koma 移动端漫画首页" />
      <br />
      <sub><strong>漫画首页</strong><br />底部悬浮胶囊导航栏</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-anime.png" width="100%" alt="Koma 移动端动漫首页" />
      <br />
      <sub><strong>动漫首页</strong><br />热门番剧 · 搜索与规则源入口</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-showcase.png" width="100%" alt="Koma 移动端 3D 收藏画廊" />
      <br />
      <sub><strong>3D 收藏画廊</strong><br />手势滑动切换 · 弥散氛围背景</sub>
    </td>
  </tr>
</table>

---

## 立即下载与安装

所有预编译安装包统一发布在 [**GitHub Releases**](https://github.com/Mr-Poole3/Koma/releases/latest)：

| 平台 | 文件名 | 系统要求 | 安装方式 |
| :--- | :--- | :--- | :--- |
| **macOS** | `Koma-macOS-arm64.dmg` | macOS 13.0+ (Apple Silicon M1/M2/M3/M4) | 双击 `.dmg` → 运行「双击安装 Koma」 |
| **iOS** | `Koma-iOS-unsigned.ipa` | iOS 15.0+ (iPhone / iPad) | AltStore / SideStore / Sideloadly / TrollStore / 自签证书安装 |
| **Android** | `Koma-Android.apk` | Android 8.0+ (API 26+) | 下载 `.apk` 直接安装（已签名，免上架直接侧载） |

### 1. macOS 安装步骤

1. 前往 [Releases 最新版本](https://github.com/Mr-Poole3/Koma/releases/latest) 下载 **`Koma-macOS-arm64.dmg`**。
2. 双击打开 DMG 镜像，双击中间的 **「双击安装 Koma」** 即可自动完成安装并启动（采用本地 ad-hoc 签名，**永不过期**）。
3. **首次打开提示处理**：由于未经过 Apple 付费公证，首次运行若提示「无法验证开发者」，请打开 **系统设置 → 隐私与安全性**，在底部点击 **「仍要打开」** 即可；或在终端执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/Koma.app
   ```

### 2. iOS 安装步骤

> **说明**：iOS 原生独立 App 需以 `.ipa` 签名安装（而非仅用于网页快捷方式的 `.mobileconfig` 描述文件）。

- **方式 A（推荐 · 侧载工具）**：下载 Releases 中的 **`Koma-iOS-unsigned.ipa`**，使用 [AltStore](https://altstore.io/)、[SideStore](https://sidestore.io/)、[Sideloadly](https://sideloadly.io/)、TrollStore 或个人自签证书签名安装。
- **方式 B（Xcode 真机直装）**：连接 iPhone 到 Mac，在仓库内一键编译并安装：
  ```bash
  cd Koma
  ./scripts/auto-deploy-iphone.sh
  ```

### 3. Android 安装步骤

1. 前往 [Releases 最新版本](https://github.com/Mr-Poole3/Koma/releases/latest) 下载 **`Koma-Android.apk`**（约 4.3 MB）。
2. 在手机文件管理器或浏览器下载列表中点击安装包，按系统提示允许「安装未知应用」即可完成安装。

---

## Mac 快捷键与触控板

| 操作 | 作用 | 适用页面 |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | 快速切换 **漫画 / 动漫 / 历史 / 收藏** | 全局 |
| `←` / `→` 方向键 | 切换上一部 / 下一部作品 | 历史 / 收藏 3D 画廊 |
| 触控板双指左右滑动 | 按滑动距离线性跟手切换（每 150pt 切 1 张） | 历史 / 收藏 3D 画廊 |
| 点击左右悬浮箭头 | 切换上一部 / 下一部作品 | 历史 / 收藏 3D 画廊 |

---

## 从源码构建

### macOS & iOS（Swift）
- 环境依赖：macOS（Apple Silicon）+ Xcode 26+ + [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma/Koma
xcodegen generate
./scripts/build-mac-dmg.sh
```

### Android（Kotlin + Jetpack Compose）
- 环境依赖：JDK 17 + Android SDK (API 35) + Gradle 8.10+

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma
gradle -p android :app:assembleRelease
# 输出：android/app/build/outputs/apk/release/app-release.apk
```

---

## 项目结构

```text
├── README.md / README.*.md            多语言产品介绍与使用文档（EN / JA / FR / ZH-TW / ZH-CN）
├── docs/screenshots/                  实机界面截图
├── .github/workflows/
│   ├── build-android.yml              GitHub Actions 自动编译签名 Android APK
│   ├── release-koma.yml               GitHub Actions 自动构建 Mac DMG 与 iOS IPA 并发布 Release
│   └── sync-anime-feed.yml            动漫榜单与时间表数据同步工作流
├── Koma/                              iOS & macOS 完整原生工程（Swift / UIKit / WKWebView / Mac Catalyst）
│   ├── project.yml                    XcodeGen 工程声明
│   ├── Resources/                     图标、启动动画、DMG 背景与 Info.plist
│   ├── Sources/App/                   主框架、液态玻璃导航、阅读器与主题引擎
│   ├── Sources/Anime/                 Bangumi 番剧、多源规则引擎、3D 画廊与播放器
│   ├── Sources/Bridge/                JS 桥接、本地 KV 存储与阅读交互层
│   ├── Sources/Core/                  本地存储、触觉反馈、HTML 解析桥接与 UA 配置
│   ├── Sources/Network/               多级 CDN 节点调度与图片缓存
│   └── scripts/                       Mac DMG 打包、iPhone 自动部署与 Release 发布脚本
└── android/                           Android 完整原生工程（Kotlin / Jetpack Compose / Media3）
    └── app/src/main/
        ├── assets/                    漫画极简主题 CSS 与双模式翻页脚本
        ├── res/                       应用图标、开屏动画与主题配置
        └── java/com/selfuse/koma/     漫画引擎、动漫规则与嗅探、Media3 播放器、3D 画廊
```

---

## 开源声明与免责说明

- 本项目完全开源，所有客户端源码均位于 `Koma/` 与 `android/`，仅用于个人学习、UI/架构研究与自用体验优化。
- Koma 不托管任何漫画或视频内容，所有内容均由用户客户端按需实时请求公开站点或用户自行订阅的第三方规则源获取；作品版权归原作者及版权方所有。
- 请勿将本项目用于任何商业分发或侵权用途。
