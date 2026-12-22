const fs = require('fs');
const path = require('path');

const GITEE_OWNER = 'Cooper31';
const GITEE_REPO = 'koma-anime-feed';
const UA = 'Koma-Windows/1.0 (https://github.com/Mr-Poole3/Koma)';

function getNetFetch() {
  try {
    const { net } = require('electron');
    if (net && typeof net.fetch === 'function') return net.fetch.bind(net);
  } catch (_) {}
  return globalThis.fetch;
}

class BangumiService {
  constructor(userDataDir) {
    this.cacheDir = path.join(userDataDir, 'koma-bangumi-cache');
    fs.mkdirSync(this.cacheDir, { recursive: true });
  }

  _readCache(name) {
    try {
      const f = path.join(this.cacheDir, name);
      if (fs.existsSync(f)) return JSON.parse(fs.readFileSync(f, 'utf8'));
    } catch (_) {}
    return null;
  }

  _writeCache(name, data) {
    try {
      fs.writeFileSync(path.join(this.cacheDir, name), JSON.stringify(data), 'utf8');
    } catch (_) {}
  }

  async _fetchJSON(url, timeoutMs = 12000) {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), timeoutMs);
    try {
      const res = await getNetFetch()(url, {
        headers: { 'User-Agent': UA, Accept: 'application/json' },
        signal: ac.signal,
      });
      if (!res.ok) return null;
      return await res.json();
    } catch (_) {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }

  async _fetchGiteeJSON(filename) {
    const apiUrl = `https://gitee.com/api/v5/repos/${GITEE_OWNER}/${GITEE_REPO}/contents/${filename}?ref=master`;
    const apiObj = await this._fetchJSON(apiUrl, 10000);
    if (apiObj && typeof apiObj.content === 'string') {
      try {
        const decoded = Buffer.from(apiObj.content, 'base64').toString('utf8');
        return JSON.parse(decoded);
      } catch (_) {}
    }
    const rawUrl = `https://gitee.com/${GITEE_OWNER}/${GITEE_REPO}/raw/master/${filename}`;
    return await this._fetchJSON(rawUrl, 10000);
  }

  _normalizeSubject(row) {
    const s = row && typeof row.subject === 'object' ? row.subject : row;
    if (!s || !s.id) return null;
    const images = s.images || {};
    const cover = images.large || images.common || images.medium || images.grid || '';
    const rating = s.rating || {};
    return {
      id: s.id,
      name: s.name || '',
      nameCn: (s.name_cn || s.nameCN || s.name || '').trim(),
      summary: this._cleanSummary(s.summary || ''),
      cover,
      score: typeof rating.score === 'number' ? rating.score : 0,
      rank: typeof rating.rank === 'number' ? rating.rank : (s.rank || 0),
      airDate: s.date || s.air_date || '',
      epsCount: s.eps_count || s.eps || 0,
      tags: Array.isArray(s.tags) ? s.tags.slice(0, 8).map((t) => t.name).filter(Boolean) : [],
    };
  }

  async fetchTrending() {
    let payload = await this._fetchGiteeJSON('trending.json');
    if (!payload) {
      payload = await this._fetchJSON('https://next.bgm.tv/p1/trending/subjects?type=2&limit=60&offset=0');
    }
    if (payload && Array.isArray(payload.data)) {
      const list = payload.data.map((r) => this._normalizeSubject(r)).filter(Boolean);
      if (list.length > 0) {
        this._writeCache('trending_v2.json', list);
        return list;
      }
    }
    return this._readCache('trending_v2.json') || [];
  }

  async fetchCalendar() {
    let payload = await this._fetchGiteeJSON('calendar.json');
    if (!payload) {
      payload = await this._fetchJSON('https://api.bgm.tv/calendar');
    }
    if (Array.isArray(payload) && payload.length > 0) {
      const days = payload.map((d) => ({
        weekdayId: Number(d.weekday && d.weekday.id) || 0,
        weekday: d.weekday || {},
        items: (d.items || []).map((i) => this._normalizeSubject(i)).filter(Boolean),
      }));
      this._writeCache('calendar_v2.json', days);
      return days;
    }
    return this._readCache('calendar_v2.json') || [];
  }

  async searchSubjects(keyword) {
    const q = (keyword || '').trim();
    if (!q) return [];
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), 12000);
    try {
      const res = await getNetFetch()('https://api.bgm.tv/v0/search/subjects?limit=24', {
        method: 'POST',
        headers: {
          'User-Agent': UA,
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: JSON.stringify({ keyword: q, filter: { type: [2] } }),
        signal: ac.signal,
      });
      if (res.ok) {
        const json = await res.json();
        if (Array.isArray(json.data)) {
          return json.data.map((r) => this._normalizeSubject(r)).filter(Boolean);
        }
      }
    } catch (_) {
      // fallback to legacy GET search
    } finally {
      clearTimeout(timer);
    }

    const legacy = await this._fetchJSON(
      `https://api.bgm.tv/search/subject/${encodeURIComponent(q)}?type=2&responseGroup=large&max_results=20`
    );
    if (legacy && Array.isArray(legacy.list)) {
      return legacy.list.map((r) => this._normalizeSubject(r)).filter(Boolean);
    }
    return [];
  }

  _cleanSummary(raw) {
    let text = String(raw || '').trim();
    if (!text) return '';
    // Strip trailing original Japanese section when Chinese summary precedes it
    const markerRe = /\s*(?:\[简介原文\]|【简介原文】|\[原文\]|【原文】|——\s*简介原文)/;
    const parts = text.split(markerRe);
    if (parts[0] && parts[0].trim().length >= 12) {
      text = parts[0].trim();
    }
    return text.replace(/\r\n/g, '\n').trim();
  }

  async _translateToZhCN(text, id) {
    const cleaned = this._cleanSummary(text);
    if (!cleaned || !/[\u3040-\u30ff]/.test(cleaned)) return cleaned;
    const cacheKey = `summary_zh_${id || 'x'}.json`;
    const cached = this._readCache(cacheKey);
    if (cached && cached.src === cleaned && cached.zh) return cached.zh;

    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), 8000);
    try {
      const url = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=ja&tl=zh-CN&dt=t&q=${encodeURIComponent(cleaned.slice(0, 1200))}`;
      const res = await getNetFetch()(url, {
        headers: { 'User-Agent': UA },
        signal: ac.signal,
      });
      if (res.ok) {
        const json = await res.json();
        if (Array.isArray(json && json[0])) {
          const zh = json[0].map((seg) => (seg && seg[0]) || '').join('').trim();
          if (zh) {
            this._writeCache(cacheKey, { src: cleaned, zh });
            return zh;
          }
        }
      }
    } catch (_) {
      // ignore translation failure and return original summary
    } finally {
      clearTimeout(timer);
    }
    return cleaned;
  }

  async fetchSubjectDetail(id) {
    const data = await this._fetchJSON(`https://api.bgm.tv/v0/subjects/${id}`);
    if (!data) return null;
    const norm = this._normalizeSubject(data);
    if (norm && norm.summary && /[\u3040-\u30ff]/.test(norm.summary)) {
      norm.summary = await this._translateToZhCN(norm.summary, id);
    }
    return norm;
  }
}

module.exports = { BangumiService };
