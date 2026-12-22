<div align="center">
  <img src="Koma/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" height="112" alt="Koma App Icon" style="border-radius: 24px;" />
  <p><strong>広告なし・ピュア設計 · 漫画＆アニメ統合ネイティブクライアント</strong></p>
  <p>漫画とアニメを愛するすべての人のために。macOS・iOS・Android に対応し、ミニマルな視覚表現と没入感あふれる 3D カバーギャラリーを融合</p>

  <p>
    <a href="README.md">English</a> ·
    <strong>日本語</strong> ·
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
    <a href="#ダウンロードとインストール">ダウンロード</a> ·
    <a href="#主な機能">主な機能</a> ·
    <a href="#スクリーンショット">スクリーンショット</a> ·
    <a href="#macos-ショートカットとトラックパッド">ショートカット</a> ·
    <a href="#ソースからビルド">ソースからビルド</a>
  </p>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/mac-manga.jpg" width="100%" alt="Koma macOS 漫画ホーム" />
  <br />
  <sub><strong>Koma for macOS</strong> — 漫画ホーム · 上部中央カプセルバー · 続きを読むカード · アダプティブ多列フルカバーグリッド</sub>
</div>

---

## なぜ Koma なのか？

**Koma**（漫画の「一コマ」に由来）は、完全オープンソース・広告ゼロ・トラッキングゼロのクロスプラットフォーム漫画＆アニメ統合ネイティブクライアントです。**iPhone / iPad / Apple Silicon Mac** はネイティブ Swift で、**Android** はネイティブ Kotlin + Jetpack Compose + Media3 で構築されており、漫画の閲覧とアニメ視聴を洗練された高速・モノクロミニマル UI に集約しました。

## 主な機能

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 漫画 × アニメの一体化</h3>
      <p>4 つの主要タブ（<strong>漫画 · アニメ · 履歴 · お気に入り</strong>）をシームレスに行き来可能。漫画では人気ランキング、ジャンル絞り込み、キーワード検索、縦スクロール／ページめくり閲覧に対応。アニメでは Bangumi の評価・放送スケジュール連携に加え、複数ソースのルール購読とオンライン再生に対応しています。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🧊 ミニマル＆完全広告ゼロ</h3>
      <p>Apple 端末では Liquid Glass のフローティングカプセルナビゲーションに最適化し、Android ではネイティブ Compose のミニマルカプセルとライト／ダーク自動追従テーマを採用。ポップアップやバナー、起動時広告などあらゆる視覚ノイズを排除し、作品そのものに集中できます。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎞️ 3D カーブカバーギャラリー</h3>
      <p>履歴とお気に入り画面には、フルスクリーン拡散カバー背景と 3D 曲面カードカルーセルを統一採用。表示中作品の表紙カラーを自動抽出し、下部に視聴／閲覧の続きや話数情報、ワンタップ操作を集約します。</p>
    </td>
    <td width="50%" valign="top">
      <h3>📱 全プラットフォームでネイティブ体験</h3>
      <p>iOS / macOS はネイティブ Swift + AVPlayer ハードウェアデコード（Mac は <code>⌘1</code>〜<code>⌘4</code>、矢印キー、トラックパッド 2 本指スワイプに対応）。Android はネイティブ Kotlin + Jetpack Compose + Media3 ExoPlayer（倍速再生、ジェスチャー早送り、自動レジューム対応）。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ 3 段階 CDN ヘッジ＆オフラインキャッシュ</h3>
      <p>独自インターセプト経路とディスク表紙キャッシュを内蔵。複数ドメインの自動探索と 3 段階 CDN 並列フォールバックにより、チャプター画像の読み込みをより速く、ページ切り替えをより安定させます。</p>
    </td>
    <td width="50%" valign="top">
      <h3>🔓 100% オープンソース＆ローカルプライバシー</h3>
      <p>お気に入り本棚、閲覧履歴、視聴進捗、アニメソースルールはすべて端末内の SQLite / ローカルストレージに保存。アカウント登録不要、サードパーティ分析 SDK なし、Swift・Kotlin の全ソースコードを公開しています。</p>
    </td>
  </tr>
