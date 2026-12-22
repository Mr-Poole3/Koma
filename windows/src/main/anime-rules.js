const fs = require('fs');
const path = require('path');
const { JSDOM } = require('jsdom');

const RULE_MIRRORS = [
  'https://raw.gitcode.com/gh_mirrors/ka/KazumiRules/raw/main/',
  'https://gh-proxy.org/https://raw.githubusercontent.com/Predidit/KazumiRules/main/',
  'https://ghfast.top/https://raw.githubusercontent.com/Predidit/KazumiRules/main/',
  'https://raw.githubusercontent.com/Predidit/KazumiRules/main/',
];

const DEFAULT_STARTER_RULES = ['lzizy', 'AGE', 'Fantuan', 'DM84', 'giriGiriLove'];
const UA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

function getNetFetch() {
  try {
    const { net } = require('electron');
    if (net && typeof net.fetch === 'function') return net.fetch.bind(net);
  } catch (_) {}
  return globalThis.fetch;
}

function normalizeRelativeXPath(expr) {
  return expr
    .split('|')
    .map((part) => {
      const p = part.trim();
      if (p.startsWith('//') || p.startsWith('/')) return `.${p}`;
      return p;
    })
    .join(' | ');
}

function evalXPath(doc, xpathExpr, contextNode = null) {
  const trimmed = (xpathExpr || '').trim();
  if (!trimmed) return [];
  const normalized = contextNode ? normalizeRelativeXPath(trimmed) : trimmed;
  try {
    const res = doc.evaluate(
      normalized,
      contextNode || doc,
      null,
      doc.defaultView.XPathResult.ORDERED_NODE_SNAPSHOT_TYPE,
      null
    );
    const out = [];
    for (let i = 0; i < res.snapshotLength; i++) {
      out.push(res.snapshotItem(i));
    }
    return out;
  } catch (_) {
    return [];
  }
}

