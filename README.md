<div align="center">
  <img src="Koma/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" height="112" alt="Koma App Icon" style="border-radius: 24px;" />
  <p><strong>Pure & Ad-Free · All-in-One Native Manga & Anime Client</strong></p>
  <p>Built for manga and anime enthusiasts across macOS, iOS, and Android, pairing minimalist design with an immersive 3D cover gallery</p>

  <p>
    <strong>English</strong> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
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
    <a href="#download-and-installation">Download</a> ·
    <a href="#key-features">Features</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#macos-shortcuts-and-trackpad">Shortcuts</a> ·
    <a href="#build-from-source">Build from Source</a>
  </p>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/mac-manga.jpg" width="100%" alt="Koma macOS Manga Home" />
  <br />
  <sub><strong>Koma for macOS</strong> — Manga Home · Centered Top Capsule Bar · Continue Reading Cards · Adaptive Multi-Column Full-Cover Grid</sub>
</div>

---

## Why Koma?

**Koma** (named after the Japanese *koma* / コマ, meaning a single manga panel) is a 100% open-source, zero-ad, zero-tracking cross-platform native manga and anime client **built for manga and anime fans**. Powered by native Swift on **iPhone, iPad, and Apple Silicon Mac** and native Kotlin + Jetpack Compose + Media3 on **Android**, it brings manga reading and anime watching together inside a restrained, fast, monochrome minimalist interface.

## Key Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 Unified Manga × Anime</h3>
      <p>Four core destinations (<strong>Manga · Anime · History · Favorites</strong>) flow seamlessly together. Browse trending charts, full genre filters, keyword search, and vertical-scroll or paged reading for manga; track Bangumi ratings and daily airing schedules with multi-source rule subscriptions and online playback for anime.</p>
    </td>
    <td width="50%" valign="top">
      <h3>🧊 Minimalist & Zero Ads</h3>
      <p>Apple platforms feature Liquid Glass floating capsule navigation, while Android uses a native Compose minimalist floating capsule with adaptive light/dark themes. All pop-ups, pre-roll banners, splash ads, and visual clutter are removed so the artwork takes center stage.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎞️ 3D Curved Cover Gallery</h3>
      <p>History and Favorites share a full-screen diffused cover backdrop with a 3D curved card carousel that extracts dominant colors from the active cover and surfaces resume progress, episode/chapter info, and one-tap actions below.</p>
    </td>
    <td width="50%" valign="top">
      <h3>📱 Truly Native Across Platforms</h3>
      <p>Native Swift + AVPlayer hardware decoding on iOS/macOS (with <code>⌘1</code>–<code>⌘4</code>, arrow keys, and two-finger trackpad swipes on Mac); native Kotlin + Jetpack Compose + Media3 ExoPlayer on Android (playback speed, gesture seeking, and auto-resume).</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ 3-Tier CDN Hedging & Offline Cache</h3>
      <p>Built-in custom request interception and disk cover caching with automatic multi-domain probing and 3-tier concurrent CDN fallback for faster chapter loading and smoother page turns.</p>
    </td>
    <td width="50%" valign="top">
      <h3>🔓 100% Open Source & Local Privacy</h3>
      <p>Favorites, reading history, anime progress, and source rules live entirely in local SQLite / on-device storage. No account required, no third-party analytics SDKs, and every line of Swift and Kotlin code is open.</p>
    </td>
  </tr>
</table>

---

## Screenshots

### macOS (Apple Silicon)

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-showcase.jpg" width="100%" alt="Koma macOS History and Favorites Gallery" />
      <br />
      <sub><strong>History & Favorites Gallery</strong> — Full-Screen Diffused Cover Backdrop · 3D Curved Carousel · Unified Manga & Anime Shelf</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-anime.jpg" width="100%" alt="Koma macOS Anime Home" />
      <br />
      <sub><strong>Anime Home</strong> — Live Bangumi Ratings · Trending Shows & Daily Airing Schedule · Multi-Source Rule Manager</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mac-dmg.jpg" width="68%" alt="Koma macOS Manga-Style One-Click DMG Installer" />
  <br />
  <sub><strong>Custom Manga-Style DMG Installer</strong> — Open the disk image and double-click "双击安装 Koma" (Install Koma) to deploy directly into Applications</sub>
</div>

### Mobile (Unified Minimalist Design for iOS & Android)

<table>
  <tr>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-manga.png" width="100%" alt="Koma Mobile Manga Home" />
      <br />
      <sub><strong>Manga Home</strong><br />Floating Bottom Capsule Bar</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-anime.png" width="100%" alt="Koma Mobile Anime Home" />
      <br />
      <sub><strong>Anime Home</strong><br />Trending Anime · Search & Source Rules</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-showcase.png" width="100%" alt="Koma Mobile 3D Favorites Gallery" />
      <br />
      <sub><strong>3D Favorites Gallery</strong><br />Swipe Navigation · Ambient Cover Glow</sub>
    </td>
  </tr>
</table>

---

## Download and Installation

