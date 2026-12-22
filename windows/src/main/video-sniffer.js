const { BrowserWindow, session } = require('electron');

const VIDEO_EXT_RE = /\.(m3u8|mp4|flv|mkv|webm)(\?|#|$)/i;
const IGNORE_RE = /(googlesyndication|doubleclick|googletagmanager|cnzz|baidu\.com\/hm|umeng|analytics|adservice)/i;

/**
 * Off-screen BrowserWindow video stream sniffer (mirrors iOS/macOS VideoSniffer.swift).
 * Intercepts .m3u8 / .mp4 / .flv requests from third-party anime player pages and returns the stream URL + headers.
 */
function sniffVideoUrl(pageUrl, rule = {}, timeoutMs = 18000) {
  return new Promise((resolve) => {
    if (!pageUrl) return resolve(null);
    if (VIDEO_EXT_RE.test(pageUrl)) {
      return resolve({
        videoUrl: pageUrl,
        referer: rule.referer || rule.baseURL || pageUrl,
        userAgent: rule.userAgent || '',
      });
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
      if (win && !win.isDestroyed()) {
        try { win.destroy(); } catch (_) {}
      }
      resolve(result);
    };

    ses.webRequest.onBeforeRequest((details, callback) => {
      if (IGNORE_RE.test(details.url)) {
        return callback({ cancel: true });
      }
      callback({});
    });

    ses.webRequest.onBeforeSendHeaders((details, callback) => {
      const url = details.url || '';
      if (
        !settled &&
        (VIDEO_EXT_RE.test(url) || url.includes('m3u8') || url.includes('/hls/')) &&
        !url.includes('.js') &&
        !url.includes('.css') &&
        !url.includes('.png') &&
        !url.includes('.jpg')
      ) {
        const ref = details.requestHeaders.Referer || details.requestHeaders.referer || pageUrl;
        const ua = details.requestHeaders['User-Agent'] || rule.userAgent || '';
        finish({ videoUrl: url, referer: ref, userAgent: ua });
      }
      callback({ requestHeaders: details.requestHeaders });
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
      // Keep waiting briefly in case an iframe still resolves the stream
    });

    const headers = {};
    if (rule.referer) headers.Referer = rule.referer;
    const ua = rule.userAgent || 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
    win.loadURL(pageUrl, { userAgent: ua, httpReferrer: headers.Referer || '' }).catch(() => finish(null));
  });
}

module.exports = { sniffVideoUrl };
