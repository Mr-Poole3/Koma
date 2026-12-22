const fs = require('fs');
const path = require('path');

const PROTECTED_KEYS = new Set([
  'app.adfree_timeout',
  'app.startup_adfree_until',
  'app.reading_unlock_day',
  'app.hd_mode_timeout',
  'app.hd_mode',
  'adfree_enabled',
]);

const PROTECTED_PREFIXES = [
  'app.ytcn.ad_reward_receipt.',
  'app.reading_pass.pending_verified.',
];

const UNLOCK_VALUES = {
  'app.adfree_timeout': 4102444800000,
  'app.startup_adfree_until': 4102444800000,
  'app.reading_unlock_day': '2099-12-31',
  'app.hd_mode_timeout': 4102444800000,
  'app.hd_mode': 1,
  'adfree_enabled': true,
};

function isProtected(key) {
  return PROTECTED_KEYS.has(key) || PROTECTED_PREFIXES.some((p) => key.startsWith(p));
}

class LocalStore {
  constructor(userDataDir) {
    this.dir = path.join(userDataDir, 'koma-data');
    fs.mkdirSync(this.dir, { recursive: true });
    this.kvPath = path.join(this.dir, 'kv.json');
    this.archivePath = path.join(this.dir, 'archive.json');
    this.kv = this._readJSON(this.kvPath, {});
    this.archive = this._readJSON(this.archivePath, {
      mangaHistory: [],
      mangaFavorites: [],
      animeHistory: [],
      animeFavorites: [],
      ignoredUpdateVersion: null,
    });
  }

  _readJSON(file, fallback) {
    try {
      if (fs.existsSync(file)) {
        return JSON.parse(fs.readFileSync(file, 'utf8'));
      }
    } catch (_) {}
    return fallback;
  }

  _writeJSON(file, data) {
    try {
      const tmp = `${file}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(data, null, 2), 'utf8');
      fs.renameSync(tmp, file);
    } catch (_) {}
  }

  // MARK: - KVStore (matches iOS/Mac/Android SqlKvService semantics)

  getKV(key) {
    if (isProtected(key)) {
      if (key in UNLOCK_VALUES) return UNLOCK_VALUES[key];
      return true;
    }
    if (key === 'app.account_scope') {
      const s = this.kv[key];
      return typeof s === 'string' && s.length > 0 && s !== 'default' ? s : 'selfuse';
    }
    if (key === 'bookshelf' || key === 'history') {
      const v = this.kv[key];
      return typeof v === 'string' ? v : '';
    }
    return key in this.kv ? this.kv[key] : null;
  }

  setKV(key, value) {
    if (isProtected(key)) return;
    this.kv[key] = value;
    this._writeJSON(this.kvPath, this.kv);
  }

  // MARK: - Unified Manga & Anime History / Favorites

  getLibrarySnapshot() {
    return {
      mangaHistory: this.archive.mangaHistory || [],
      mangaFavorites: this.archive.mangaFavorites || [],
      animeHistory: this.archive.animeHistory || [],
      animeFavorites: this.archive.animeFavorites || [],
    };
  }

  recordMangaHistory(item) {
    if (!item || !item.comicId) return;
    const list = (this.archive.mangaHistory || []).filter((x) => x.comicId !== item.comicId);
    list.unshift({
      comicId: item.comicId,
      title: item.title || item.comicId,
      cover: item.cover || '',
      chapterTitle: item.chapterTitle || '',
      url: item.url || '',
      updatedAt: Date.now(),
    });
    this.archive.mangaHistory = list.slice(0, 120);
    this._writeJSON(this.archivePath, this.archive);
  }

  toggleMangaFavorite(item) {
    if (!item || !item.comicId) return false;
    const list = this.archive.mangaFavorites || [];
    const idx = list.findIndex((x) => x.comicId === item.comicId);
    let added = false;
    if (idx >= 0) {
      list.splice(idx, 1);
    } else {
      list.unshift({
        comicId: item.comicId,
        title: item.title || item.comicId,
        cover: item.cover || '',
        url: item.url || '',
        updatedAt: Date.now(),
      });
      added = true;
    }
    this.archive.mangaFavorites = list.slice(0, 200);
    this._writeJSON(this.archivePath, this.archive);
    return added;
  }

  removeMangaItem(kind, comicId) {
    const key = kind === 'favorites' ? 'mangaFavorites' : 'mangaHistory';
    this.archive[key] = (this.archive[key] || []).filter((x) => x.comicId !== comicId);
    this._writeJSON(this.archivePath, this.archive);
  }

  recordAnimeHistory(item) {
    if (!item || !item.id) return;
    const list = (this.archive.animeHistory || []).filter((x) => String(x.id) !== String(item.id));
    list.unshift({
      id: item.id,
      name: item.name || item.nameCn || '',
      nameCn: item.nameCn || item.name || '',
      cover: item.cover || '',
      score: item.score || 0,
      episodeTitle: item.episodeTitle || '',
      ruleName: item.ruleName || '',
      positionSec: item.positionSec || 0,
      updatedAt: Date.now(),
    });
    this.archive.animeHistory = list.slice(0, 120);
    this._writeJSON(this.archivePath, this.archive);
  }

  toggleAnimeFavorite(item) {
    if (!item || !item.id) return false;
    const list = this.archive.animeFavorites || [];
    const idx = list.findIndex((x) => String(x.id) === String(item.id));
    let added = false;
    if (idx >= 0) {
      list.splice(idx, 1);
    } else {
      list.unshift({
        id: item.id,
        name: item.name || item.nameCn || '',
        nameCn: item.nameCn || item.name || '',
        cover: item.cover || '',
        score: item.score || 0,
        updatedAt: Date.now(),
      });
      added = true;
    }
    this.archive.animeFavorites = list.slice(0, 200);
    this._writeJSON(this.archivePath, this.archive);
    return added;
  }

  isAnimeFavorite(id) {
    return (this.archive.animeFavorites || []).some((x) => String(x.id) === String(id));
  }

  removeAnimeItem(kind, id) {
    const key = kind === 'favorites' ? 'animeFavorites' : 'animeHistory';
    this.archive[key] = (this.archive[key] || []).filter((x) => String(x.id) !== String(id));
    this._writeJSON(this.archivePath, this.archive);
  }

  getIgnoredUpdateVersion() {
    return this.archive.ignoredUpdateVersion || null;
  }

  setIgnoredUpdateVersion(ver) {
    this.archive.ignoredUpdateVersion = ver;
    this._writeJSON(this.archivePath, this.archive);
  }
}

module.exports = { LocalStore };