All prebuilt installers are published on [**GitHub Releases**](https://github.com/Mr-Poole3/Koma/releases/latest):

| Platform | File | Requirements | How to Install |
| :--- | :--- | :--- | :--- |
| **macOS** | `Koma-macOS-arm64.dmg` | macOS 13.0+ (Apple Silicon M1/M2/M3/M4) | Open `.dmg` → run `"双击安装 Koma"` |
| **iOS** | `Koma-iOS-unsigned.ipa` | iOS 15.0+ (iPhone / iPad) | Sideload via AltStore / SideStore / Sideloadly / TrollStore / self-signing |
| **Android** | `Koma-Android.apk` | Android 8.0+ (API 26+) | Download `.apk` and install directly (pre-signed for sideloading) |

### 1. macOS

1. Download **`Koma-macOS-arm64.dmg`** from the [latest Release](https://github.com/Mr-Poole3/Koma/releases/latest).
2. Open the DMG and double-click **`双击安装 Koma`** in the center to install and launch automatically (locally ad-hoc signed, **never expires**).
3. **First-launch Gatekeeper prompt**: Because the app is not notarized with a paid Apple Developer account, if macOS says the developer cannot be verified, open **System Settings → Privacy & Security** and click **Open Anyway**, or run in Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Koma.app
   ```

### 2. iOS

> **Note**: As a standalone native iOS app, Koma must be signed and installed as an `.ipa` (not a `.mobileconfig` web-clip profile).

- **Option A (Recommended · Sideloading)**: Download **`Koma-iOS-unsigned.ipa`** from Releases and sign/install it with [AltStore](https://altstore.io/), [SideStore](https://sidestore.io/), [Sideloadly](https://sideloadly.io/), TrollStore, or your own signing certificate.
- **Option B (Direct Xcode Deploy)**: Connect your iPhone to a Mac and build/install directly from the repo:
  ```bash
  cd Koma
  ./scripts/auto-deploy-iphone.sh
  ```

### 3. Android

1. Download **`Koma-Android.apk`** (~4.3 MB) from the [latest Release](https://github.com/Mr-Poole3/Koma/releases/latest).
2. Open the APK from your file manager or browser downloads and allow "Install unknown apps" when prompted.

---

## macOS Shortcuts and Trackpad

| Action | Behavior | Scope |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | Switch between **Manga / Anime / History / Favorites** | Global |
| `←` / `→` Arrow Keys | Switch to previous / next title | History & Favorites 3D Gallery |
| Two-finger horizontal trackpad swipe | Smooth linear card switching (1 card per 150pt) | History & Favorites 3D Gallery |
| Click left / right floating arrows | Switch to previous / next title | History & Favorites 3D Gallery |

---

## Build from Source

### macOS & iOS (Swift)
- Requirements: macOS (Apple Silicon) + Xcode 26+ + [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma/Koma
xcodegen generate
./scripts/build-mac-dmg.sh
```

### Android (Kotlin + Jetpack Compose)
- Requirements: JDK 17 + Android SDK (API 35) + Gradle 8.10+

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma
gradle -p android :app:assembleRelease
# Output: android/app/build/outputs/apk/release/app-release.apk
```

---

## Project Structure

```text
├── README.md / README.*.md            Multilingual documentation (EN / JA / FR / ZH-TW / ZH-CN)
├── docs/screenshots/                  On-device screenshots
├── .github/workflows/
│   ├── build-android.yml              GitHub Actions workflow to build and sign Android APK
│   ├── release-koma.yml               GitHub Actions workflow to build Mac DMG & iOS IPA and publish Releases
│   └── sync-anime-feed.yml            Anime rankings & airing schedule data sync workflow
├── Koma/                              Full native iOS & macOS project (Swift / UIKit / WKWebView / Mac Catalyst)
│   ├── project.yml                    XcodeGen project specification
│   ├── Resources/                     App icons, launch animation, DMG background & Info.plist
│   ├── Sources/App/                   App shell, Liquid Glass navigation, reader & theme engine
│   ├── Sources/Anime/                 Bangumi anime feed, multi-source rule engine, 3D gallery & player
│   ├── Sources/Bridge/                JS bridge, local KV store & reader interaction layer
│   ├── Sources/Core/                  Local storage, haptics, HTML parsing bridge & UA config
│   ├── Sources/Network/               Multi-tier CDN routing & image caching
│   └── scripts/                       Mac DMG packaging, iPhone auto-deploy & Release scripts
└── android/                           Full native Android project (Kotlin / Jetpack Compose / Media3)
    └── app/src/main/
        ├── assets/                    Minimalist manga CSS theme & dual-mode paging scripts
        ├── res/                       App icons, splash animation & theme resources
        └── java/com/selfuse/koma/     Manga engine, anime rules & sniffer, Media3 player, 3D gallery
```

---

## Open Source Notice & Disclaimer

- This project is completely open source, with all client source code located under `Koma/` and `android/`. It is intended strictly for personal learning, UI/architecture research, and self-hosted reading/watching convenience.
- Koma does not host any manga or video content. All content is fetched on demand directly by the user's client from public websites or third-party rule sources subscribed to by the user. All copyrights belong to their respective authors and rights holders.
- Do not use this project for commercial distribution or copyright infringement.
