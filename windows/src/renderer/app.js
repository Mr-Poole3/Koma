/* Koma Windows Renderer — Aligned with Mac Catalyst Frontend */

const TABS = ['manga', 'anime', 'history', 'favorites'];

const MANGA_REGIONS = [
  { label: '全部地区', value: 'all' },
  { label: '国漫', value: 'cn' },
  { label: '日本', value: 'jp' },
  { label: '韩国', value: 'kr' },
  { label: '欧美', value: 'en' },
];

const MANGA_GENRES = [
  { label: '全部题材', value: 'all' },
  { label: '恋爱', value: 'lianai' },
  { label: '纯爱', value: 'chunai' },
  { label: '古风', value: 'gufeng' },
  { label: '异能', value: 'yineng' },
  { label: '悬疑', value: 'xuanyi' },
  { label: '剧情', value: 'juqing' },
  { label: '科幻', value: 'kehuan' },
  { label: '奇幻', value: 'qihuan' },
  { label: '玄幻', value: 'xuanhuan' },
  { label: '穿越', value: 'chuanyue' },
  { label: '冒险', value: 'mouxian' },
  { label: '推理', value: 'tuili' },
  { label: '武侠', value: 'wuxia' },
  { label: '格斗', value: 'gedou' },
  { label: '搞笑', value: 'gaoxiao' },
  { label: '校园', value: 'xiaoyuan' },
  { label: '热血', value: 'rexue' },
];

const WEEKDAYS = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

const state = {
  init: null,
  isDarkSystem: false,
  activeTab: 'manga',

  // Manga state
  mangaMode: 'hot',
  mangaRegion: 'all',
  mangaGenre: 'all',
  isChapterMode: false,
  isPagedMode: true,
  currentMangaMeta: null,

  // Anime state
  animeMode: 'trending',
  animeLoaded: false,
  animeTrending: [],
  animeCalendar: [],
  animeWeekday: ((new Date().getDay() + 6) % 7) + 1, // 1=Mon .. 7=Sun
  animeSearchResults: null,
  currentAnime: null,
  currentSources: [],
  selectedSourceIdx: 0,
  currentRoads: [],
  selectedRoadIdx: 0,

  // Video player state
  hls: null,
  playingEpIdx: -1,

  // Library (3D Cover-Flow) state
  library: {
    mangaHistory: [],
    mangaFavorites: [],
    animeHistory: [],
    animeFavorites: [],
  },
  libraryKind: 'manga',
  cfIndex: 0,
  cfWheelLock: 0,

  // Updater state
  pendingRelease: null,
};

const $ = (id) => document.getElementById(id);