</table>

---

## スクリーンショット

### macOS（Apple Silicon）

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-showcase.jpg" width="100%" alt="Koma macOS 履歴・お気に入りギャラリー" />
      <br />
      <sub><strong>履歴＆お気に入りギャラリー</strong> — フルスクリーン拡散カバー背景 · 3D 曲面カルーセル · 漫画とアニメを統一管理</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-anime.jpg" width="100%" alt="Koma macOS アニメホーム" />
      <br />
      <sub><strong>アニメホーム</strong> — Bangumi リアルタイム評価 · 人気アニメ＆曜日別放送スケジュール · マルチソースルール管理</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mac-dmg.jpg" width="68%" alt="Koma macOS 漫画風ワンクリック DMG インストーラー" />
  <br />
  <sub><strong>専用漫画風 DMG インストーラー</strong> — イメージを開き「双击安装 Koma」をダブルクリックするだけで Applications へ自動配置</sub>
</div>

### モバイル（iOS / Android 共通ミニマルデザイン）

<table>
  <tr>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-manga.png" width="100%" alt="Koma モバイル漫画ホーム" />
      <br />
      <sub><strong>漫画ホーム</strong><br />下部フローティングカプセルバー</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-anime.png" width="100%" alt="Koma モバイルアニメホーム" />
      <br />
      <sub><strong>アニメホーム</strong><br />人気アニメ · 検索＆ソースルール入口</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-showcase.png" width="100%" alt="Koma モバイル 3D お気に入りギャラリー" />
      <br />
      <sub><strong>3D お気に入りギャラリー</strong><br />スワイプ切替 · 表紙カラー拡散背景</sub>
    </td>
  </tr>
</table>

---

## ダウンロードとインストール

