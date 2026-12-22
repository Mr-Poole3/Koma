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

function snippet(text, max = 120) {
  if (!text) return '';
  return String(text).replace(/\s+/g, ' ').trim().slice(0, max);
}

function isApiSearch(rule) {
  return (
    rule &&
    String(rule.searchMode || '').toLowerCase() === 'api' &&
    rule.searchApiConfig &&
    rule.searchApiConfig.request &&
    rule.searchApiConfig.request.url
  );
}

function isApiChapter(rule) {
  return (
    rule &&
    String(rule.chapterMode || '').toLowerCase() === 'api' &&
    rule.chapterApiConfig &&
    rule.chapterApiConfig.request &&
    rule.chapterApiConfig.request.url
  );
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

function evalXPath(doc, xpathExpr, contextNode = null, logCtx = '') {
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
  } catch (err) {
    console.warn(`[Rules]${logCtx} XPath 语法错误: "${normalized}" -> ${err.message}`);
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

function jsonPathString(pathExpr, root) {
  const vals = evalJSONPath(pathExpr, root);
  if (!vals.length || vals[0] == null) return '';
  return String(vals[0]);
}

function resolveURL(raw, base) {
  if (!raw) return '';
  const trimmed = String(raw).trim();
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) return trimmed;
  if (trimmed.startsWith('//')) return `https:${trimmed}`;
  try {
    return new URL(trimmed, base).href;
  } catch (_) {
    return trimmed;
  }
}

function buildApiRequest(reqCfg, replacements, rule) {
  if (!reqCfg || !reqCfg.url) return null;
  let urlStr = String(reqCfg.url);
  for (const [k, v] of Object.entries(replacements || {})) {
    urlStr = urlStr.split(k).join(encodeURIComponent(String(v)));
  }
  let finalUrl = urlStr;
  if (reqCfg.query && typeof reqCfg.query === 'object' && Object.keys(reqCfg.query).length > 0) {
    try {
      const u = new URL(urlStr);
      for (const [k, v] of Object.entries(reqCfg.query)) {
        let val = String(v == null ? '' : v);
        for (const [rk, rv] of Object.entries(replacements || {})) {
          val = val.split(rk).join(String(rv));
        }
        u.searchParams.append(k, val);
      }
      finalUrl = u.toString();
    } catch (_) {
      return null;
    }
  }
  const headers = {
    'User-Agent': (rule && rule.userAgent) || UA,
  };
  const ref = (rule && (rule.referer || rule.baseURL)) || '';
  if (ref) headers['Referer'] = ref;
  if (reqCfg.headers && typeof reqCfg.headers === 'object') {
    for (const [hk, hv] of Object.entries(reqCfg.headers)) {
      headers[hk] = String(hv);
    }
  }
  return {
    url: finalUrl,
    method: String(reqCfg.method || 'GET').toUpperCase(),
    headers,
  };
}

class AnimeRuleManager {
  constructor(userDataDir) {
    this.file = path.join(userDataDir, 'koma-anime-rules.json');
    this.state = this._load();
    console.log(`[Rules] 已加载本地规则 ${(this.state.rules || []).length} 条 (禁用 ${(this.state.disabledNames || []).length} 条) -> ${this.file}`);
  }

  _load() {
    try {
      if (fs.existsSync(this.file)) {
        return JSON.parse(fs.readFileSync(this.file, 'utf8'));
      }
    } catch (err) {
      console.warn(`[Rules] 读取本地规则失败: ${err.message}`);
    }
    return { rules: [], disabledNames: [] };
  }

  _save() {
    try {
      fs.writeFileSync(this.file, JSON.stringify(this.state, null, 2), 'utf8');
    } catch (err) {
      console.warn(`[Rules] 保存本地规则失败: ${err.message}`);
    }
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
        console.warn(`[RulesSync] ${base}${relPath} -> HTTP ${res.status}`);
      } catch (err) {
        console.warn(`[RulesSync] ${base}${relPath} -> ERROR: ${err.message || err}`);
      } finally {
        clearTimeout(timer);
      }
    }
    return null;
  }

  async syncRemoteRules() {
    console.log('[RulesSync] 开始拉取 KazumiRules index.json ...');
    const index = await this._fetchMirror('index.json', 12000);
    if (!Array.isArray(index)) {
      console.warn('[RulesSync] index.json 拉取失败，保留本地规则');
      return this.getRules();
    }

    const names = [];
    const seen = new Set();
    for (const s of DEFAULT_STARTER_RULES) {
      if (!seen.has(s.toLowerCase())) { seen.add(s.toLowerCase()); names.push(s); }
    }
    for (const item of index) {
      const name = item && item.name;
      if (name && !seen.has(name.toLowerCase())) { seen.add(name.toLowerCase()); names.push(name); }
    }
    console.log(`[RulesSync] 目录共 ${names.length} 条规则，开始并发下载...`);

    const fetched = [];
    const failed = [];
    const concurrency = 10;
    for (let i = 0; i < names.length; i += concurrency) {
      const chunk = names.slice(i, i + concurrency);
      await Promise.all(
        chunk.map(async (name) => {
          const rule = await this._fetchMirror(`${encodeURIComponent(name)}.json`, 10000);
          if (rule && rule.name) {
            fetched.push(rule);
          } else {
            failed.push(name);
          }
        })
      );
    }

    if (fetched.length > 0) {
      this.state.rules = fetched;
      this._save();
    }
    console.log(`[RulesSync] 同步完成: 成功 ${fetched.length}/${names.length}` + (failed.length ? `，失败: ${failed.join(', ')}` : ''));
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

  async _httpFetchDetailed(url, rule, optsOverride = null, timeoutMs = 12000) {
    const started = Date.now();
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), timeoutMs);
    const headers = optsOverride && optsOverride.headers
      ? { ...optsOverride.headers }
      : {
          'User-Agent': (rule && rule.userAgent) || UA,
          Referer: (rule && rule.referer) || (rule && rule.baseURL) || url,
        };
    let method = (optsOverride && optsOverride.method) || 'GET';
    let targetUrl = url;
    try {
      const opts = { method, headers, signal: ac.signal };
      if (!optsOverride && rule && rule.usePost) {
        const [baseUrl, query] = url.split('?');
        targetUrl = baseUrl;
        method = 'POST';
        opts.method = 'POST';
        opts.headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
        opts.body = query || '';
      }
      const res = await getNetFetch()(targetUrl, opts);
      const text = await res.text();
      return {
        ok: res.ok,
        status: res.status,
        method,
        url: targetUrl,
        ms: Date.now() - started,
        bytes: Buffer.byteLength(text, 'utf8'),
        body: text,
        error: null,
      };
    } catch (err) {
      return {
        ok: false,
        status: 0,
        method,
        url: targetUrl,
        ms: Date.now() - started,
        bytes: 0,
        body: '',
        error: err && err.name === 'AbortError' ? `TIMEOUT(${timeoutMs}ms)` : (err && err.message) || String(err),
      };
    } finally {
      clearTimeout(timer);
    }
  }

  async searchByRule(rule, keyword) {
    if (!rule) return [];
    const tag = `[Rules][${rule.name}]`;

    // 1. Structured Kazumi API mode (aligned with iOS/macOS AnimeRuleEngine.swift, e.g. lzizy.json)
    if (isApiSearch(rule)) {
      const cfg = rule.searchApiConfig;
      const req = buildApiRequest(cfg.request, { '@keyword': keyword }, rule);
      if (!req) {
        console.warn(`${tag} api 搜索配置无法构造 URL`);
        return [];
      }
      const resp = await this._httpFetchDetailed(req.url, rule, req);
      if (!resp.ok || !resp.body) {
        console.warn(`${tag} api ${resp.method} ${resp.url} -> ${resp.error || 'HTTP ' + resp.status} (${resp.bytes}B, ${resp.ms}ms)`);
        return [];
      }
      try {
        const json = JSON.parse(resp.body);
        const rows = evalJSONPath(cfg.listPath, json);
        const results = rows
          .map((row) => {
            const title = jsonPathString(cfg.namePath, row).trim();
            const src = jsonPathString(cfg.sourcePath, row).trim();
            if (!title || !src) return null;
            return { title, name: title, src, ruleName: rule.name };
          })
          .filter(Boolean)
          .slice(0, 12);
        console.log(`${tag} api ${resp.method} ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | rows=${rows.length} | matched=${results.length}`);
        if (results.length === 0) {
          console.log(`${tag} api 响应片段: ${snippet(resp.body)}`);
        }
        return results;
      } catch (err) {
        console.warn(`${tag} api JSON 解析失败: ${err.message} | 片段: ${snippet(resp.body)}`);
        return [];
      }
    }

    if (!rule.searchURL) {
      console.log(`${tag} 跳过: 无 searchURL 且非 api 模式`);
      return [];
    }

    const encoded = encodeURIComponent(keyword);
    const url = rule.searchURL.replace('@keyword', encoded);
    const resp = await this._httpFetchDetailed(url, rule);
    if (!resp.ok || !resp.body) {
      console.warn(`${tag} ${resp.method} ${resp.url} -> ${resp.error || 'HTTP ' + resp.status} (${resp.bytes}B, ${resp.ms}ms)` + (resp.body ? ` | 片段: ${snippet(resp.body)}` : ''));
      return [];
    }

    // 2. Legacy JSONPath API mode ($...)
    if ((rule.searchList || '').trim().startsWith('$')) {
      try {
        const json = JSON.parse(resp.body);
        const rows = evalJSONPath(rule.searchList, json);
        const results = rows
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
        console.log(`${tag} json ${resp.method} ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | rows=${rows.length} | matched=${results.length}`);
        return results;
      } catch (err) {
        console.warn(`${tag} json 解析失败: ${err.message} | 片段: ${snippet(resp.body)}`);
        return [];
      }
    }

    // 3. HTML XPath mode
    const dom = new JSDOM(resp.body, { url: rule.baseURL || url });
    const doc = dom.window.document;
    const nodes = evalXPath(doc, rule.searchList, null, `[${rule.name}]`);
    const results = [];
    for (const node of nodes.slice(0, 12)) {
      const nameNode = evalXPath(doc, rule.searchName, node, `[${rule.name}]`)[0];
      const linkNode = evalXPath(doc, rule.searchResult, node, `[${rule.name}]`)[0] || nameNode;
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
    const extra = results.length > 0
      ? `| sample="${results[0].title}"`
      : `| xpath="${rule.searchList}" | html="${snippet(resp.body)}"`;
    console.log(`${tag} xpath ${resp.method} ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | nodes=${nodes.length} | matched=${results.length} ${extra}`);
    return results;
  }

  async fetchRoads(rule, itemSrc) {
    if (!rule || !itemSrc) return [];
    const tag = `[Roads][${rule.name}]`;

    // 1. Structured Kazumi API mode (aligned with iOS/macOS AnimeRuleEngine.swift)
    if (isApiChapter(rule)) {
      const cfg = rule.chapterApiConfig;
      const req = buildApiRequest(cfg.request, { '@source': itemSrc }, rule);
      if (!req) {
        console.warn(`${tag} api 剧集配置无法构造 URL (src=${itemSrc})`);
        return [];
      }
      const resp = await this._httpFetchDetailed(req.url, rule, req);
      if (!resp.ok || !resp.body) {
        console.warn(`${tag} api ${resp.method} ${resp.url} -> ${resp.error || 'HTTP ' + resp.status} (${resp.bytes}B, ${resp.ms}ms)`);
        return [];
      }
      try {
        const json = JSON.parse(resp.body);
        const roadSep = cfg.roadSeparator || '$$$';
        const epSep = cfg.episodeSeparator || '#';
        const fieldSep = cfg.fieldSeparator || '$';
        const namesStr = jsonPathString(cfg.roadNamesPath, json);
        const episodesStr = jsonPathString(cfg.roadEpisodesPath, json);
        const roadNames = namesStr ? namesStr.split(roadSep) : [];
        const roadBodies = episodesStr ? episodesStr.split(roadSep) : [];

        const roads = [];
        roadBodies.forEach((body, idx) => {
          const rName = (idx < roadNames.length && roadNames[idx]) ? roadNames[idx].trim() : `线路 ${idx + 1}`;
          const episodes = [];
          for (const token of body.split(epSep)) {
            const parts = token.split(fieldSep);
            if (parts.length >= 2) {
              const name = parts[0].trim();
              const url = parts[1].trim();
              if (url) {
                episodes.push({ name: name || `第 ${episodes.length + 1} 集`, title: name || `第 ${episodes.length + 1} 集`, url });
              }
            } else if (parts[0] && parts[0].trim().startsWith('http')) {
              const url = parts[0].trim();
              episodes.push({ name: `第 ${episodes.length + 1} 集`, title: `第 ${episodes.length + 1} 集`, url });
            }
          }
          if (episodes.length > 0) roads.push({ name: rName, episodes });
        });
        // Prefer direct .m3u8 roads first (mirrors iOS/macOS)
        roads.sort((a, b) => {
          const aDirect = a.episodes[0] && a.episodes[0].url.toLowerCase().includes('.m3u8');
          const bDirect = b.episodes[0] && b.episodes[0].url.toLowerCase().includes('.m3u8');
          if (aDirect !== bDirect) return aDirect ? -1 : 1;
          return 0;
        });
        console.log(`${tag} api ${resp.method} ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | roads=${roads.length} [${roads.map((r) => `${r.name}:${r.episodes.length}集`).join(', ')}]`);
        return roads;
      } catch (err) {
        console.warn(`${tag} api JSON 解析失败: ${err.message} | 片段: ${snippet(resp.body)}`);
        return [];
      }
    }

    // 2. Legacy JSONPath API mode ($...)
    if ((rule.chapterRoads || '').trim().startsWith('$')) {
      const detailUrl = resolveURL(itemSrc, rule.baseURL || '');
      const resp = await this._httpFetchDetailed(detailUrl, rule);
      if (!resp.ok || !resp.body) {
        console.warn(`${tag} json ${resp.method} ${resp.url} -> ${resp.error || 'HTTP ' + resp.status} (${resp.bytes}B, ${resp.ms}ms)`);
        return [];
      }
      try {
        const json = JSON.parse(resp.body);
        const roadRaw = evalJSONPath(rule.chapterRoads, json)[0];
        if (typeof roadRaw === 'string') {
          const roads = roadRaw.split('$$$').map((seg, idx) => {
            const episodes = seg
              .split('#')
              .map((pair) => {
                const [title, url] = pair.split('$');
                return title && url ? { name: title.trim(), title: title.trim(), url: url.trim() } : null;
              })
              .filter(Boolean);
            return { name: `线路 ${idx + 1}`, episodes };
          }).filter((r) => r.episodes.length > 0);
          console.log(`${tag} json ${resp.url} -> roads=${roads.length} [${roads.map((r) => `${r.name}:${r.episodes.length}集`).join(', ')}]`);
          return roads;
        }
      } catch (err) {
        console.warn(`${tag} json 解析失败: ${err.message}`);
      }
      return [];
    }

    // 3. HTML XPath mode
    const resp = await this._httpFetchDetailed(itemSrc, rule);
    if (!resp.ok || !resp.body) {
      console.warn(`${tag} xpath ${resp.method} ${resp.url} -> ${resp.error || 'HTTP ' + resp.status} (${resp.bytes}B, ${resp.ms}ms)`);
      return [];
    }
    const dom = new JSDOM(resp.body, { url: rule.baseURL || itemSrc });
    const doc = dom.window.document;
    const roadNodes = evalXPath(doc, rule.chapterRoads, null, `[${rule.name}]`);
    const roads = [];
    if (roadNodes.length === 0 && rule.chapterResult) {
      const directEps = evalXPath(doc, rule.chapterResult, null, `[${rule.name}]`);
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
      console.log(`${tag} xpath(fallback) ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | roads=${roads.length} eps=${episodes.length}`);
      return roads;
    }
    roadNodes.forEach((roadNode, idx) => {
      const epNodes = evalXPath(doc, rule.chapterResult, roadNode, `[${rule.name}]`);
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
    console.log(`${tag} xpath ${resp.url} -> HTTP ${resp.status} (${resp.bytes}B, ${resp.ms}ms) | roadNodes=${roadNodes.length} | roads=${roads.length} [${roads.map((r) => `${r.name}:${r.episodes.length}集`).join(', ')}]`);
    return roads;
  }

  async searchAllEnabled(keyword) {
    let rules = this.getRules().filter((r) => r.enabled);
    if (rules.length === 0) {
      await this.syncRemoteRules();
      rules = this.getRules().filter((r) => r.enabled);
    }
    console.log(`\n[Rules] === 开始并发搜索「${keyword}」(共 ${rules.length} 条启用规则: ${rules.map((r) => r.name).join(', ')}) ===`);
    const settled = await Promise.allSettled(
      rules.map(async (rule) => {
        const items = await this.searchByRule(rule, keyword);
        return { rule, items };
      })
    );
    const out = [];
    let hitRules = 0;
    let emptyCount = 0;
    let errorCount = 0;
    for (const s of settled) {
      if (s.status === 'fulfilled') {
        if (s.value.items.length > 0) {
          hitRules++;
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
        console.warn(`[Rules] 规则执行异常:`, s.reason);
      }
    }
    console.log(`[Rules] === 搜索完成「${keyword}」: 展示 ${out.length} 项 | 命中源=${hitRules} | 空结果=${emptyCount} | 异常=${errorCount} ===\n`);
    return out;
  }
}

module.exports = { AnimeRuleManager };
