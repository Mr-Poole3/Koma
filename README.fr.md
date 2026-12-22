<div align="center">
  <img src="Koma/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="112" height="112" alt="Koma App Icon" style="border-radius: 24px;" />
  <p><strong>Pur & Sans Publicité · Client Natif Tout-en-Un Mangas & Animes</strong></p>
  <p>Conçu pour les passionnés de mangas et d'animes sur macOS, iOS et Android, alliant design minimaliste et galerie de couvertures 3D immersive</p>

  <p>
    <a href="README.md">English</a> ·
    <a href="README.ja.md">日本語</a> ·
    <strong>Français</strong> ·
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
    <a href="#téléchargement-et-installation">Téléchargement</a> ·
    <a href="#fonctionnalités">Fonctionnalités</a> ·
    <a href="#aperçu">Aperçu</a> ·
    <a href="#raccourcis-et-trackpad-macos">Raccourcis</a> ·
    <a href="#compiler-depuis-les-sources">Compiler</a>
  </p>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/mac-manga.jpg" width="100%" alt="Koma macOS Accueil Mangas" />
  <br />
  <sub><strong>Koma pour macOS</strong> — Accueil Mangas · Barre capsule centrée · Cartes « Reprendre la lecture » · Grille adaptative multi-colonnes</sub>
</div>

---

## Pourquoi choisir Koma ?

**Koma** (du japonais *koma* / コマ, désignant une case de manga) est un client natif multiplateforme pour mangas et animes, 100 % open source, sans publicité et sans suivi, **conçu pour les amoureux de mangas et d'animation**. Propulsé par Swift natif sur **iPhone, iPad et Mac Apple Silicon** et par Kotlin + Jetpack Compose + Media3 sur **Android**, il réunit lecture de mangas et suivi d'animes dans une interface minimaliste en noir et blanc, rapide et épurée.

## Fonctionnalités

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 Mangas × Animes unifiés</h3>
      <p>Quatre onglets essentiels (<strong>Mangas · Animes · Historique · Favoris</strong>) s'enchaînent naturellement. Côté mangas : classements, filtres complets par catégorie, recherche par mot-clé et lecture verticale ou page par page. Côté animes : notes et calendrier de diffusion Bangumi, abonnements multi-sources par règles et lecture en ligne.</p>
    </td>
    <td width="50%" valign="top">
      <h3>🧊 Minimalisme pur & zéro publicité</h3>
      <p>Navigation par capsule flottante Liquid Glass sur Apple, et capsule flottante minimaliste Compose avec thème clair/sombre adaptatif sur Android. Fenêtres pop-up, bannières, écrans publicitaires et distractions visuelles sont totalement supprimés pour laisser toute la place aux œuvres.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎞️ Galerie de couvertures 3D incurvée</h3>
      <p>L'Historique et les Favoris partagent un fond diffus plein écran assorti d'un carrousel de cartes 3D incurvé qui extrait automatiquement la palette de la couverture active et affiche en bas la progression, le chapitre/épisode et les actions rapides.</p>
    </td>
    <td width="50%" valign="top">
      <h3>📱 Expérience native sur chaque plateforme</h3>
      <p>Swift natif + décodage matériel AVPlayer sur iOS/macOS (avec <code>⌘1</code>–<code>⌘4</code>, touches fléchées et balayage à deux doigts sur trackpad sur Mac) ; Kotlin natif + Jetpack Compose + Media3 ExoPlayer sur Android (vitesse de lecture, avance gestuelle et reprise automatique).</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>⚡ Redondance CDN à 3 niveaux & cache hors ligne</h3>
      <p>Interception réseau dédiée et cache disque des couvertures avec détection multi-domaines automatique et bascule CDN concurrente sur 3 niveaux pour charger les chapitres plus vite et tourner les pages sans accroc.</p>
    </td>
    <td width="50%" valign="top">
      <h3>🔓 100 % open source & confidentialité locale</h3>
      <p>Favoris, historique de lecture, suivi d'animes et règles de sources restent stockés localement (SQLite / stockage de l'appareil). Aucun compte requis, aucun SDK analytique tiers, et l'intégralité du code Swift et Kotlin est publique.</p>
    </td>
  </tr>