ビルド済みインストーラーはすべて [**GitHub Releases**](https://github.com/Mr-Poole3/Koma/releases/latest) で配布しています：

| プラットフォーム | ファイル名 | 動作要件 | インストール方法 |
| :--- | :--- | :--- | :--- |
| **macOS** | `Koma-macOS-arm64.dmg` | macOS 13.0+ (Apple Silicon M1/M2/M3/M4) | `.dmg` を開く → 「双击安装 Koma」を実行 |
| **iOS** | `Koma-iOS-unsigned.ipa` | iOS 15.0+ (iPhone / iPad) | AltStore / SideStore / Sideloadly / TrollStore / 自己署名で導入 |
| **Android** | `Koma-Android.apk` | Android 8.0+ (API 26+) | `.apk` をダウンロードして直接インストール（署名済み・サイドロード対応） |

### 1. macOS へのインストール

1. [最新リリース](https://github.com/Mr-Poole3/Koma/releases/latest) から **`Koma-macOS-arm64.dmg`** をダウンロードします。
2. DMG を開き、中央の **「双击安装 Koma」** をダブルクリックすると自動インストール＆起動します（ローカル ad-hoc 署名のため**有効期限なし**）。
3. **初回起動時の警告への対処**：Apple の有料公証を経ていないため、初回起動時に「開発元を検証できない」と表示された場合は、**システム設定 → プライバシーとセキュリティ** の下部から **「このまま開く」** をクリックするか、ターミナルで以下を実行してください：
   ```bash
   xattr -dr com.apple.quarantine /Applications/Koma.app
   ```

### 2. iOS へのインストール

> **補足**：ネイティブ独立 iOS アプリのため、Web クリップ用の `.mobileconfig` ではなく `.ipa` を署名してインストールする必要があります。

- **方法 A（推奨・サイドロードツール）**：Releases から **`Koma-iOS-unsigned.ipa`** をダウンロードし、[AltStore](https://altstore.io/)、[SideStore](https://sidestore.io/)、[Sideloadly](https://sideloadly.io/)、TrollStore、または個人証明書で署名インストールします。
- **方法 B（Xcode 実機ダイレクト導入）**：iPhone を Mac に接続し、リポジトリ内からワンコマンドでビルド＆インストールします：
  ```bash
  cd Koma
  ./scripts/auto-deploy-iphone.sh
  ```

### 3. Android へのインストール

1. [最新リリース](https://github.com/Mr-Poole3/Koma/releases/latest) から **`Koma-Android.apk`**（約 4.3 MB）をダウンロードします。
2. ファイルマネージャーまたはブラウザのダウンロード一覧から APK をタップし、「提供元不明のアプリのインストール」を許可して完了します。

---

## macOS ショートカットとトラックパッド

| 操作 | 動作 | 対象画面 |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | **漫画 / アニメ / 履歴 / お気に入り**を瞬時に切替 | グローバル |
| `←` / `→` 矢印キー | 前／次の作品へ切替 | 履歴・お気に入り 3D ギャラリー |
| トラックパッド 2 本指左右スワイプ | スワイプ距離に応じてリニア切替（150pt ごとに 1 枚） | 履歴・お気に入り 3D ギャラリー |
| 左右フローティング矢印をクリック | 前／次の作品へ切替 | 履歴・お気に入り 3D ギャラリー |

---

## ソースからビルド

### macOS & iOS（Swift）
- 必要環境：macOS（Apple Silicon）+ Xcode 26+ + [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma/Koma
xcodegen generate
./scripts/build-mac-dmg.sh
```

### Android（Kotlin + Jetpack Compose）
- 必要環境：JDK 17 + Android SDK (API 35) + Gradle 8.10+

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma
gradle -p android :app:assembleRelease
# 出力先：android/app/build/outputs/apk/release/app-release.apk
```

---

## プロジェクト構成

```text
├── README.md / README.*.md            多言語ドキュメント（EN / JA / FR / ZH-TW / ZH-CN）
├── docs/screenshots/                  実機スクリーンショット
├── .github/workflows/
│   ├── build-android.yml              GitHub Actions による Android APK 自動ビルド＆署名
│   ├── release-koma.yml               GitHub Actions による Mac DMG・iOS IPA 自動ビルド＆リリース公開
│   └── sync-anime-feed.yml            アニメランキング＆放送スケジュール同期ワークフロー
├── Koma/                              iOS & macOS ネイティブプロジェクト（Swift / UIKit / WKWebView / Mac Catalyst）
│   ├── project.yml                    XcodeGen プロジェクト定義
│   ├── Resources/                     アプリアイコン、起動画面アニメーション、DMG 背景、Info.plist
│   ├── Sources/App/                   メインシェル、Liquid Glass ナビゲーション、リーダー、テーマエンジン
│   ├── Sources/Anime/                 Bangumi アニメ、マルチソースルールエンジン、3D ギャラリー、プレイヤー
│   ├── Sources/Bridge/                JS ブリッジ、ローカル KV ストレージ、閲覧インタラクション層
│   ├── Sources/Core/                  ローカル保存、ハプティクス、HTML 解析ブリッジ、UA 設定
│   ├── Sources/Network/               多段 CDN ルーティング＆画像キャッシュ
│   └── scripts/                       Mac DMG 作成、iPhone 自動デプロイ、リリース用スクリプト
└── android/                           Android ネイティブプロジェクト（Kotlin / Jetpack Compose / Media3）
    └── app/src/main/
        ├── assets/                    ミニマル漫画テーマ CSS・デュアルモードページめくりスクリプト
        ├── res/                       アプリアイコン、スプラッシュアニメーション、テーマ設定
        └── java/com/selfuse/koma/     漫画エンジン、アニメルール＆スニッファー、Media3 プレイヤー、3D ギャラリー
```

---

## オープンソース表記および免責事項

- 本プロジェクトは完全オープンソースであり、すべてのクライアントソースコードは `Koma/` および `android/` に格納されています。個人の学習、UI／アーキテクチャ研究、および個人利用の体験向上のみを目的としています。
- Koma は漫画や動画コンテンツを一切ホストしません。すべてのコンテンツはユーザー自身のクライアントから公開サイトまたはユーザーが購読したサードパーティ製ルールソースへオンデマンドで取得されます。各作品の著作権は原作者および権利者に帰属します。
- 本プロジェクトを商業配布や著作権侵害の目的で使用しないでください。
