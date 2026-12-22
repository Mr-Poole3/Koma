const path = require('path');
const fs = require('fs');
const { app, BrowserWindow, ipcMain, session, shell, nativeTheme } = require('electron');
const { LocalStore } = require('./store');
const crypto = require('crypto');
const { HostResolver, USER_AGENT, REFERER, buildMangaHeaders, makeDeviceCode } = require('./host-resolver');
const { BangumiService } = require('./bangumi');
const { AnimeRuleManager } = require('./anime-rules');
const { sniffVideoUrl } = require('./video-sniffer');
const { WindowsUpdater } = require('./updater');

// Disable Chromium TLS 1.3 Post-Quantum Kyber (oversized ClientHello) & QUIC
// which cause ssl_client_socket_impl net_error -101 (ERR_CONNECTION_RESET) on China ISPs/middleboxes.
app.commandLine.appendSwitch('disable-features', 'PostQuantumKyber,TLS13EarlyData,UseDnsHttpsSvcbAlpn');
app.commandLine.appendSwitch('disable-quic');

const MANGA_PARTITION = 'persist:koma-manga';
const AD_HOST_RE = /(googlesyndication|doubleclick|googleadservices|googletagmanager|google-analytics|analytics\.google|fonts\.googleapis|fonts\.gstatic|facebook\.net|connect\.facebook|cloudflareinsights|sentry\.io|adnxs|popads|exoclick|juicyads|trafficjunky|baozimh.*\/ads|cnzz\.com|51\.la|hm\.baidu\.com)/i;
const MANGA_HOST_RE = /(baozimh\.com|bzmgapp\.com|bzcdn\.net|baozicdn\.com|linkdatas\.com|bzmanga\.com)/i;
const REWRITE_BARE_HOST_RE = /^https?:\/\/(ioscn\.baozimh\.com|ioscn\.bzmgapp\.com)(\/.*)?$/i;

let mainWindow = null;
let store = null;
let hostResolver = null;
let bangumi = null;
let ruleManager = null;
let updater = null;
let cachedDeviceId = null;

function getOrCreateDeviceId() {
  if (cachedDeviceId) return cachedDeviceId;
  let id = store ? store.getKV('koma.device_id') : null;
  if (!id || typeof id !== 'string') {
    id = crypto.randomUUID().toUpperCase();
    if (store) store.setKV('koma.device_id', id);
  }
  cachedDeviceId = id;
  return id;
}