</table>

---

## Aperçu

### macOS (Apple Silicon)

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-showcase.jpg" width="100%" alt="Koma macOS Galerie Historique et Favoris" />
      <br />
      <sub><strong>Galerie Historique & Favoris</strong> — Fond diffus plein écran · Carrousel 3D incurvé · Mangas et animes réunis</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/mac-anime.jpg" width="100%" alt="Koma macOS Accueil Animes" />
      <br />
      <sub><strong>Accueil Animes</strong> — Notes Bangumi en temps réel · Animes populaires & planning quotidien · Gestion multi-sources</sub>
    </td>
  </tr>
</table>

<div align="center">
  <img src="docs/screenshots/mac-dmg.jpg" width="68%" alt="Installateur DMG style manga Koma macOS" />
  <br />
  <sub><strong>Installateur DMG style manga</strong> — Ouvrez l'image disque et double-cliquez sur « 双击安装 Koma » (Installer Koma) pour installer automatiquement dans Applications</sub>
</div>

### Mobile (Design minimaliste unifié iOS & Android)

<table>
  <tr>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-manga.png" width="100%" alt="Koma Mobile Accueil Mangas" />
      <br />
      <sub><strong>Accueil Mangas</strong><br />Barre capsule flottante en bas</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-anime.png" width="100%" alt="Koma Mobile Accueil Animes" />
      <br />
      <sub><strong>Accueil Animes</strong><br />Tendances · Recherche & sources</sub>
    </td>
    <td width="33.3%" align="center">
      <img src="docs/screenshots/ios-showcase.png" width="100%" alt="Koma Mobile Galerie Favoris 3D" />
      <br />
      <sub><strong>Galerie Favoris 3D</strong><br />Navigation gestuelle · Halo de couverture</sub>
    </td>
  </tr>
</table>

---

## Téléchargement et installation

