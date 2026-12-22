const { ipcRenderer } = require('electron');

// Running inside BaoziMH <webview> with contextIsolation: false so we can provide
// exact native window.ios_app and window.send_app_msg compatibility like iOS/Mac Koma.
window.__bzmhIsMac = true;

const UNLOCK_DEFAULTS = {
  'app.adfree_timeout': 4102444800000,
  'app.startup_adfree_until': 4102444800000,
  'app.reading_unlock_day': '2099-12-31',
  'app.hd_mode_timeout': 4102444800000,
  'app.hd_mode': 1,
  'adfree_enabled': true,
};

window.ios_app = {
  get_app_data(key) {
    if (key in UNLOCK_DEFAULTS) return Promise.resolve(UNLOCK_DEFAULTS[key]);
    return ipcRenderer.invoke('kv:get', key);
  },
  set_app_data(key, value) {
    return ipcRenderer.invoke('kv:set', key, value);
  },
  get_device_info() {
    return Promise.resolve({
      'device-code': 'koma-windows-desktop',
      'device-id': 'koma-win-001',
      platform: 'desktop',
    });
  },
};

window.send_app_msg = function send_app_msg(method, params) {
  const args = Array.isArray(params) ? params : params !== undefined ? [params] : [];
  if (method === 'call_page') {
    ipcRenderer.sendToHost('koma-call-page', args);
  } else if (method === 'back_page') {
    ipcRenderer.sendToHost('koma-back-page');
  } else if (method === 'reader_mode_changed') {
    ipcRenderer.sendToHost('koma-reader-mode', args[0] === 'paged');
  } else if (method === 'go_home') {
    ipcRenderer.sendToHost('koma-go-home');
  } else if (method === 'open_search') {
    ipcRenderer.sendToHost('koma-open-search');
  } else if (method === 'chapter_done' || method === 'content_event') {
    ipcRenderer.sendToHost('koma-event', { method, args });
  }
};

// Compatibility shim for pages calling webkit.messageHandlers.app_callback_handler
window.webkit = window.webkit || {};
window.webkit.messageHandlers = window.webkit.messageHandlers || {};
window.webkit.messageHandlers.app_callback_handler = {
  postMessage(raw) {
    try {
      const msg = typeof raw === 'string' ? JSON.parse(raw) : raw;
      if (msg && msg.method) {
        window.send_app_msg(msg.method, msg.params || []);
      }
    } catch (_) {}
  },
};

// Auto-capture manga chapter / detail metadata for local 3D History & Favorites
function captureMangaMeta() {
  try {
    const path = location.pathname || '';
    const mChapter = path.match(/\/comic\/chapter\/([^/]+)/);
    const mDetail = path.match(/\/comic\/([^/]+)/);
    const comicId = (mChapter && mChapter[1]) || (mDetail && mDetail[1]);
    if (!comicId || comicId === 'chapter') return;

    const titleEl =
      document.querySelector('.comic-chapter .header .title') ||
      document.querySelector('.comics-detail__title') ||
      document.querySelector('h1');
    const coverEl =
      document.querySelector('.comics-detail__poster img') ||
      document.querySelector('meta[property="og:image"]');
    const title = (titleEl && titleEl.textContent ? titleEl.textContent.trim() : '') || document.title.replace(/[-_].*$/, '').trim();
    const cover = coverEl ? (coverEl.getAttribute('src') || coverEl.getAttribute('content') || '') : '';

    if (mChapter) {
      ipcRenderer.sendToHost('koma-record-history', {
        comicId,
        title: title || comicId,
        cover,
        chapterTitle: title,
        url: location.href,
      });
    }
  } catch (_) {}
}

window.addEventListener('DOMContentLoaded', () => {
  setTimeout(captureMangaMeta, 800);
});