function evalJSONPath(pathExpr, root) {
  let body = (pathExpr || '').trim();
  if (!body) return [];
  if (body === '$') return [root];
  if (body.startsWith('$.')) body = body.slice(2);
  else if (body.startsWith('$')) body = body.slice(1);

  const tokens = [];
  let buf = '';
  for (let i = 0; i < body.length; ) {
    const ch = body[i];
    if (ch === '.') {
      if (buf) { tokens.push({ type: 'key', val: buf }); buf = ''; }
      i++;
    } else if (ch === '[') {
      if (buf) { tokens.push({ type: 'key', val: buf }); buf = ''; }
      const close = body.indexOf(']', i + 1);
      if (close > i) {
        const inside = body.slice(i + 1, close).trim();
        if (inside === '*') tokens.push({ type: 'wildcard' });
        else if (/^\d+$/.test(inside)) tokens.push({ type: 'index', val: parseInt(inside, 10) });
        else tokens.push({ type: 'key', val: inside.replace(/^['"]|['"]$/g, '') });
        i = close + 1;
      } else {
        i++;
      }
    } else {
      buf += ch;
      i++;
    }
  }
  if (buf) tokens.push({ type: 'key', val: buf });

  let current = [root];
  for (const tok of tokens) {
    const next = [];
    for (const item of current) {
      if (tok.type === 'key' && item && typeof item === 'object' && !Array.isArray(item)) {
        if (tok.val in item) next.push(item[tok.val]);
      } else if (tok.type === 'index' && Array.isArray(item)) {
        if (tok.val >= 0 && tok.val < item.length) next.push(item[tok.val]);
      } else if (tok.type === 'wildcard') {
        if (Array.isArray(item)) next.push(...item);
        else if (item && typeof item === 'object') next.push(...Object.values(item));
      }
    }
    current = next;
    if (!current.length) break;
  }
  return current;
}

function resolveURL(raw, base) {
  if (!raw) return '';
  try {
    return new URL(raw.trim(), base).href;
  } catch (_) {
    return raw.trim();
  }
}

class AnimeRuleManager {
  constructor(userDataDir) {
    this.file = path.join(userDataDir, 'koma-anime-rules.json');
    this.state = this._load();
  }

  _load() {
    try {
      if (fs.existsSync(this.file)) {
        return JSON.parse(fs.readFileSync(this.file, 'utf8'));
      }
    } catch (_) {}
    return { rules: [], disabledNames: [] };
  }

  _save() {
    try {
      fs.writeFileSync(this.file, JSON.stringify(this.state, null, 2), 'utf8');
    } catch (_) {}
  }

  getRules() {
    const disabled = new Set(this.state.disabledNames || []);
    return (this.state.rules || []).map((r) => ({
      ...r,
      enabled: !disabled.has(r.name),
    }));
  }

  setRuleEnabled(name, enabled) {
    const set = new Set(this.state.disabledNames || []);
    if (enabled) set.delete(name);
    else set.add(name);
    this.state.disabledNames = [...set];
    this._save();
    return this.getRules();
  }

  async _fetchMirror(relPath, timeoutMs = 10000) {
    for (const base of RULE_MIRRORS) {
      const ac = new AbortController();
      const timer = setTimeout(() => ac.abort(), timeoutMs);
      try {
        const res = await getNetFetch()(`${base}${relPath}`, {
          headers: { 'User-Agent': UA },
          signal: ac.signal,
        });
        if (res.ok) {
          return await res.json();
        }
      } catch (_) {
      } finally {
        clearTimeout(timer);
      }
    }
    return null;
  }

  async syncRemoteRules() {
    const index = await this._fetchMirror('index.json', 12000);
    if (!Array.isArray(index)) return this.getRules();

    const names = [];
    const seen = new Set();
    for (const s of DEFAULT_STARTER_RULES) {
      if (!seen.has(s.toLowerCase())) { seen.add(s.toLowerCase()); names.push(s); }
    }
    for (const item of index) {
      const name = item && item.name;
      if (name && !seen.has(name.toLowerCase())) { seen.add(name.toLowerCase()); names.push(name); }
    }
    const fetched = [];
    const concurrency = 10;
    for (let i = 0; i < names.length; i += concurrency) {
      const chunk = names.slice(i, i + concurrency);
      await Promise.all(
        chunk.map(async (name) => {
          const rule = await this._fetchMirror(`${encodeURIComponent(name)}.json`, 10000);
          if (rule && rule.name) {
            fetched.push(rule);
          }
        })
      );
    }

    if (fetched.length > 0) {
      this.state.rules = fetched;
      this._save();
    }
    return this.getRules();
  }

  importCustomRule(jsonText) {
    const parsed = JSON.parse(jsonText);
    const incoming = Array.isArray(parsed) ? parsed : [parsed];
    const map = new Map((this.state.rules || []).map((r) => [r.name, r]));
    let added = 0;
    for (const r of incoming) {
      if (r && r.name) {
        map.set(r.name, r);
        added++;
      }
    }
    this.state.rules = [...map.values()];
    this._save();
    return { added, rules: this.getRules() };
  }

  async _httpFetch(url, rule, timeoutMs = 12000) {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), timeoutMs);
    const headers = {
      'User-Agent': (rule && rule.userAgent) || UA,
      Referer: (rule && rule.referer) || (rule && rule.baseURL) || url,
    };
    try {
      const opts = { headers, signal: ac.signal };
      if (rule && rule.usePost) {
        const [baseUrl, query] = url.split('?');
        opts.method = 'POST';
        opts.headers['Content-Type'] = 'application/x-www-form-urlencoded';
        opts.body = query || '';
        const res = await getNetFetch()(baseUrl, opts);
        return res.ok ? await res.text() : '';
      }
      const res = await getNetFetch()(url, opts);
      return res.ok ? await res.text() : '';
    } catch (_) {
      return '';
    } finally {
      clearTimeout(timer);
    }
  }

  async searchByRule(rule, keyword) {
    if (!rule || !rule.searchURL) return [];
    const encoded = encodeURIComponent(keyword);
    const url = rule.searchURL.replace('@keyword', encoded);
    const body = await this._httpFetch(url, rule);
    if (!body) return [];

    // API JSON mode
    if ((rule.searchList || '').trim().startsWith('$')) {
      try {
        const json = JSON.parse(body);
        const rows = evalJSONPath(rule.searchList, json);
        return rows
          .map((row) => {
            const nameVal = evalJSONPath(rule.searchName, row)[0];
            const resVal = evalJSONPath(rule.searchResult, row)[0];
            if (!nameVal) return null;
            return {
              title: String(nameVal),
              name: String(nameVal),
              src: String(resVal || ''),
              ruleName: rule.name,
            };
          })
          .filter(Boolean)
          .slice(0, 12);
      } catch (_) {
        return [];
      }
    }

    // HTML XPath mode
    const dom = new JSDOM(body, { url: rule.baseURL || url });
    const doc = dom.window.document;
    const nodes = evalXPath(doc, rule.searchList);
    const results = [];
    for (const node of nodes.slice(0, 12)) {
      const nameNode = evalXPath(doc, rule.searchName, node)[0];
      const linkNode = evalXPath(doc, rule.searchResult, node)[0] || nameNode;
      const title = nameNode ? (nameNode.textContent || '').trim() : '';
      const href = linkNode
        ? (linkNode.getAttribute ? linkNode.getAttribute('href') : linkNode.nodeValue) || ''
        : '';
      if (title && href) {
        results.push({
          title,
          name: title,
          src: resolveURL(href, rule.baseURL || url),
          ruleName: rule.name,
        });
      }
    }
    return results;
  }

  async fetchRoads(rule, itemSrc) {
    if (!rule || !itemSrc) return [];

    // API JSON mode (e.g. MacCMS vod_play_url)
    if ((rule.chapterRoads || '').trim().startsWith('$')) {
      const detailUrl = itemSrc.startsWith('http')
        ? itemSrc
        : `${(rule.baseURL || '').replace(/\/$/, '')}/${itemSrc.replace(/^\//, '')}`;
      const body = await this._httpFetch(detailUrl, rule);
      try {
        const json = JSON.parse(body);
        const roadRaw = evalJSONPath(rule.chapterRoads, json)[0];
        if (typeof roadRaw === 'string') {
          return roadRaw.split('$$$').map((seg, idx) => {
            const episodes = seg
              .split('#')
              .map((pair) => {
                const [title, url] = pair.split('$');
                return title && url ? { name: title.trim(), title: title.trim(), url: url.trim() } : null;
              })
              .filter(Boolean);
            return { name: `线路 ${idx + 1}`, episodes };
          }).filter((r) => r.episodes.length > 0);
        }
      } catch (_) {}
      return [];
    }

    const body = await this._httpFetch(itemSrc, rule);
    if (!body) return [];
    const dom = new JSDOM(body, { url: rule.baseURL || itemSrc });
    const doc = dom.window.document;
    const roadNodes = evalXPath(doc, rule.chapterRoads);
    const roads = [];
    if (roadNodes.length === 0 && rule.chapterResult) {
      const directEps = evalXPath(doc, rule.chapterResult);
      const episodes = [];
      const seen = new Set();
      for (const ep of directEps) {
        const title = (ep.textContent || '').trim() || (ep.getAttribute && ep.getAttribute('title')) || `第 ${episodes.length + 1} 集`;
        const href = (ep.getAttribute && ep.getAttribute('href')) || '';
        if (href) {
          const resolved = resolveURL(href, rule.baseURL || itemSrc);
          if (!seen.has(resolved)) {
            seen.add(resolved);
            episodes.push({ name: title, title, url: resolved });
          }
        }
      }
      if (episodes.length > 0) {
        roads.push({ name: '线路 1', episodes });
      }
      return roads;
    }
    roadNodes.forEach((roadNode, idx) => {
      const epNodes = evalXPath(doc, rule.chapterResult, roadNode);
      const episodes = [];
      const seen = new Set();
      for (const ep of epNodes) {
        const title = (ep.textContent || '').trim() || (ep.getAttribute && ep.getAttribute('title')) || `第 ${episodes.length + 1} 集`;
        const href = (ep.getAttribute && ep.getAttribute('href')) || '';
        if (href) {
          const resolved = resolveURL(href, rule.baseURL || itemSrc);
          if (!seen.has(resolved)) {
            seen.add(resolved);
            episodes.push({ name: title, title, url: resolved });
          }
        }
      }
      if (episodes.length > 0) {
        roads.push({ name: `线路 ${idx + 1}`, episodes });
      }
    });
    return roads;
  }

  async searchAllEnabled(keyword) {
    let rules = this.getRules().filter((r) => r.enabled);
    if (rules.length === 0) {
      await this.syncRemoteRules();
      rules = this.getRules().filter((r) => r.enabled);
    }
    const settled = await Promise.allSettled(
      rules.map(async (rule) => {
        const items = await this.searchByRule(rule, keyword);
        return { rule, items };
      })
    );
    const out = [];
    let emptyCount = 0;
    let errorCount = 0;
    for (const s of settled) {
      if (s.status === 'fulfilled') {
        if (s.value.items.length > 0) {
          for (const item of s.value.items.slice(0, 3)) {
            out.push({
              rule: s.value.rule,
              ruleName: s.value.rule.name,
              title: item.title || item.name || '',
              src: item.src || '',
              items: s.value.items,
            });
          }
        } else {
          emptyCount++;
        }
      } else {
        errorCount++;
      }
    }
    return out;
  }
}

module.exports = { AnimeRuleManager };
