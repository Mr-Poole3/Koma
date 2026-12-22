const { BrowserWindow, session } = require('electron');

const DEFAULT_UA =
  'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';

const VIDEO_EXT_RE = /\.(m3u8|mp4|flv|mkv|webm)(\?|#|$)/i;
const BAD_EXT_RE = /\.(js|css|png|jpe?g|gif|svg|ico|woff2?|ttf|map|html?)(\?|#|$)/i;
const IGNORE_RE =
  /(googlesyndication|doubleclick|googletagmanager|adtrafficquality|devtools-detector|prestrain(\.|%2e)html|cnzz|baidu\.com\/hm|umeng|analytics|adservice|googleads)/i;

function isAdURL(url) {
  return IGNORE_RE.test(url || '');
}

function looksLikeDirectVideo(url) {
  if (!url || !/^https?:\/\//i.test(url)) return false;
  if (isAdURL(url)) return false;
  // Reject wrapper player pages like https://jiexi.com/?url=https://.../index.m3u8
  try {
    const u = new URL(url);
    if (BAD_EXT_RE.test(u.pathname)) return false;
    if (VIDEO_EXT_RE.test(u.pathname)) return true;
  } catch (_) {
    return false;
  }
  return false;
}

function decodeEmbeddedVideoURL(rawUrl) {
  if (!rawUrl) return null;
  const normalized = rawUrl.startsWith('//') ? `https:${rawUrl}` : rawUrl;
  if (looksLikeDirectVideo(normalized)) return normalized;
  try {
    const u = new URL(normalized);
    for (const [, v] of u.searchParams.entries()) {
      const decoded = decodeURIComponent(v || '');
      if (looksLikeDirectVideo(decoded)) return decoded;
    }
  } catch (_) {}
  return null;
}

function buildHeaders(rule) {
  const ua = (rule && rule.userAgent) || DEFAULT_UA;
  const ref = (rule && (rule.referer || rule.baseURL)) || '';
  return { userAgent: ua, referer: ref };
}

/**
 * Off-screen BrowserWindow video stream sniffer (aligned with macOS/iOS VideoSniffer.swift).
 * - Returns direct .m3u8 / .mp4 URLs immediately.
 * - Rejects HTML wrapper pages (?url=...m3u8) by decoding the real stream URL inside query params.
 * - Uses the same default UA/Referer as anime-rules.js so token/CDN checks match macOS.
 */
function sniffVideoUrl(pageUrl, rule = {}, timeoutMs = 16000) {
  return new Promise((resolve) => {
    if (!pageUrl) return resolve(null);
    const { userAgent, referer } = buildHeaders(rule);

    const direct = decodeEmbeddedVideoURL(pageUrl);
    if (direct) {
      return resolve({ videoUrl: direct, referer: referer || pageUrl, userAgent });
    }

    const partition = `sniffer-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
    const ses = session.fromPartition(partition);
    let settled = false;
    let win = null;
    let timer = null;

    const finish = (result) => {
      if (settled) return;
      settled = true;
      if (timer) clearTimeout(timer);
      try { ses.webRequest.onBeforeSendHeaders(null); } catch (_) {}
      try { ses.webRequest.onBeforeRequest(null); } catch (_) {}
      try { ses.webRequest.onHeadersReceived(null); } catch (_) {}
      if (win && !win.isDestroyed()) {
        try { win.destroy(); } catch (_) {}
      }
      resolve(result);
    };

    ses.webRequest.onBeforeRequest((details, callback) => {
      const url = details.url || '';
      if (isAdURL(url) || details.resourceType === 'image') {
        return callback({ cancel: true });
      }
      callback({});
    });

    ses.webRequest.onBeforeSendHeaders((details, callback) => {
      const url = details.url || '';
      if (!settled && !isAdURL(url)) {
        const candidate = decodeEmbeddedVideoURL(url);
        if (candidate) {
          const ref = referer || details.requestHeaders.Referer || details.requestHeaders.referer || pageUrl;
          finish({ videoUrl: candidate, referer: ref, userAgent });
        }
      }
      callback({ requestHeaders: details.requestHeaders });
    });

    ses.webRequest.onHeadersReceived((details, callback) => {
      const url = details.url || '';
      if (!settled && !isAdURL(url)) {
        const ctHeader =
          (details.responseHeaders &&
            (details.responseHeaders['content-type'] || details.responseHeaders['Content-Type'])) ||
          [];
        const ct = Array.isArray(ctHeader) ? String(ctHeader[0] || '').toLowerCase() : String(ctHeader).toLowerCase();
        if (
          ct.includes('application/vnd.apple.mpegurl') ||
          ct.includes('application/x-mpegurl') ||
          ct.includes('video/mp4') ||
          ct.includes('video/x-flv')
        ) {
          finish({ videoUrl: url, referer: referer || pageUrl, userAgent });
        }
      }
      callback({});
    });

    win = new BrowserWindow({
      show: false,
      width: 1024,
      height: 640,
      webPreferences: {
        session: ses,
        nodeIntegration: false,
        contextIsolation: true,
        sandbox: true,
        autoplayPolicy: 'no-user-gesture-required',
      },
    });
    win.webContents.setAudioMuted(true);

    timer = setTimeout(() => finish(null), timeoutMs);

    win.webContents.on('did-fail-load', () => {
      // Keep waiting briefly in case an iframe resolves the stream
    });

    // Inject DOM video/iframe observer (mirrors VideoSniffer.swift)
    win.webContents.on('dom-ready', () => {
      win.webContents
        .executeJavaScript(
          `(function(){
            document.querySelectorAll('iframe[loading="lazy"]').forEach(f => f.removeAttribute('loading'));
            const v = document.querySelector('video');
            if (v) {
              const s = v.getAttribute('src') || v.currentSrc || (v.querySelector('source') && v.querySelector('source').src);
              if (s && s.indexOf('http') === 0 && !s.startsWith('blob:')) return s;
            }
            const ifs = document.querySelectorAll('iframe[src]');
            for (const f of ifs) {
              const src = f.getAttribute('src') || '';
              if (src.indexOf('m3u8') !== -1 || src.indexOf('mp4') !== -1) return src;
            }
            return '';
          })()`,
          true
        )
        .then((found) => {
          if (!settled && found) {
            const resolved = decodeEmbeddedVideoURL(found);
            if (resolved) finish({ videoUrl: resolved, referer: referer || pageUrl, userAgent });
          }
        })
        .catch(() => {});
    });

    win.loadURL(pageUrl, { userAgent, httpReferrer: referer || '' }).catch(() => finish(null));
  });
}

module.exports = { sniffVideoUrl, decodeEmbeddedVideoURL, looksLikeDirectVideo };