// Dynamic playback header override so HLS/MP4 requests from <video>/hls.js carry required Referer
const activeStreamHeaders = new Map();
let lastActiveStreamMeta = null;
const STREAM_SEG_RE = /\.(m3u8|ts|m4s|mp4|flv|key|aac)(\?|#|$)/i;

function configureSessions() {
  // 1. Manga WebView partition: inject headers, neutralize ads, rewrite bzcover/bzmhimg schemes if any
  const mangaSes = session.fromPartition(MANGA_PARTITION);

  mangaSes.webRequest.onBeforeRequest((details, callback) => {
    const url = details.url || '';
    if (AD_HOST_RE.test(url)) {
      return callback({ cancel: true });
    }
    // Rewrite bare ioscn.baozimh.com / ioscn.bzmgapp.com sub-resources to active ioscn1 host
    // (mirrors PageLoader.swift on macOS/iOS; bare ioscn.* gets WAF/TCP-reset -101).
    const bareMatch = url.match(REWRITE_BARE_HOST_RE);
    if (bareMatch) {
      const targetHost = (hostResolver && hostResolver.currentHost) || 'ioscn1.baozimh.com';
      return callback({ redirectURL: `https://${targetHost}${bareMatch[2] || ''}` });
    }
    callback({});
  });

  mangaSes.webRequest.onBeforeSendHeaders((details, callback) => {
    const headers = { ...details.requestHeaders };
    if (MANGA_HOST_RE.test(details.url)) {
      const deviceId = getOrCreateDeviceId();
      const tsid = (store && store.getKV('TSID')) || '';
      const sigHeaders = buildMangaHeaders(deviceId, tsid);
      for (const [k, v] of Object.entries(sigHeaders)) {
        headers[k] = v;
      }
    }
    callback({ requestHeaders: headers });
  });

  // 2. Default session (renderer): inject Referer/UA for Bangumi covers & sniffed anime HLS streams
  session.defaultSession.webRequest.onBeforeSendHeaders((details, callback) => {
    const headers = { ...details.requestHeaders };
    const url = details.url || '';
    if (url.includes('bgm.tv') || url.includes('lain.bgm.tv')) {
      headers['Referer'] = 'https://bgm.tv/';
    } else if (/^https?:\/\//i.test(url) && !url.includes('gitee.com')) {
      let matched = null;
      for (const [origin, meta] of activeStreamHeaders.entries()) {
        if (url.startsWith(origin) || (meta.host && url.includes(meta.host))) {
          matched = meta;
          break;
        }
      }
      if (!matched && lastActiveStreamMeta && STREAM_SEG_RE.test(url)) {
        matched = lastActiveStreamMeta;
      }
      if (matched) {
        if (matched.referer) headers['Referer'] = matched.referer;
        if (matched.userAgent) headers['User-Agent'] = matched.userAgent;
      }
    }
    callback({ requestHeaders: headers });
  });

  // Bypass missing CORS headers on third-party video CDNs for hls.js (matches native AVPlayer on macOS)
  session.defaultSession.webRequest.onHeadersReceived((details, callback) => {
    const url = details.url || '';
    const isStream =
      /^https?:\/\//i.test(url) &&
      (STREAM_SEG_RE.test(url) || Array.from(activeStreamHeaders.keys()).some((o) => url.startsWith(o)));
    if (!isStream) return callback({});
    const respHeaders = { ...(details.responseHeaders || {}) };
    delete respHeaders['access-control-allow-origin'];
    delete respHeaders['Access-Control-Allow-Origin'];
    delete respHeaders['access-control-allow-headers'];
    delete respHeaders['Access-Control-Allow-Headers'];
    respHeaders['Access-Control-Allow-Origin'] = ['*'];
    respHeaders['Access-Control-Allow-Headers'] = ['*'];
    callback({ responseHeaders: respHeaders });
  });
}

function getTitleBarOverlayColors(isDark) {
  return {
    color: '#00000000',
    symbolColor: isDark ? '#F5F5F7' : '#111113',
    height: 36,
  };
}

function createWindow() {
  const isDark = nativeTheme.shouldUseDarkColors;
  mainWindow = new BrowserWindow({
    width: 1200,
    height: 780,
    minWidth: 720,
    minHeight: 540,
    backgroundColor: isDark ? '#0E0E10' : '#FAFAFA',
    icon: path.join(__dirname, '../../assets/icon.png'),
    titleBarStyle: 'hidden',
    titleBarOverlay: getTitleBarOverlayColors(isDark),
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      webviewTag: true,
      sandbox: false,
    },
  });

  mainWindow.loadFile(path.join(__dirname, '../renderer/index.html'));

  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (url && url.startsWith('http')) {
      shell.openExternal(url);
    }
    return { action: 'deny' };
  });

  nativeTheme.on('updated', () => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      const dark = nativeTheme.shouldUseDarkColors;
      mainWindow.setTitleBarOverlay(getTitleBarOverlayColors(dark));
      mainWindow.webContents.send('theme:changed', dark);
    }
  });
}

