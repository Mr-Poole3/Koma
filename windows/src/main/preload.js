const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('komaAPI', {
  init: () => ipcRenderer.invoke('app:init'),
  setTitleBarDark: (isDark) => ipcRenderer.send('ui:set-titlebar-dark', isDark),
  onThemeChanged: (cb) => ipcRenderer.on('theme:changed', (_e, dark) => cb(dark)),

  probeHost: () => ipcRenderer.invoke('host:probe'),
  buildMangaUrl: (relPath) => ipcRenderer.invoke('host:build-url', relPath),
  switchFallbackHost: () => ipcRenderer.invoke('host:switch-fallback'),

  kvGet: (key) => ipcRenderer.invoke('kv:get', key),
  kvSet: (key, value) => ipcRenderer.invoke('kv:set', key, value),

  getLibrary: () => ipcRenderer.invoke('library:get'),
  recordMangaHistory: (item) => ipcRenderer.invoke('library:record-manga-history', item),
  toggleMangaFavorite: (item) => ipcRenderer.invoke('library:toggle-manga-fav', item),
  removeMangaItem: (kind, comicId) => ipcRenderer.invoke('library:remove-manga', kind, comicId),
  recordAnimeHistory: (item) => ipcRenderer.invoke('library:record-anime-history', item),
  toggleAnimeFavorite: (item) => ipcRenderer.invoke('library:toggle-anime-fav', item),
  isAnimeFavorite: (id) => ipcRenderer.invoke('library:is-anime-fav', id),
  removeAnimeItem: (kind, id) => ipcRenderer.invoke('library:remove-anime', kind, id),

  bangumiTrending: () => ipcRenderer.invoke('bangumi:trending'),
  bangumiCalendar: () => ipcRenderer.invoke('bangumi:calendar'),
  bangumiSearch: (q) => ipcRenderer.invoke('bangumi:search', q),
  bangumiDetail: (id) => ipcRenderer.invoke('bangumi:detail', id),

  rulesList: () => ipcRenderer.invoke('rules:list'),
  rulesSync: () => ipcRenderer.invoke('rules:sync'),
  rulesToggle: (name, enabled) => ipcRenderer.invoke('rules:toggle', name, enabled),
  rulesImport: (jsonText) => ipcRenderer.invoke('rules:import', jsonText),
  rulesSearch: (keyword) => ipcRenderer.invoke('rules:search', keyword),
  rulesRoads: (rule, itemSrc) => ipcRenderer.invoke('rules:roads', rule, itemSrc),

  sniffVideo: (pageUrl, rule) => ipcRenderer.invoke('sniffer:sniff', pageUrl, rule),

  checkUpdate: (userInitiated) => ipcRenderer.invoke('updater:check', userInitiated),
  ignoreUpdate: (version) => ipcRenderer.invoke('updater:ignore', version),
  downloadUpdate: (release) => ipcRenderer.invoke('updater:download', release),
  onUpdateProgress: (cb) => ipcRenderer.on('updater:progress', (_e, p) => cb(p)),

  openExternal: (url) => ipcRenderer.invoke('shell:open-external', url),
});