let toastTimer = null;
function showToast(msg, ms = 2600) {
  const el = $('toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.add('hidden'), ms);
}

function escapeHtml(str) {
  return String(str || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function applyTheme() {
  document.body.classList.toggle('theme-dark', state.isDarkSystem);
  const isDarkTab = state.activeTab === 'history' || state.activeTab === 'favorites';
  document.body.classList.toggle('dark-backdrop', isDarkTab);
  const effectiveDark = state.isDarkSystem || isDarkTab || state.isChapterMode;
  window.komaAPI.setTitleBarDark(effectiveDark);
}

// ==================== TAB NAVIGATION ====================
function switchTab(tab) {
  if (!TABS.includes(tab)) return;
  state.activeTab = tab;

  const idx = TABS.indexOf(tab);
  $('tab-pill-indicator').style.transform = `translateX(${idx * 72}px)`;

  document.querySelectorAll('.tab-btn').forEach((btn) => {
    const active = btn.dataset.tab === tab;
    btn.classList.toggle('active', active);
    btn.setAttribute('aria-selected', active ? 'true' : 'false');
  });

  // Switch contextual chrome controls
  $('manga-left-controls').classList.toggle('hidden', tab !== 'manga');
  $('manga-right-controls').classList.toggle('hidden', tab !== 'manga');
  $('anime-left-controls').classList.toggle('hidden', tab !== 'anime');
  $('anime-right-controls').classList.toggle('hidden', tab !== 'anime');
  $('library-left-controls').classList.toggle('hidden', tab !== 'history' && tab !== 'favorites');

  // Switch tab views
  $('view-manga').classList.toggle('active', tab === 'manga');
  $('view-anime').classList.toggle('active', tab === 'anime');
  $('view-library').classList.toggle('active', tab === 'history' || tab === 'favorites');

  if (tab !== 'manga' && state.isChapterMode) {
    setChapterMode(false);
  }

  applyTheme();

  if (tab === 'anime' && !state.animeLoaded) {
    loadAnimeData();
  }
  if (tab === 'history' || tab === 'favorites') {
    state.cfIndex = 0;
    refreshLibraryAndRender();
  }
}

// ==================== MANGA MODULE ====================
function setChapterMode(enabled) {
  state.isChapterMode = !!enabled;
  document.body.classList.toggle('chapter-mode', state.isChapterMode);
  $('chapter-exit-btn').classList.toggle('hidden', !state.isChapterMode);
  applyTheme();
}

function initMangaCategories() {
  const regionRow = $('cat-region-row');
  const genreRow = $('cat-genre-row');

  regionRow.innerHTML = MANGA_REGIONS.map(
    (r) => `<button class="cat-chip ${r.value === state.mangaRegion ? 'active' : ''}" data-region="${r.value}">${r.label}</button>`
  ).join('');

  genreRow.innerHTML = MANGA_GENRES.map(
    (g) => `<button class="cat-chip ${g.value === state.mangaGenre ? 'active' : ''}" data-genre="${g.value}">${g.label}</button>`
  ).join('');

  regionRow.addEventListener('click', (e) => {
    const btn = e.target.closest('.cat-chip');
    if (!btn) return;
    state.mangaRegion = btn.dataset.region;
    regionRow.querySelectorAll('.cat-chip').forEach((b) => b.classList.toggle('active', b === btn));
    loadMangaCategory();
  });

  genreRow.addEventListener('click', (e) => {
    const btn = e.target.closest('.cat-chip');
    if (!btn) return;
    state.mangaGenre = btn.dataset.genre;
    genreRow.querySelectorAll('.cat-chip').forEach((b) => b.classList.toggle('active', b === btn));
    loadMangaCategory();
  });
}

async function loadMangaCategory() {
  const rel = `/baozimhapp/classify?type=${encodeURIComponent(state.mangaGenre)}&region=${encodeURIComponent(state.mangaRegion)}&state=all&filter=*`;
  const url = await window.komaAPI.buildMangaUrl(rel);
  $('manga-webview').loadURL(url);
}

async function navigateMangaRelative(relPath) {
  const url = await window.komaAPI.buildMangaUrl(relPath);
  $('manga-webview').loadURL(url);
}

function injectMangaScripts(wv) {
  if (!state.init) return;
  wv.insertCSS(state.init.themeCss).catch(() => {});
  wv.insertCSS(state.init.searchHideCss).catch(() => {});
  wv.executeJavaScript(state.init.pagerJs, false).catch(() => {});
}

async function inspectCurrentMangaDetail(wv, url) {
  const m = String(url || '').match(/\/comic\/([^/?#]+)/);
  const favBtn = $('manga-fav-btn');
  if (!m || m[1] === 'chapter') {
    state.currentMangaMeta = null;
    favBtn.classList.add('hidden');
    return;
  }
  const comicId = m[1];
  try {
    const meta = await wv.executeJavaScript(`(() => {
      const titleEl = document.querySelector('.comics-detail__title') || document.querySelector('h1');
      const coverEl = document.querySelector('.comics-detail__poster img') || document.querySelector('meta[property="og:image"]');
      return {
        title: (titleEl && titleEl.textContent ? titleEl.textContent.trim() : document.title.replace(/[-_].*$/, '').trim()),
        cover: coverEl ? (coverEl.getAttribute('src') || coverEl.getAttribute('content') || '') : ''
      };
    })()`, false);
    state.currentMangaMeta = {
      comicId,
      title: (meta && meta.title) || comicId,
      cover: (meta && meta.cover) || '',
      url,
    };
    const isFav = state.library.mangaFavorites.some((x) => x.comicId === comicId);
    favBtn.classList.toggle('fav-active', isFav);
    favBtn.classList.remove('hidden');
  } catch (_) {
    favBtn.classList.add('hidden');
  }
}

function updateMangaNavChrome(wv, url) {
  const isChapter = /\/comic\/chapter\//.test(url || '');
  setChapterMode(isChapter);
  const canBack = wv.canGoBack() && !/\/baozimhapp\/homepage/.test(url || '');
  $('manga-back-btn').classList.toggle('hidden', !canBack);
  if (!isChapter) {
    inspectCurrentMangaDetail(wv, url);
  } else {
    $('manga-fav-btn').classList.add('hidden');
  }
}

function setupMangaWebview() {
  const wv = $('manga-webview');
  wv.setAttribute('partition', state.init.mangaPartition);
  wv.setAttribute('preload', state.init.mangaPreloadPath);
  wv.setAttribute('src', state.init.mangaHomeUrl);

  wv.addEventListener('dom-ready', () => {
    hostRetryCount = 0;
    $('manga-loading').classList.add('hidden');
    injectMangaScripts(wv);
    updateMangaNavChrome(wv, wv.getURL());
  });

  wv.addEventListener('did-navigate', (e) => {
    updateMangaNavChrome(wv, e.url);
  });

  wv.addEventListener('did-navigate-in-page', (e) => {
    injectMangaScripts(wv);
    updateMangaNavChrome(wv, e.url);
  });

  let hostRetryCount = 0;
  wv.addEventListener('did-fail-load', async (e) => {
    if (e.errorCode === -3) return; // aborted navigation
    if (e.isMainFrame && hostRetryCount < 1 && [-101, -105, -106, -118, -200, -201, -202].includes(e.errorCode)) {
      hostRetryCount += 1;
      try {
        const next = await window.komaAPI.switchFallbackHost();
        if (next && next.homeUrl) {
          state.init.mangaHomeUrl = next.homeUrl;
          $('manga-loading').querySelector('span').textContent = `正在切换备用节点 ${next.host}...`;
          wv.loadURL(next.homeUrl);
          return;
        }
      } catch (_) {}
    }
    if (e.isMainFrame) {
      $('manga-loading').querySelector('span').textContent = '漫画源连接超时（请检查网络/代理或点击右上角刷新重试）';
    } else {
      $('manga-loading').classList.add('hidden');
    }
  });

  wv.addEventListener('ipc-message', async (e) => {
    const channel = e.channel;
    const payload = e.args && e.args[0];

    if (channel === 'koma-call-page') {
      const target = Array.isArray(payload) ? payload[0] : payload;
      if (target) await navigateMangaRelative(String(target));
    } else if (channel === 'koma-back-page') {
      if (wv.canGoBack()) wv.goBack();
      else wv.loadURL(state.init.mangaHomeUrl);
    } else if (channel === 'koma-reader-mode') {
      state.isPagedMode = !!payload;
    } else if (channel === 'koma-go-home') {
      setChapterMode(false);
      wv.loadURL(state.init.mangaHomeUrl);
    } else if (channel === 'koma-open-search') {
      setChapterMode(false);
      $('manga-search-input').focus();
    } else if (channel === 'koma-record-history' && payload) {
      state.library = await window.komaAPI.recordMangaHistory(payload);
    }
  });

  // Left mode switcher (热门 / 分类)
  $('manga-mode-seg').addEventListener('click', (e) => {
    const btn = e.target.closest('.sub-seg-btn');
    if (!btn) return;
    const mode = btn.dataset.mangaMode;
    state.mangaMode = mode;
    $('manga-mode-seg').querySelectorAll('.sub-seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
    $('manga-category-bar').classList.toggle('hidden', mode !== 'category');
    if (mode === 'hot') {
      wv.loadURL(state.init.mangaHomeUrl);
    } else {
      loadMangaCategory();
    }
  });

  $('manga-back-btn').addEventListener('click', () => {
    if (wv.canGoBack()) wv.goBack();
    else wv.loadURL(state.init.mangaHomeUrl);
  });

  $('chapter-exit-btn').addEventListener('click', () => {
    setChapterMode(false);
    if (wv.canGoBack()) wv.goBack();
    else wv.loadURL(state.init.mangaHomeUrl);
  });

  $('manga-refresh-btn').addEventListener('click', () => {
    wv.reload();
  });

  $('manga-fav-btn').addEventListener('click', async () => {
    if (!state.currentMangaMeta) return;
    const res = await window.komaAPI.toggleMangaFavorite(state.currentMangaMeta);
    state.library = res.snapshot;
    $('manga-fav-btn').classList.toggle('fav-active', res.added);
    showToast(res.added ? '已加入漫画收藏' : '已取消漫画收藏');
  });

  $('manga-search-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const q = $('manga-search-input').value.trim();
    if (!q) return;
    await navigateMangaRelative(`/search?q=${encodeURIComponent(q)}`);
  });
}

// ==================== ANIME MODULE ====================
function initAnimeControls() {
  const wdBar = $('anime-weekday-bar');
  wdBar.innerHTML = WEEKDAYS.map(
    (label, idx) => `<button class="weekday-btn ${idx + 1 === state.animeWeekday ? 'active' : ''}" data-day="${idx + 1}">${label}</button>`
  ).join('');

  wdBar.addEventListener('click', (e) => {
    const btn = e.target.closest('.weekday-btn');
    if (!btn) return;
    state.animeWeekday = Number(btn.dataset.day);
    wdBar.querySelectorAll('.weekday-btn').forEach((b) => b.classList.toggle('active', b === btn));
    renderAnimeGrid();
  });

  $('anime-mode-seg').addEventListener('click', (e) => {
    const btn = e.target.closest('.sub-seg-btn');
    if (!btn) return;
    state.animeMode = btn.dataset.animeMode;
    state.animeSearchResults = null;
    $('anime-search-input').value = '';
    $('anime-search-clear').classList.add('hidden');
    $('anime-mode-seg').querySelectorAll('.sub-seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
    renderAnimeGrid();
  });

  $('anime-search-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    const q = $('anime-search-input').value.trim();
    if (!q) return;
    $('anime-search-clear').classList.remove('hidden');
    $('anime-status-bar').textContent = `正在搜索「${q}」...`;
    $('anime-status-bar').classList.remove('hidden');
    try {
      const list = await window.komaAPI.bangumiSearch(q);
      state.animeSearchResults = list || [];
      $('anime-status-bar').textContent = `「${q}」搜索结果（${state.animeSearchResults.length}）`;
      renderAnimeGrid();
    } catch (err) {
      $('anime-status-bar').textContent = `搜索失败：${err.message || err}`;
    }
  });

  $('anime-search-clear').addEventListener('click', () => {
    state.animeSearchResults = null;
    $('anime-search-input').value = '';
    $('anime-search-clear').classList.add('hidden');
    $('anime-status-bar').classList.add('hidden');
    renderAnimeGrid();
  });

  $('anime-retry-btn').addEventListener('click', () => loadAnimeData(true));
  $('anime-rules-btn').addEventListener('click', openRulesModal);
}

async function loadAnimeData(force = false) {
  if (state.animeLoaded && !force) return;
  $('anime-empty').classList.add('hidden');
  $('anime-grid').innerHTML = '';
  $('anime-status-bar').textContent = '正在加载国内动漫榜单...';
  $('anime-status-bar').classList.remove('hidden');

  try {
    const [trending, calendar] = await Promise.all([
      window.komaAPI.bangumiTrending(),
      window.komaAPI.bangumiCalendar(),
    ]);
    state.animeTrending = trending || [];
    state.animeCalendar = calendar || [];
    state.animeLoaded = true;
    $('anime-status-bar').classList.add('hidden');
    renderAnimeGrid();
  } catch (err) {
    $('anime-status-bar').classList.add('hidden');
    $('anime-empty-text').textContent = `加载动漫数据失败：${err.message || err}`;
    $('anime-empty').classList.remove('hidden');
  }
}

function renderAnimeGrid() {
  const grid = $('anime-grid');
  const empty = $('anime-empty');
  const wdBar = $('anime-weekday-bar');

  let items = [];
  if (state.animeSearchResults !== null) {
    wdBar.classList.add('hidden');
    items = state.animeSearchResults;
  } else if (state.animeMode === 'calendar') {
    wdBar.classList.remove('hidden');
    const dayEntry = state.animeCalendar.find((d) => Number(d.weekdayId || (d.weekday && d.weekday.id)) === state.animeWeekday);
    items = (dayEntry && dayEntry.items) || [];
  } else {
    wdBar.classList.add('hidden');
    items = state.animeTrending;
  }

  if (!items.length) {
    grid.innerHTML = '';
    $('anime-empty-text').textContent = state.animeSearchResults !== null ? '未找到相关动漫' : '暂无动漫数据';
    empty.classList.remove('hidden');
    return;
  }

  empty.classList.add('hidden');
  grid.innerHTML = items
    .map((item) => {
      const title = escapeHtml(item.nameCn || item.name);
      const sub = escapeHtml(item.name && item.name !== item.nameCn ? item.name : item.airDate || '');
      const score = item.score ? `<span class="anime-score-pill">${Number(item.score).toFixed(1)}</span>` : '';
      const poster = item.cover
        ? `<img class="anime-poster" src="${escapeHtml(item.cover)}" alt="${title}" loading="lazy" />`
        : `<div class="cf-card-fallback">${title}</div>`;
      return `
        <article class="anime-card" data-anime-id="${item.id}">
          <div class="anime-poster-wrap">${poster}${score}</div>
          <div class="anime-card-title">${title}</div>
          <div class="anime-card-sub">${sub}</div>
        </article>
      `;
    })
    .join('');

  grid.querySelectorAll('.anime-card').forEach((card, i) => {
    card.addEventListener('click', () => openAnimeDetail(items[i]));
  });
}

// ==================== ANIME DETAIL & PLAYBACK SOURCES ====================
async function openAnimeDetail(subject) {
  state.currentAnime = subject;
  state.currentSources = [];
  state.currentRoads = [];
  state.selectedSourceIdx = 0;
  state.selectedRoadIdx = 0;

  const modal = $('anime-detail-modal');
  modal.classList.remove('hidden');

  $('detail-cover').src = subject.cover || '';
  $('detail-title').textContent = subject.nameCn || subject.name || '';
  if (subject.score) {
    $('detail-score').textContent = `Bangumi ${Number(subject.score).toFixed(1)}`;
    $('detail-score').classList.remove('hidden');
  } else {
    $('detail-score').classList.add('hidden');
  }
  if (subject.airDate) {
    $('detail-date').textContent = subject.airDate;
    $('detail-date').classList.remove('hidden');
  } else {
    $('detail-date').classList.add('hidden');
  }
  $('detail-summary').textContent = subject.summary || '正在获取简介...';

  const isFav = await window.komaAPI.isAnimeFavorite(subject.id);
  $('detail-fav-btn').textContent = isFav ? '已收藏' : '收藏';

  // Enrich detail in background if summary is empty
  if (!subject.summary && subject.id) {
    window.komaAPI.bangumiDetail(subject.id).then((full) => {
      if (full && state.currentAnime && state.currentAnime.id === subject.id) {
        state.currentAnime = { ...subject, ...full };
        $('detail-summary').textContent = full.summary || '暂无简介';
        if (full.cover) $('detail-cover').src = full.cover;
      }
    }).catch(() => {});
  }

  const initialKw = subject.nameCn || subject.name || '';
  if ($('detail-search-input')) $('detail-search-input').value = initialKw;
  searchAnimeSources(initialKw);
}

async function searchAnimeSources(keyword) {
  const status = $('detail-source-status');
  const sourceTabs = $('detail-source-tabs');
  const roadTabs = $('detail-road-tabs');
  const epGrid = $('detail-episodes');

  status.textContent = '正在从国内规则源搜索片源...';
  sourceTabs.innerHTML = '';
  roadTabs.innerHTML = '';
  roadTabs.classList.add('hidden');
  epGrid.innerHTML = '';

  try {
    let rules = await window.komaAPI.rulesList();
    if (!rules || !rules.length) {
      status.textContent = '首次使用，正在同步 Kazumi 规则源...';
      rules = await window.komaAPI.rulesSync();
    }
    const enabledRuleCount = (rules || []).filter((r) => r.enabled).length;
    status.textContent = `正在并发搜索全部 ${enabledRuleCount} 条规则...`;
    const matches = await window.komaAPI.rulesSearch(keyword);
    state.currentSources = matches || [];
    if (!state.currentSources.length) {
      status.textContent = `已搜索 ${enabledRuleCount} 条规则，未匹配到「${keyword}」，可改用上方输入框搜中文名。`;
      return;
    }
    const uniqRules = new Set(state.currentSources.map((s) => (s.rule && s.rule.name) || s.ruleName)).size;
    status.textContent = `已搜索 ${enabledRuleCount} 条规则 · 命中 ${uniqRules} 个站 / ${state.currentSources.length} 条结果`;
    renderSourceTabs();
    selectSource(0);
  } catch (err) {
    status.textContent = `片源搜索失败：${err.message || err}`;
  }
}

function renderSourceTabs() {
  const container = $('detail-source-tabs');
  container.innerHTML = state.currentSources
    .map((s, i) => {
      const label = s.title || (s.items && s.items[0] && (s.items[0].title || s.items[0].name)) || '';
      const rName = (s.rule && s.rule.name) || s.ruleName || '源';
      return `<button class="source-pill ${i === state.selectedSourceIdx ? 'active' : ''}" data-idx="${i}">${escapeHtml(rName)}${label ? ' · ' + escapeHtml(label).slice(0, 14) : ''}</button>`;
    })
    .join('');

  container.querySelectorAll('.source-pill').forEach((btn) => {
    btn.addEventListener('click', () => selectSource(Number(btn.dataset.idx)));
  });
}

async function selectSource(idx) {
  state.selectedSourceIdx = idx;
  renderSourceTabs();
  const src = state.currentSources[idx];
  if (!src) return;

  const status = $('detail-source-status');
  const roadTabs = $('detail-road-tabs');
  const epGrid = $('detail-episodes');
  status.textContent = `正在解析「${src.rule.name}」剧集列表...`;
  roadTabs.classList.add('hidden');
  epGrid.innerHTML = '';

  try {
    const detailSrc = src.src || (src.items && src.items[0] && src.items[0].src) || '';
    const roads = await window.komaAPI.rulesRoads(src.rule, detailSrc);
    state.currentRoads = roads || [];
    state.selectedRoadIdx = 0;
    if (!state.currentRoads.length) {
      status.textContent = `「${src.rule.name}」暂未解析到剧集，请切换其他片源。`;
      return;
    }
    status.textContent = `「${src.rule.name}」共 ${state.currentRoads.length} 条线路`;
    renderRoadTabs();
    renderEpisodes();
  } catch (err) {
    status.textContent = `解析剧集失败：${err.message || err}`;
  }
}

function renderRoadTabs() {
  const roadTabs = $('detail-road-tabs');
  if (state.currentRoads.length <= 1) {
    roadTabs.classList.add('hidden');
    return;
  }
  roadTabs.classList.remove('hidden');
  roadTabs.innerHTML = state.currentRoads
    .map(
      (r, i) => `<button class="source-pill ${i === state.selectedRoadIdx ? 'active' : ''}" data-road="${i}">${escapeHtml(r.name)} (${r.episodes.length})</button>`
    )
    .join('');
  roadTabs.querySelectorAll('.source-pill').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.selectedRoadIdx = Number(btn.dataset.road);
      renderRoadTabs();
      renderEpisodes();
    });
  });
}

function renderEpisodes() {
  const epGrid = $('detail-episodes');
  const road = state.currentRoads[state.selectedRoadIdx];
  if (!road || !road.episodes.length) {
    epGrid.innerHTML = '';
    return;
  }
  epGrid.innerHTML = road.episodes
    .map((ep, i) => {
      const epName = ep.name || ep.title || `第 ${i + 1} 集`;
      return `<button class="ep-btn" data-ep="${i}" title="${escapeHtml(epName)}">${escapeHtml(epName)}</button>`;
    })
    .join('');

  epGrid.querySelectorAll('.ep-btn').forEach((btn) => {
    btn.addEventListener('click', () => playEpisode(Number(btn.dataset.ep)));
  });
}

// ==================== BUILT-IN HLS / MP4 VIDEO PLAYER ====================
function destroyHls() {
  if (state.hls) {
    try { state.hls.destroy(); } catch (_) {}
    state.hls = null;
  }
  const video = $('anime-video');
  video.pause();
  video.removeAttribute('src');
  video.load();
}

async function playEpisode(epIdx) {
  const road = state.currentRoads[state.selectedRoadIdx];
  const src = state.currentSources[state.selectedSourceIdx];
  if (!road || !src || !road.episodes[epIdx]) return;

  state.playingEpIdx = epIdx;
  const ep = road.episodes[epIdx];
  const epDisplayName = ep.name || ep.title || `第 ${epIdx + 1} 集`;

  const overlay = $('video-player-overlay');
  overlay.classList.remove('hidden');
  $('player-title').textContent = (state.currentAnime && (state.currentAnime.nameCn || state.currentAnime.name)) || '';
  $('player-ep-name').textContent = epDisplayName;
  $('player-prev-ep').disabled = epIdx <= 0;
  $('player-next-ep').disabled = epIdx >= road.episodes.length - 1;
  $('player-spinner').classList.remove('hidden');
  $('player-error-actions').classList.add('hidden');
  $('player-loading-text').textContent = `正在嗅探「${epDisplayName}」高清视频流...`;
  $('player-loading').classList.remove('hidden');

  destroyHls();

  // Record anime watch history
  if (state.currentAnime) {
    window.komaAPI.recordAnimeHistory({
      id: state.currentAnime.id,
      name: state.currentAnime.name,
      nameCn: state.currentAnime.nameCn,
      cover: state.currentAnime.cover,
      score: state.currentAnime.score,
      episodeName: epDisplayName,
      sourceName: src.rule.name,
    }).then((snap) => {
      state.library = snap;
    }).catch(() => {});
  }

  try {
    const result = await window.komaAPI.sniffVideo(ep.url, src.rule);
    if (!result || !result.videoUrl) {
      showPlayerError('未能解析到可播放视频流，可点击重新解析或返回切换其他源');
      return;
    }

    const video = $('anime-video');
    const url = result.videoUrl;
    const isHls = /\.m3u8(\?|$|#)/i.test(url) || url.includes('m3u8');

    if (isHls && window.Hls && window.Hls.isSupported()) {
      const hls = new window.Hls({
        enableWorker: true,
        lowLatencyMode: false,
      });
      state.hls = hls;
      hls.loadSource(url);
      hls.attachMedia(video);
      hls.on(window.Hls.Events.MANIFEST_PARSED, () => {
        $('player-loading').classList.add('hidden');
        video.playbackRate = Number($('player-speed').value) || 1;
        video.play().catch(() => {});
      });
      hls.on(window.Hls.Events.ERROR, (_e, data) => {
        if (data.fatal) {
          showPlayerError('视频流加载中断，可点击重新解析或返回切换其他线路');
        }
      });
    } else {
      video.src = url;
      video.onloadedmetadata = () => {
        $('player-loading').classList.add('hidden');
        video.playbackRate = Number($('player-speed').value) || 1;
        video.play().catch(() => {});
      };
      video.onerror = () => {
        showPlayerError('视频播放失败，可点击重新解析或返回切换其他片源');
      };
    }
  } catch (err) {
    showPlayerError(`解析失败：${err.message || err}`);
  }
}

function showPlayerError(msg) {
  $('player-spinner').classList.add('hidden');
  $('player-error-actions').classList.remove('hidden');
  $('player-loading-text').textContent = msg;
  $('player-loading').classList.remove('hidden');
}

function closeVideoPlayer() {
  destroyHls();
  $('video-player-overlay').classList.add('hidden');
  if (document.fullscreenElement) {
    document.exitFullscreen().catch(() => {});
  }
}

// ==================== 3D COVER-FLOW LIBRARY ====================
function getActiveLibraryItems() {
  const isFav = state.activeTab === 'favorites';
  if (state.libraryKind === 'manga') {
    return isFav ? state.library.mangaFavorites : state.library.mangaHistory;
  }
  return isFav ? state.library.animeFavorites : state.library.animeHistory;
}

async function refreshLibraryAndRender() {
  state.library = await window.komaAPI.getLibrary();
  renderCoverFlow();
}

function renderCoverFlow() {
  const items = getActiveLibraryItems() || [];
  const container = $('coverflow-container');
  const empty = $('library-empty');
  const bg = $('ambient-bg-image');

  if (!items.length) {
    container.classList.add('hidden');
    empty.classList.remove('hidden');
    bg.style.backgroundImage = 'none';
    const isFav = state.activeTab === 'favorites';
    const kindLabel = state.libraryKind === 'manga' ? '漫画' : '动漫';
    $('library-empty-title').textContent = isFav ? `还没有收藏的${kindLabel}` : `还没有${kindLabel}记录`;
    $('library-empty-sub').textContent = isFav
      ? `在${kindLabel}详情页点击收藏，作品会以 3D 画廊展示在这里。`
      : `阅读漫画或观看动漫后，进度会自动保存在这里。`;
    return;
  }

  empty.classList.add('hidden');
  container.classList.remove('hidden');

  if (state.cfIndex >= items.length) state.cfIndex = items.length - 1;
  if (state.cfIndex < 0) state.cfIndex = 0;

  const stage = $('coverflow-stage');
  stage.innerHTML = '';

  items.forEach((item, idx) => {
    const offset = idx - state.cfIndex;
    if (Math.abs(offset) > 3) return;

    const card = document.createElement('div');
    card.className = 'cf-card';

    const tx = offset * 170;
    const tz = -Math.abs(offset) * 140;
    const ry = offset === 0 ? 0 : offset > 0 ? -30 : 30;
    const scale = offset === 0 ? 1 : Math.max(0.74, 0.88 - Math.abs(offset) * 0.06);
    const opacity = offset === 0 ? 1 : Math.max(0.28, 0.78 - Math.abs(offset) * 0.2);

    card.style.transform = `translateX(${tx}px) translateZ(${tz}px) rotateY(${ry}deg) scale(${scale})`;
    card.style.opacity = String(opacity);
    card.style.zIndex = String(10 - Math.abs(offset));
    if (offset !== 0) {
      card.style.filter = 'brightness(0.76)';
    }

    const title = item.title || item.nameCn || item.name || '';
    if (item.cover) {
      const img = document.createElement('img');
      img.src = item.cover;
      img.alt = title;
      card.appendChild(img);
    } else {
      const fb = document.createElement('div');
      fb.className = 'cf-card-fallback';
      fb.textContent = title;
      card.appendChild(fb);
    }

    card.addEventListener('click', () => {
      if (offset === 0) openLibraryItem(item);
      else {
        state.cfIndex = idx;
        renderCoverFlow();
      }
    });

    stage.appendChild(card);
  });

  const active = items[state.cfIndex];
  const title = active.title || active.nameCn || active.name || '';
  const sub =
    state.libraryKind === 'manga'
      ? active.chapterTitle || (active.updatedAt ? new Date(active.updatedAt).toLocaleDateString() : '点击继续阅读')
      : [active.episodeName, active.sourceName].filter(Boolean).join(' · ') || '点击查看详情';

  $('cf-title').textContent = title;
  $('cf-subtitle').textContent = sub;
  $('cf-open-btn').textContent = state.libraryKind === 'manga' ? '继续阅读' : '继续观看';
  $('cf-counter').textContent = `${state.cfIndex + 1} / ${items.length}`;
  bg.style.backgroundImage = active.cover ? `url("${active.cover}")` : 'none';
}

function stepCoverFlow(delta) {
  const items = getActiveLibraryItems() || [];
  if (!items.length) return;
  const next = Math.max(0, Math.min(items.length - 1, state.cfIndex + delta));
  if (next !== state.cfIndex) {
    state.cfIndex = next;
    renderCoverFlow();
  }
}

async function openLibraryItem(item) {
  if (state.libraryKind === 'manga') {
    switchTab('manga');
    const url = item.url || (await window.komaAPI.buildMangaUrl(`/comic/${item.comicId}`));
    $('manga-webview').loadURL(url);
  } else {
    switchTab('anime');
    openAnimeDetail(item);
  }
}

async function removeActiveLibraryItem() {
  const items = getActiveLibraryItems() || [];
  const active = items[state.cfIndex];
  if (!active) return;
  const kind = state.activeTab === 'favorites' ? 'favorites' : 'history';
  if (state.libraryKind === 'manga') {
    state.library = await window.komaAPI.removeMangaItem(kind, active.comicId);
  } else {
    state.library = await window.komaAPI.removeAnimeItem(kind, active.id);
  }
  renderCoverFlow();
  showToast('已移除');
}

// ==================== RULES MANAGER MODAL ====================
async function openRulesModal() {
  $('rules-modal').classList.remove('hidden');
  await renderRulesList();
}

async function renderRulesList() {
  const rules = (await window.komaAPI.rulesList()) || [];
  const enabledCount = rules.filter((r) => r.enabled).length;
  $('rules-status').textContent = `共 ${rules.length} 条规则，已启用 ${enabledCount} 条`;

  const list = $('rules-list');
  if (!rules.length) {
    list.innerHTML = `<div class="status-hint">暂无规则，请点击右上角「同步国内规则源」。</div>`;
    return;
  }

  list.innerHTML = rules
    .map(
      (r) => `
      <div class="rule-row">
        <div>
          <div class="rule-name">${escapeHtml(r.name)}</div>
          <div class="rule-url">${escapeHtml(r.baseURL || '')}</div>
        </div>
        <input type="checkbox" class="rule-toggle" data-name="${escapeHtml(r.name)}" ${r.enabled ? 'checked' : ''} />
      </div>
    `
    )
    .join('');

  list.querySelectorAll('.rule-toggle').forEach((chk) => {
    chk.addEventListener('change', async () => {
      await window.komaAPI.rulesToggle(chk.dataset.name, chk.checked);
      await renderRulesList();
    });
  });
}

// ==================== DOMESTIC AUTO-UPDATER ====================
async function checkForUpdate(userInitiated = false) {
  if (userInitiated) showToast('正在检查国内 Gitee 更新...');
  try {
    const res = await window.komaAPI.checkUpdate(userInitiated);
    if (!res) return;
    if (res.status === 'available' && res.release) {
      state.pendingRelease = res.release;
      $('update-dot').classList.remove('hidden');
      showUpdateModal(res.release, res.currentVersion);
    } else if (userInitiated) {
      if (res.status === 'up-to-date') {
        showToast(`当前已是最新版本 v${res.currentVersion}`);
      } else if (res.status === 'error') {
        showToast(`检查更新失败：${res.error || '网络异常'}`);
      }
    }
  } catch (err) {
    if (userInitiated) showToast(`检查更新失败：${err.message || err}`);
  }
}

function showUpdateModal(release, currentVersion) {
  $('update-title').textContent = `发现新版本 ${release.tag || `v${release.version}`}`;
  $('update-version-line').textContent = `当前版本 v${currentVersion || state.init.version} → 最新版本 v${release.version}`;
  $('update-notes').textContent = release.notes || '包含稳定性修复与体验优化（国内 Gitee Releases 高速下载）。';
  $('update-progress-wrap').classList.add('hidden');
  $('update-progress-bar').style.width = '0%';
  $('update-now-btn').disabled = false;
  $('update-now-btn').textContent = '立即下载并安装';
  $('update-modal').classList.remove('hidden');
}

// ==================== KEYBOARD & GLOBAL EVENTS ====================
function bindGlobalEvents() {
  // Tab bar clicks
  $('tab-pill-bar').addEventListener('click', (e) => {
    const btn = e.target.closest('.tab-btn');
    if (btn) switchTab(btn.dataset.tab);
  });

  // Library kind switcher (漫画 / 动漫)
  $('library-kind-seg').addEventListener('click', (e) => {
    const btn = e.target.closest('.sub-seg-btn');
    if (!btn) return;
    state.libraryKind = btn.dataset.libKind;
    state.cfIndex = 0;
    $('library-kind-seg').querySelectorAll('.sub-seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
    renderCoverFlow();
  });

  // Cover-Flow controls & wheel
  $('cf-prev').addEventListener('click', () => stepCoverFlow(-1));
  $('cf-next').addEventListener('click', () => stepCoverFlow(1));
  $('cf-open-btn').addEventListener('click', () => {
    const items = getActiveLibraryItems() || [];
    if (items[state.cfIndex]) openLibraryItem(items[state.cfIndex]);
  });
  $('cf-remove-btn').addEventListener('click', removeActiveLibraryItem);

  $('coverflow-stage').addEventListener('wheel', (e) => {
    e.preventDefault();
    const now = Date.now();
    if (now - state.cfWheelLock < 180) return;
    const delta = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    if (Math.abs(delta) > 12) {
      state.cfWheelLock = now;
      stepCoverFlow(delta > 0 ? 1 : -1);
    }
  }, { passive: false });

  // Anime detail modal events
  $('anime-detail-close').addEventListener('click', () => $('anime-detail-modal').classList.add('hidden'));
  const dForm = $('detail-search-form');
  if (dForm) {
    dForm.addEventListener('submit', (e) => {
      e.preventDefault();
      const kw = ($('detail-search-input').value || '').trim();
      if (kw) searchAnimeSources(kw);
    });
  }
  $('detail-fav-btn').addEventListener('click', async () => {
    if (!state.currentAnime) return;
    const res = await window.komaAPI.toggleAnimeFavorite(state.currentAnime);
    state.library = res.snapshot;
    $('detail-fav-btn').textContent = res.added ? '已收藏' : '收藏';
    showToast(res.added ? '已加入动漫收藏' : '已取消动漫收藏');
  });

  // Rules modal events
  $('rules-modal-close').addEventListener('click', () => $('rules-modal').classList.add('hidden'));
  $('rules-sync-btn').addEventListener('click', async () => {
    const btn = $('rules-sync-btn');
    btn.disabled = true;
    btn.textContent = '同步中...';
    try {
      const res = await window.komaAPI.rulesSync();
      await renderRulesList();
      showToast(`已同步 ${res.count || 0} 条规则`);
    } catch (err) {
      showToast(`同步失败：${err.message || err}`);
    } finally {
      btn.disabled = false;
      btn.textContent = '同步国内规则源';
    }
  });
  $('rules-import-btn').addEventListener('click', async () => {
    const txt = $('rules-import-input').value.trim();
    if (!txt) return;
    try {
      await window.komaAPI.rulesImport(txt);
      $('rules-import-input').value = '';
      await renderRulesList();
      showToast('规则导入成功');
    } catch (err) {
      showToast(`导入失败：${err.message || err}`);
    }
  });

  // Video player controls
  $('player-close-btn').addEventListener('click', closeVideoPlayer);
  $('player-prev-ep').addEventListener('click', () => playEpisode(state.playingEpIdx - 1));
  $('player-next-ep').addEventListener('click', () => playEpisode(state.playingEpIdx + 1));
  $('player-speed').addEventListener('change', (e) => {
    $('anime-video').playbackRate = Number(e.target.value) || 1;
  });
  $('player-retry-btn').addEventListener('click', () => playEpisode(state.playingEpIdx));
  $('player-error-back-btn').addEventListener('click', closeVideoPlayer);

  // Updater controls
  $('check-update-btn').addEventListener('click', () => checkForUpdate(true));
  $('update-modal-close').addEventListener('click', () => $('update-modal').classList.add('hidden'));
  $('update-later-btn').addEventListener('click', () => $('update-modal').classList.add('hidden'));
  $('update-ignore-btn').addEventListener('click', async () => {
    if (state.pendingRelease) {
      await window.komaAPI.ignoreUpdate(state.pendingRelease.version);
      $('update-dot').classList.add('hidden');
    }
    $('update-modal').classList.add('hidden');
  });
  $('update-now-btn').addEventListener('click', async () => {
    if (!state.pendingRelease) return;
    const btn = $('update-now-btn');
    btn.disabled = true;
    btn.textContent = '下载中...';
    $('update-progress-wrap').classList.remove('hidden');

    const res = await window.komaAPI.downloadUpdate(state.pendingRelease);
    if (res && res.status === 'fallback-browser') {
      showToast('已打开 Gitee 发布页，请在浏览器中完成下载');
      $('update-modal').classList.add('hidden');
    } else if (res && res.status === 'error') {
      showToast(`更新下载失败：${res.error || '请重试'}`);
      btn.disabled = false;
      btn.textContent = '重试下载';
    }
  });

  window.komaAPI.onUpdateProgress((p) => {
    if (!p) return;
    if (p.percent >= 0) {
      $('update-progress-bar').style.width = `${Math.min(100, p.percent)}%`;
      const mb = (p.received / 1048576).toFixed(1);
      const totalMb = (p.total / 1048576).toFixed(1);
      $('update-progress-text').textContent = `正在下载 ${p.percent}% (${mb} MB / ${totalMb} MB)`;
    } else {
      const mb = (p.received / 1048576).toFixed(1);
      $('update-progress-text').textContent = `正在下载 (${mb} MB)...`;
    }
  });

  window.komaAPI.onThemeChanged((dark) => {
    state.isDarkSystem = !!dark;
    applyTheme();
  });

  // Global keyboard shortcuts (aligned with Mac Catalyst)
  window.addEventListener('keydown', (e) => {
    const tag = (e.target && e.target.tagName) || '';
    const isInput = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT';

    // Tab switching Ctrl+1..4 & Ctrl+U update check
    if (e.ctrlKey && !e.shiftKey && !e.altKey) {
      if (e.key === '1') { e.preventDefault(); switchTab('manga'); return; }
      if (e.key === '2') { e.preventDefault(); switchTab('anime'); return; }
      if (e.key === '3') { e.preventDefault(); switchTab('history'); return; }
      if (e.key === '4') { e.preventDefault(); switchTab('favorites'); return; }
      if (e.key.toLowerCase() === 'u') { e.preventDefault(); checkForUpdate(true); return; }
    }

    // Video player shortcuts
    if (!$('video-player-overlay').classList.contains('hidden')) {
      const video = $('anime-video');
      if (e.key === 'Escape') { e.preventDefault(); closeVideoPlayer(); return; }
      if (e.key === ' ' && !isInput) { e.preventDefault(); video.paused ? video.play() : video.pause(); return; }
      if (e.key === 'ArrowLeft') { e.preventDefault(); video.currentTime = Math.max(0, video.currentTime - 10); return; }
      if (e.key === 'ArrowRight') { e.preventDefault(); video.currentTime = Math.min(video.duration || 0, video.currentTime + 10); return; }
      if (e.key.toLowerCase() === 'f' && !isInput) { e.preventDefault(); const ov = $('video-player-overlay'); if (document.fullscreenElement) document.exitFullscreen().catch(() => {}); else ov.requestFullscreen().catch(() => {}); return; }
      return;
    }

    // Close open modals on Escape
    if (e.key === 'Escape') {
      if (!$('anime-detail-modal').classList.contains('hidden')) { $('anime-detail-modal').classList.add('hidden'); return; }
      if (!$('rules-modal').classList.contains('hidden')) { $('rules-modal').classList.add('hidden'); return; }
      if (!$('update-modal').classList.contains('hidden')) { $('update-modal').classList.add('hidden'); return; }
    }

    if (isInput) return;

    // 3D Cover-Flow arrow key navigation
    if (state.activeTab === 'history' || state.activeTab === 'favorites') {
      if (e.key === 'ArrowLeft') { e.preventDefault(); stepCoverFlow(-1); return; }
      if (e.key === 'ArrowRight') { e.preventDefault(); stepCoverFlow(1); return; }
      if (e.key === 'Enter') {
        const items = getActiveLibraryItems() || [];
        if (items[state.cfIndex]) openLibraryItem(items[state.cfIndex]);
      }
      return;
    }

    // Manga paged reader arrow keys (forwarded into <webview> __bzmhPagerNav)
    if (state.activeTab === 'manga' && state.isChapterMode && state.isPagedMode) {
      if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
        e.preventDefault();
        const dir = e.key === 'ArrowLeft' ? 'left' : 'right';
        $('manga-webview').executeJavaScript(`window.__bzmhPagerNav && window.__bzmhPagerNav('${dir}')`, false).catch(() => {});
      }
    }
  });
}

// ==================== BOOTSTRAP ====================
async function bootstrap() {
  state.init = await window.komaAPI.init();
  state.isDarkSystem = !!state.init.isDark;
  state.library = await window.komaAPI.getLibrary();

  applyTheme();
  initMangaCategories();
  initAnimeControls();
  bindGlobalEvents();
  setupMangaWebview();
  switchTab('manga');

  // Silent cold-start Gitee update check after 2.5s
  setTimeout(() => checkForUpdate(false), 2500);
}

window.addEventListener('DOMContentLoaded', bootstrap);