function registerIPC() {
  // App & theme
  ipcMain.handle('app:init', async () => {
    const assetsDir = path.join(__dirname, '../../assets');
    return {
      version: app.getVersion() || '1.0.0',
      isDark: nativeTheme.shouldUseDarkColors,
      mangaHomeUrl: hostResolver.homeURL(),
      mangaHost: hostResolver.currentHost,
      mangaPreloadPath: `file://${path.join(__dirname, 'manga-preload.js').replace(/\\/g, '/')}`,
      mangaPartition: MANGA_PARTITION,
      themeCss: fs.readFileSync(path.join(assetsDir, 'koma_theme.css'), 'utf8'),
      searchHideCss: fs.readFileSync(path.join(assetsDir, 'koma_search_hide.css'), 'utf8'),
      pagerJs: fs.readFileSync(path.join(assetsDir, 'chapter_pager.js'), 'utf8'),
    };
  });

  ipcMain.on('ui:set-titlebar-dark', (_e, isDark) => {
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.setTitleBarOverlay(getTitleBarOverlayColors(!!isDark));
    }
  });

  ipcMain.handle('host:probe', async () => {
    const host = await hostResolver.probeAndPick(getOrCreateDeviceId());
    return { host, homeUrl: hostResolver.homeURL() };
  });

  ipcMain.handle('host:build-url', (_e, relPath) => hostResolver.pageURL(relPath));
  ipcMain.handle('host:switch-fallback', () => {
    if (hostResolver.pageHosts.length > 1) {
      const next = hostResolver.pageHosts.find((h) => h !== hostResolver.currentHost);
      if (next) hostResolver.currentHost = next;
    }
    return { host: hostResolver.currentHost, homeUrl: hostResolver.homeURL() };
  });

  // KVStore (sync + async for manga webview preload)
  ipcMain.on('kv:get-sync', (e, key) => {
    e.returnValue = store.getKV(key);
  });
  ipcMain.handle('kv:get', (_e, key) => store.getKV(key));
  ipcMain.handle('kv:set', (_e, key, value) => {
    store.setKV(key, value);
    return true;
  });

  // Unified Library (Manga & Anime History / Favorites)
  ipcMain.handle('library:get', () => store.getLibrarySnapshot());
  ipcMain.handle('library:record-manga-history', (_e, item) => {
    store.recordMangaHistory(item);
    return store.getLibrarySnapshot();
  });
  ipcMain.handle('library:toggle-manga-fav', (_e, item) => {
    const added = store.toggleMangaFavorite(item);
    return { added, snapshot: store.getLibrarySnapshot() };
  });
  ipcMain.handle('library:remove-manga', (_e, kind, comicId) => {
    store.removeMangaItem(kind, comicId);
    return store.getLibrarySnapshot();
  });
  ipcMain.handle('library:record-anime-history', (_e, item) => {
    store.recordAnimeHistory(item);
    return store.getLibrarySnapshot();
  });
  ipcMain.handle('library:toggle-anime-fav', (_e, item) => {
    const added = store.toggleAnimeFavorite(item);
    return { added, snapshot: store.getLibrarySnapshot() };
  });
  ipcMain.handle('library:is-anime-fav', (_e, id) => store.isAnimeFavorite(id));
  ipcMain.handle('library:remove-anime', (_e, kind, id) => {
    store.removeAnimeItem(kind, id);
    return store.getLibrarySnapshot();
  });

  // Bangumi Anime APIs
  ipcMain.handle('bangumi:trending', () => bangumi.fetchTrending());
  ipcMain.handle('bangumi:calendar', () => bangumi.fetchCalendar());
  ipcMain.handle('bangumi:search', (_e, q) => bangumi.searchSubjects(q));
  ipcMain.handle('bangumi:detail', (_e, id) => bangumi.fetchSubjectDetail(id));

  // KazumiRules Engine
  ipcMain.handle('rules:list', () => ruleManager.getRules());
  ipcMain.handle('rules:sync', () => ruleManager.syncRemoteRules());
  ipcMain.handle('rules:toggle', (_e, name, enabled) => ruleManager.setRuleEnabled(name, enabled));
  ipcMain.handle('rules:import', (_e, jsonText) => ruleManager.importCustomRule(jsonText));
  ipcMain.handle('rules:search', (_e, keyword) => ruleManager.searchAllEnabled(keyword));
  ipcMain.handle('rules:roads', (_e, rule, itemSrc) => ruleManager.fetchRoads(rule, itemSrc));

  // Video Sniffer
  ipcMain.handle('sniffer:sniff', async (_e, pageUrl, rule) => {
    const result = await sniffVideoUrl(pageUrl, rule || {});
    if (result && result.videoUrl) {
      try {
        const u = new URL(result.videoUrl);
        const meta = {
          host: u.host,
          referer: result.referer || '',
          userAgent: result.userAgent || '',
        };
        activeStreamHeaders.set(u.origin, meta);
        lastActiveStreamMeta = meta;
      } catch (_) {}
    }
    return result;
  });

  // Domestic Auto-Updater (Gitee Releases)
  ipcMain.handle('updater:check', (_e, userInitiated) => updater.checkForUpdate(!!userInitiated));
  ipcMain.handle('updater:ignore', (_e, version) => {
    store.setIgnoredUpdateVersion(version);
    return true;
  });
  ipcMain.handle('updater:download', async (_e, release) => {
    return await updater.downloadAndInstall(release, (progress) => {
      if (mainWindow && !mainWindow.isDestroyed()) {
        mainWindow.webContents.send('updater:progress', progress);
      }
    });
  });

  ipcMain.handle('shell:open-external', (_e, url) => {
    if (url && typeof url === 'string') shell.openExternal(url);
  });
}

app.whenReady().then(() => {
  store = new LocalStore(app.getPath('userData'));
  hostResolver = new HostResolver();
  bangumi = new BangumiService(app.getPath('userData'));
  ruleManager = new AnimeRuleManager(app.getPath('userData'));
  updater = new WindowsUpdater(store);

  configureSessions();
  registerIPC();
  createWindow();

  // Probe fastest BaoziMH entry host in background
  hostResolver.probeAndPick(getOrCreateDeviceId()).catch(() => {});

  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