Tous les installeurs précompilés sont disponibles dans [**GitHub Releases**](https://github.com/Mr-Poole3/Koma/releases/latest) :

| Plateforme | Fichier | Prérequis | Méthode d'installation |
| :--- | :--- | :--- | :--- |
| **macOS** | `Koma-macOS-arm64.dmg` | macOS 13.0+ (Apple Silicon M1/M2/M3/M4) | Ouvrir le `.dmg` → lancer « 双击安装 Koma » |
| **iOS** | `Koma-iOS-unsigned.ipa` | iOS 15.0+ (iPhone / iPad) | Sideload via AltStore / SideStore / Sideloadly / TrollStore / certificat personnel |
| **Android** | `Koma-Android.apk` | Android 8.0+ (API 26+) | Télécharger l'`.apk` et installer directement (déjà signé) |

### 1. Installation sur macOS

1. Téléchargez **`Koma-macOS-arm64.dmg`** depuis la [dernière release](https://github.com/Mr-Poole3/Koma/releases/latest).
2. Ouvrez l'image DMG puis double-cliquez sur **« 双击安装 Koma »** au centre pour installer et lancer l'application automatiquement (signature locale ad-hoc, **sans expiration**).
3. **Alerte au premier lancement** : l'application n'étant pas notariée via un compte Apple Developer payant, si macOS indique que le développeur ne peut pas être vérifié, ouvrez **Réglages Système → Confidentialité et sécurité** et cliquez sur **Ouvrir quand même**, ou exécutez dans le Terminal :
   ```bash
   xattr -dr com.apple.quarantine /Applications/Koma.app
   ```

### 2. Installation sur iOS

> **Remarque** : s'agissant d'une application iOS native autonome, l'installation nécessite de signer le fichier `.ipa` (et non un profil web `.mobileconfig`).

- **Méthode A (Recommandée · Outil de sideload)** : téléchargez **`Koma-iOS-unsigned.ipa`** depuis Releases, puis signez et installez-le avec [AltStore](https://altstore.io/), [SideStore](https://sidestore.io/), [Sideloadly](https://sideloadly.io/), TrollStore ou votre certificat personnel.
- **Méthode B (Déploiement direct via Xcode)** : connectez votre iPhone à un Mac et lancez le script de déploiement :
  ```bash
  cd Koma
  ./scripts/auto-deploy-iphone.sh
  ```

### 3. Installation sur Android

1. Téléchargez **`Koma-Android.apk`** (~4,3 Mo) depuis la [dernière release](https://github.com/Mr-Poole3/Koma/releases/latest).
2. Ouvrez l'APK depuis votre gestionnaire de fichiers ou vos téléchargements et autorisez l'option « Installer des applis inconnues » si demandée.

---

## Raccourcis et trackpad macOS

| Action | Effet | Contexte |
| :--- | :--- | :--- |
| `⌘1` / `⌘2` / `⌘3` / `⌘4` | Basculer entre **Mangas / Animes / Historique / Favoris** | Global |
| Touches fléchées `←` / `→` | Passer au titre précédent / suivant | Galerie 3D Historique & Favoris |
| Balayage horizontal à deux doigts (trackpad) | Défilement linéaire fluide (1 carte tous les 150 pt) | Galerie 3D Historique & Favoris |
| Clic sur les flèches flottantes gauche / droite | Passer au titre précédent / suivant | Galerie 3D Historique & Favoris |

---

## Compiler depuis les sources

### macOS & iOS (Swift)
- Prérequis : macOS (Apple Silicon) + Xcode 26+ + [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma/Koma
xcodegen generate
./scripts/build-mac-dmg.sh
```

### Android (Kotlin + Jetpack Compose)
- Prérequis : JDK 17 + Android SDK (API 35) + Gradle 8.10+

```bash
git clone https://github.com/Mr-Poole3/Koma.git
cd Koma
gradle -p android :app:assembleRelease
# Sortie : android/app/build/outputs/apk/release/app-release.apk
```

---

## Structure du projet

```text
├── README.md / README.*.md            Documentation multilingue (EN / JA / FR / ZH-TW / ZH-CN)
├── docs/screenshots/                  Captures d'écran sur appareil
├── .github/workflows/
│   ├── build-android.yml              Compilation et signature automatiques de l'APK Android (GitHub Actions)
│   ├── release-koma.yml               Compilation automatique du DMG Mac & de l'IPA iOS et publication Release
│   └── sync-anime-feed.yml            Synchronisation des classements et plannings d'animes
├── Koma/                              Projet natif complet iOS & macOS (Swift / UIKit / WKWebView / Mac Catalyst)
│   ├── project.yml                    Spécification du projet XcodeGen
│   ├── Resources/                     Icônes, animation de lancement, fond DMG et Info.plist
│   ├── Sources/App/                   Coque principale, navigation Liquid Glass, lecteur et moteur de thème
│   ├── Sources/Anime/                 Flux Bangumi, moteur de règles multi-sources, galerie 3D et lecteur vidéo
│   ├── Sources/Bridge/                Pont JS, stockage KV local et couche d'interaction de lecture
│   ├── Sources/Core/                  Stockage local, retours haptiques, pont HTML et configuration UA
│   ├── Sources/Network/               Routage CDN multi-niveaux et cache d'images
│   └── scripts/                       Scripts de packaging DMG, déploiement iPhone et publication Release
└── android/                           Projet natif complet Android (Kotlin / Jetpack Compose / Media3)
    └── app/src/main/
        ├── assets/                    CSS minimaliste pour mangas et scripts de pagination double mode
        ├── res/                       Icônes, animation de démarrage et ressources de thème
        └── java/com/selfuse/koma/     Moteur mangas, règles & sniffer animes, lecteur Media3, galerie 3D
```

---

## Licence open source et avertissement

- Ce projet est entièrement open source : tout le code source client se trouve dans `Koma/` et `android/`. Il est destiné exclusivement à l'apprentissage personnel, à la recherche UI/architecture et à l'usage personnel.
- Koma n'héberge aucun manga ni aucune vidéo. Tous les contenus sont récupérés à la demande directement par le client de l'utilisateur depuis des sites publics ou des sources tierces configurées par ses soins. Les droits d'auteur appartiennent intégralement aux auteurs et ayants droit respectifs.
- N'utilisez pas ce projet à des fins de distribution commerciale ou d'atteinte au droit d'auteur.
