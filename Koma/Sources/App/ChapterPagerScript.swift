import Foundation

/// 章节阅读器增强脚本：支持「上下滚动 / 左右翻页」切换、
/// 「左翻下一页（右→左）/ 右翻下一页（左→右）」方向选择，以及「翻页动画」开关。
///
/// 偏好双写 `localStorage`（0ms 首帧生效无闪烁）与原生 `KVStore`（`app.reader_mode` /
/// `app.reader_page_dir` / `app.reader_page_anim`，跨章节与重启持久化）。
/// 通过 `reader_mode_changed` 通知原生侧动态控制 `allowsBackForwardNavigationGestures`，
/// 避免左右翻页时左边缘右滑误触发系统返回。
enum ChapterPagerScript {
    static let js = #"""
    (function () {
      if (window.__bzmhChapterPager) return;
      var chapterRoot = document.querySelector('.comic-chapter');
      if (!chapterRoot) return;
      window.__bzmhChapterPager = true;

      var isMac = !!window.__bzmhIsMac;
      var DUAL_MIN_WIDTH = 860;

      var KEYS = {
        mode: 'app.reader_mode',
        dir: 'app.reader_page_dir',
        anim: 'app.reader_page_anim',
        spread: 'app.reader_spread'
      };

      var state = {
        mode: 'scroll',       // 'scroll' | 'paged'
        dir: 'ltr',           // 'ltr'（右翻下一页：点右侧/左滑→下一页） | 'rtl'（左翻下一页：点左侧/右滑→下一页）
        anim: true,           // true 开启翻页动画 | false 关闭翻页动画（瞬切）
        spread: isMac ? 'double' : 'single', // 'double'（Mac 宽屏默认双页） | 'single'
        index: 0,             // 当前逻辑页码（指向当前跨页的首张图片索引）
        spreadIndex: 0,       // 当前跨页在 spreads[] 中的索引
        barsVisible: false,
        panelOpen: false,
        animating: false,
        dragging: false,
        lockAxis: null,
        startX: 0,
        startY: 0,
        startTime: 0,
        dragX: 0,
        lastTouchTime: 0,
        lastWheelTime: 0,
        lastDualActive: false,
        doneSent: false,
        prefetchSent: false
      };

      var origImgs = [];
      var imgURLs = [];
      var imgDims = [];
      var spreads = [];        // [[0, 1], [2], [3, 4], ...]
      var stageEl = null;
      var slots = null;        // { left, center, right }
      var edgePrevBtn = null;
      var edgeNextBtn = null;
      var badgeEl = null;
      var scrubberEl = null;
      var scrubberRange = null;
      var scrubberText = null;
      var panelBackdrop = null;
      var panelEl = null;
      var toastEl = null;
      var toastTimer = null;

      // MARK: - 存储与原生桥

      function readLocal(key, fallback) {
        try {
          var v = localStorage.getItem(key);
          if (v === null || v === undefined || v === '') return fallback;
          return v;
        } catch (e) { return fallback; }
      }

      function writeLocal(key, val) {
        try { localStorage.setItem(key, String(val)); } catch (e) {}
      }

      function parseBool(v, fallback) {
        if (typeof v === 'boolean') return v;
        if (v === 1 || v === '1' || v === 'true') return true;
        if (v === 0 || v === '0' || v === 'false') return false;
        return fallback;
      }

      function notifyNativeMode() {
        try {
          if (typeof send_app_msg === 'function') {
            send_app_msg('reader_mode_changed', [state.mode]);
          } else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.app_callback_handler) {
            window.webkit.messageHandlers.app_callback_handler.postMessage(
              JSON.stringify({ method: 'reader_mode_changed', params: [state.mode] })
            );
          }
        } catch (e) {}
      }

      function savePref(key, val) {
        writeLocal(key, val);
        try {
          if (window.ios_app && typeof window.ios_app.set_app_data === 'function') {
            window.ios_app.set_app_data(key, val);
          }
        } catch (e) {}
      }

      function loadInitialPrefs() {
        var m = readLocal(KEYS.mode, 'scroll');
        var d = readLocal(KEYS.dir, 'ltr');
        var a = readLocal(KEYS.anim, 'true');
        var sp = readLocal(KEYS.spread, isMac ? 'double' : 'single');
        state.mode = (m === 'paged') ? 'paged' : 'scroll';
        state.dir = (d === 'rtl') ? 'rtl' : 'ltr';
        state.anim = parseBool(a, true);
        state.spread = (sp === 'double' || sp === 'single') ? sp : (isMac ? 'double' : 'single');
      }

      function syncPrefsFromNative() {
        if (!window.ios_app || typeof window.ios_app.get_app_data !== 'function') return;
        Promise.all([
          window.ios_app.get_app_data(KEYS.mode).catch(function () { return null; }),
          window.ios_app.get_app_data(KEYS.dir).catch(function () { return null; }),
          window.ios_app.get_app_data(KEYS.anim).catch(function () { return null; }),
          window.ios_app.get_app_data(KEYS.spread).catch(function () { return null; })
        ]).then(function (res) {
          var changed = false;
          if (res[0] === 'paged' || res[0] === 'scroll') {
            writeLocal(KEYS.mode, res[0]);
            if (state.mode !== res[0]) { state.mode = res[0]; changed = true; }
          }
          if (res[1] === 'ltr' || res[1] === 'rtl') {
            writeLocal(KEYS.dir, res[1]);
            if (state.dir !== res[1]) { state.dir = res[1]; changed = true; }
          }
          if (res[2] !== null && res[2] !== undefined) {
            var b = parseBool(res[2], state.anim);
            writeLocal(KEYS.anim, b);
            if (state.anim !== b) { state.anim = b; changed = true; }
          }
          if (res[3] === 'double' || res[3] === 'single') {
            writeLocal(KEYS.spread, res[3]);
            if (state.spread !== res[3]) { state.spread = res[3]; changed = true; }
          }
          if (changed) {
            applyMode(true);
            refreshPanelUI();
            refreshBottomButtonUI();
          } else {
            notifyNativeMode();
          }
        });
      }

      // MARK: - 样式注入

      function injectStyles() {
        if (document.getElementById('bzmh-pager-style')) return;
        var st = document.createElement('style');
        st.id = 'bzmh-pager-style';
        st.textContent = [
          'html.bzmh-paged-active, body.bzmh-paged-active { overflow: hidden !important; height: 100% !important; overscroll-behavior: none !important; background: #000 !important; }',
          'body.bzmh-paged-active .chapter-main, body.bzmh-paged-active #bottom, body.bzmh-paged-active #bzmh-chapter-end { visibility: hidden !important; pointer-events: none !important; }',
          '#bzmh-pager-stage { position: fixed; inset: 0; z-index: 5; background: #000; overflow: hidden; display: none; touch-action: pan-y; user-select: none; -webkit-user-select: none; }',
          'body.bzmh-paged-active #bzmh-pager-stage { display: block; }',
          '.bzmh-pager-slot { position: absolute; inset: 0; width: 100%; height: 100%; background: #000; will-change: transform; overflow-x: hidden; overflow-y: hidden; -webkit-overflow-scrolling: touch; display: flex; align-items: center; justify-content: center; }',
          '.bzmh-pager-slot.is-tall { display: block; overflow-y: auto; }',
          '.bzmh-pager-slot.is-shadow { box-shadow: -14px 0 32px rgba(0,0,0,.65), 14px 0 32px rgba(0,0,0,.65); }',
          '.bzmh-pager-img { display: block; max-width: 100%; max-height: 100%; width: auto; height: auto; object-fit: contain; pointer-events: none; -webkit-user-drag: none; }',
          '.bzmh-pager-slot.is-tall .bzmh-pager-img { width: 100%; max-height: none; height: auto; margin: 0 auto; }',
          '.bzmh-pager-spread { position: relative; width: 100%; height: 100%; display: flex; align-items: center; justify-content: center; gap: 0; padding: 0 56px; box-sizing: border-box; }',
          '.bzmh-pager-half { position: relative; flex: 1 1 50%; max-width: 50%; height: 100%; display: flex; align-items: center; overflow: hidden; }',
          '.bzmh-pager-half.is-left { justify-content: flex-end; }',
          '.bzmh-pager-half.is-right { justify-content: flex-start; }',
          '.bzmh-pager-half .bzmh-pager-img { max-width: 100%; max-height: 100%; width: auto; height: auto; object-fit: contain; }',
          '.bzmh-pager-spine { position: absolute; top: 0; bottom: 0; left: 50%; width: 22px; transform: translateX(-50%); pointer-events: none; background: linear-gradient(90deg, rgba(0,0,0,0) 0%, rgba(0,0,0,.38) 46%, rgba(255,255,255,.06) 50%, rgba(0,0,0,.38) 54%, rgba(0,0,0,0) 100%); z-index: 2; }',
          '.bzmh-pager-edge-btn { position: fixed; top: 50%; transform: translateY(-50%); width: 44px; height: 44px; border-radius: 999px; border: 1px solid rgba(255,255,255,.24); background: rgba(255,255,255,.14); backdrop-filter: blur(22px) saturate(1.6); -webkit-backdrop-filter: blur(22px) saturate(1.6); color: #fff; font-size: 24px; line-height: 1; font-weight: 400; display: none; align-items: center; justify-content: center; cursor: pointer; z-index: 9; box-shadow: 0 8px 24px rgba(0,0,0,.36); transition: background .18s ease, opacity .2s ease, transform .15s ease; }',
          '.bzmh-pager-edge-btn:hover { background: rgba(255,255,255,.26); }',
          '.bzmh-pager-edge-btn:active { transform: translateY(-50%) scale(.92); }',
          '#bzmh-pager-prev { left: 18px; }',
          '#bzmh-pager-next { right: 18px; }',
          'body.bzmh-paged-active.bzmh-mac-desktop .bzmh-pager-edge-btn { display: flex; }',
          'body.bzmh-panel-open .bzmh-pager-edge-btn { opacity: 0; pointer-events: none; }',
          '.bzmh-pager-placeholder { position: absolute; inset: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 10px; color: rgba(255,255,255,.55); font-size: 14px; pointer-events: none; }',
          '.bzmh-pager-placeholder.is-error { pointer-events: auto; }',
          '.bzmh-pager-spinner { width: 26px; height: 26px; border: 2.5px solid rgba(255,255,255,.18); border-top-color: #fff; border-radius: 50%; animation: bzmhPagerSpin .8s linear infinite; }',
          '@keyframes bzmhPagerSpin { to { transform: rotate(360deg); } }',
          '.bzmh-pager-retry { margin-top: 4px; padding: 7px 16px; border-radius: 16px; border: 1px solid rgba(255,255,255,.28); background: rgba(255,255,255,.12); color: #fff; font-size: 13px; cursor: pointer; }',
          '#bzmh-pager-badge { position: fixed; right: 12px; bottom: calc(min(env(safe-area-inset-bottom), 34px) + 10px); z-index: 8; padding: 3px 9px; border-radius: 10px; background: rgba(0,0,0,.52); color: rgba(255,255,255,.82); font-size: 11px; font-weight: 600; letter-spacing: .3px; pointer-events: none; display: none; font-variant-numeric: tabular-nums; backdrop-filter: blur(6px); -webkit-backdrop-filter: blur(6px); }',
          'body.bzmh-paged-active #bzmh-pager-badge { display: block; }',
          'body.bzmh-paged-bars-open #bzmh-pager-badge { opacity: 0; }',
          '#bzmh-pager-scrubber { position: fixed; left: 0; right: 0; bottom: calc(50px + min(env(safe-area-inset-bottom), 34px)); z-index: 10; padding: 10px 16px 8px; background: rgba(28,28,30,.94); border-top: 1px solid rgba(255,255,255,.08); display: none; align-items: center; gap: 12px; backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); }',
          'body.bzmh-paged-active.bzmh-paged-bars-open #bzmh-pager-scrubber { display: flex; }',
          'body.bzmh-panel-open #bzmh-pager-scrubber { display: none !important; }',
          '#bzmh-pager-scrubber input[type=range] { flex: 1; -webkit-appearance: none; appearance: none; height: 4px; border-radius: 2px; background: rgba(255,255,255,.22); outline: none; }',
          '#bzmh-pager-scrubber input[type=range]::-webkit-slider-thumb { -webkit-appearance: none; appearance: none; width: 18px; height: 18px; border-radius: 50%; background: #fff; box-shadow: 0 2px 6px rgba(0,0,0,.45); cursor: pointer; }',
          '.bzmh-pager-scrub-num { min-width: 52px; text-align: right; color: rgba(255,255,255,.88); font-size: 12px; font-weight: 600; font-variant-numeric: tabular-nums; }',
          '#bzmh-reader-panel-backdrop { position: fixed; inset: 0; z-index: 1000; background: rgba(0,0,0,.38); display: none; }',
          '#bzmh-reader-panel-backdrop.is-open { display: block; }',
          '#bzmh-reader-panel { position: fixed; left: 0; right: 0; bottom: 0; max-width: 560px; margin: 0 auto; z-index: 1001; background: rgba(28,28,32,.96); border-top-left-radius: 18px; border-top-right-radius: 18px; border-top: 1px solid rgba(255,255,255,.12); padding: 14px 18px calc(min(env(safe-area-inset-bottom), 34px) + 18px); color: #fff; font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; transform: translateY(104%); transition: transform .24s cubic-bezier(.22,.61,.36,1); backdrop-filter: blur(22px); -webkit-backdrop-filter: blur(22px); box-shadow: 0 -10px 36px rgba(0,0,0,.5); }',
          '#bzmh-reader-panel.is-open { transform: translateY(0); }',
          '.bzmh-rp-head { display: flex; align-items: center; justify-content: space-between; margin-bottom: 14px; }',
          '.bzmh-rp-title { font-size: 15px; font-weight: 700; color: #fff; }',
          '.bzmh-rp-close { width: 28px; height: 28px; border-radius: 14px; border: 0; background: rgba(255,255,255,.12); color: rgba(255,255,255,.85); font-size: 16px; line-height: 28px; text-align: center; cursor: pointer; }',
          '.bzmh-rp-row { margin-bottom: 14px; }',
          '.bzmh-rp-row:last-child { margin-bottom: 0; }',
          '.bzmh-rp-row.is-muted { opacity: .45; }',
          '.bzmh-rp-label-line { display: flex; align-items: center; justify-content: space-between; margin-bottom: 8px; }',
          '.bzmh-rp-label { font-size: 13px; font-weight: 600; color: rgba(255,255,255,.86); }',
          '.bzmh-rp-hint { font-size: 11px; color: rgba(255,255,255,.52); margin-top: 6px; line-height: 1.4; }',
          '.bzmh-rp-seg { display: flex; gap: 8px; background: rgba(255,255,255,.07); padding: 4px; border-radius: 12px; }',
          '.bzmh-rp-seg button { flex: 1; height: 36px; border: 0; border-radius: 9px; background: transparent; color: rgba(255,255,255,.72); font-size: 13px; font-weight: 600; cursor: pointer; transition: background .16s ease, color .16s ease; }',
          '.bzmh-rp-seg button.is-active { background: #fff; color: #111; }',
          '.bzmh-rp-switch-row { display: flex; align-items: center; justify-content: space-between; padding: 2px 0; }',
          '.bzmh-rp-switch { position: relative; width: 48px; height: 28px; border-radius: 14px; border: 0; background: rgba(255,255,255,.22); cursor: pointer; transition: background .18s ease; padding: 0; flex-shrink: 0; }',
          '.bzmh-rp-switch::after { content: ""; position: absolute; left: 3px; top: 3px; width: 22px; height: 22px; border-radius: 50%; background: #fff; box-shadow: 0 1px 4px rgba(0,0,0,.35); transition: transform .18s ease; }',
          '.bzmh-rp-switch.is-on { background: #fff; }',
          '.bzmh-rp-switch.is-on::after { transform: translateX(20px); background: #111; }',
          '#bzmh-pager-toast { position: fixed; left: 50%; top: 50%; transform: translate(-50%, -50%); z-index: 1005; padding: 8px 16px; border-radius: 18px; background: rgba(0,0,0,.78); color: #fff; font-size: 13px; font-weight: 500; pointer-events: none; opacity: 0; transition: opacity .2s ease; }',
          '#bzmh-pager-toast.is-show { opacity: 1; }',
          '.comic-chapter .header { background-color: #1c1c1e !important; }',
          '.comic-chapter .bottom-bar { background-color: #1c1c1e !important; padding-bottom: min(env(safe-area-inset-bottom), 34px) !important; }',
          '.comic-chapter .bottom-bar .l-content { background-color: transparent !important; }',
          '.comic-chapter .bottom-bar-tool .view-mode.bzmh-rp-trigger { display: flex !important; }',
          '.comic-chapter .bottom-bar-tool .view-mode .bzmh-rp-icon { display: flex !important; align-items: center; justify-content: center; width: 24px; height: 24px; transition: transform .2s ease; }',
          '.comic-chapter .bottom-bar-tool .view-mode .bzmh-rp-icon svg { width: 24px; height: 24px; display: block; }',
          '.comic-chapter .bottom-bar-tool .view-mode.swipe .bzmh-rp-icon { transform: rotate(0deg); }',
          '.comic-chapter .bottom-bar-tool .view-mode.scroll .bzmh-rp-icon { transform: rotate(90deg); }',
          '.comic-chapter .header .btns.goto.bzmh-home-btn { display: flex !important; align-items: center; justify-content: flex-end; width: 40px !important; height: 32px; color: #fff; cursor: pointer; }',
          '.comic-chapter .header .btns.goto.bzmh-home-btn svg { width: 22px; height: 22px; display: block; }',
          '#bzmh-chapter-end, .bzmh-p1-chapter-end { background: #f5f5f7 !important; padding: 16px 14px calc(68px + min(env(safe-area-inset-bottom), 34px)) !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-card { background: #ffffff !important; border: 1px solid rgba(0,0,0,.08) !important; border-radius: 16px !important; padding: 16px !important; box-shadow: 0 4px 16px rgba(0,0,0,.05) !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-actions, #bzmh-chapter-end .bzmh-p1-state-mascot { display: none !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-card > div:first-child, #bzmh-chapter-end .bzmh-p1-chapter-end-head, #bzmh-chapter-end .bzmh-p1-chapter-end-meta { color: #666666 !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-card > div:first-child > :last-child, #bzmh-chapter-end .bzmh-p1-chapter-end-progress, #bzmh-chapter-end .bzmh-p1-chapter-end-count { color: #111111 !important; font-weight: 600 !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-primary { background: #111111 !important; background-image: none !important; color: #ffffff !important; border: 0 !important; border-radius: 12px !important; box-shadow: none !important; margin-bottom: 0 !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-primary * { color: #ffffff !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-primary svg { color: #ffffff !important; stroke: #ffffff !important; }',
          '#bzmh-chapter-end .bzmh-p1-chapter-end-primary:active { opacity: .82 !important; }',
          '#bzmh-chapter-end .bzmh-p1-state-title, #bzmh-chapter-end .bzmh-p1-chapter-recommend-title, #bzmh-chapter-end .bzmh-p1-chapter-recommend-item span { color: #111111 !important; }',
          '#bzmh-chapter-end .bzmh-p1-state-desc { color: #666666 !important; }',
          '@media (prefers-color-scheme: dark) {',
          '  #bzmh-chapter-end, .bzmh-p1-chapter-end { background: #000000 !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-card { background: #161618 !important; border: 1px solid rgba(255,255,255,.10) !important; box-shadow: none !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-card > div:first-child, #bzmh-chapter-end .bzmh-p1-chapter-end-head, #bzmh-chapter-end .bzmh-p1-chapter-end-meta { color: #a1a1aa !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-card > div:first-child > :last-child, #bzmh-chapter-end .bzmh-p1-chapter-end-progress, #bzmh-chapter-end .bzmh-p1-chapter-end-count { color: #ffffff !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-primary { background: #ffffff !important; color: #111111 !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-primary * { color: #111111 !important; }',
          '  #bzmh-chapter-end .bzmh-p1-chapter-end-primary svg { color: #111111 !important; stroke: #111111 !important; }',
          '  #bzmh-chapter-end .bzmh-p1-state-title, #bzmh-chapter-end .bzmh-p1-chapter-recommend-title, #bzmh-chapter-end .bzmh-p1-chapter-recommend-item span { color: #ffffff !important; }',
          '  #bzmh-chapter-end .bzmh-p1-state-desc { color: #a1a1aa !important; }',
          '}'
        ].join('\n');
        (document.head || document.documentElement).appendChild(st);
        document.querySelectorAll('#bzmh-chapter-end .bzmh-p1-chapter-end-actions').forEach(function (el) { el.remove(); });
      }

      function showMiniToast(text) {
        if (!toastEl) {
          toastEl = document.createElement('div');
          toastEl.id = 'bzmh-pager-toast';
          document.body.appendChild(toastEl);
        }
        toastEl.textContent = text;
        toastEl.classList.add('is-show');
        if (toastTimer) clearTimeout(toastTimer);
        toastTimer = setTimeout(function () {
          toastEl.classList.remove('is-show');
        }, 1400);
      }

      function haptic(style) {
        try {
          if (typeof send_app_msg === 'function') send_app_msg('trigger_haptic', [style || 'light']);
        } catch (e) {}
      }

      // MARK: - 收集章节图片

      function resolveImageURL(img) {
        if (!img) return '';
        var u = '';
        if (typeof window.resolve_chapter_img_src === 'function') {
          try { u = window.resolve_chapter_img_src(img) || ''; } catch (e) {}
        }
        if (!u) {
          u = img.getAttribute('src') || img.getAttribute('data-src') || '';
        }
        if (u && /^https?:\/\//i.test(u)) {
          return 'bzmhimg://' + u.replace(/^https?:\/\//i, '');
        }
        return u;
      }

      function fallbackHttpsURL(u) {
        if (!u) return '';
        if (u.indexOf('bzmhimg://') === 0) return 'https://' + u.slice(10);
        return u;
      }

      function collectImages() {
        var list = document.querySelectorAll('.chapter-main .comic-contain img.comic-contain__item');
        if (!list.length) {
          list = document.querySelectorAll('img.comic-contain__item:not([data-ticket-preview])');
        }
        origImgs = Array.prototype.slice.call(list);
        imgURLs = origImgs.map(resolveImageURL);
        imgDims = origImgs.map(function (el) {
          var w = parseInt(el.getAttribute('data-w') || el.getAttribute('width') || '0', 10) || el.naturalWidth || 0;
          var h = parseInt(el.getAttribute('data-h') || el.getAttribute('height') || '0', 10) || el.naturalHeight || 0;
          return { w: w, h: h };
        });
        if (state.index >= origImgs.length) state.index = Math.max(0, origImgs.length - 1);
      }

      function detectScrollCurrentIndex() {
        if (!origImgs.length) return 0;
        var mid = (window.innerHeight || 844) * 0.45;
        var best = 0;
        var bestDist = Infinity;
        for (var i = 0; i < origImgs.length; i++) {
          var r = origImgs[i].getBoundingClientRect();
          if (r.height <= 0) continue;
          if (r.top <= mid && r.bottom >= mid) return i;
          var dist = Math.min(Math.abs(r.top - mid), Math.abs(r.bottom - mid));
          if (dist < bestDist) { bestDist = dist; best = i; }
        }
        return best;
      }

      // MARK: - 顶栏 / 底栏控制

      function setBarsVisible(visible) {
        state.barsVisible = !!visible;
        var header = document.querySelector('.comic-chapter .header');
        var bottomBar = document.querySelector('.comic-chapter .bottom-bar');
        if (header) {
          header.style.transform = visible ? 'translateY(0)' : 'translateY(-100%)';
        }
        if (bottomBar) {
          if (visible) {
            bottomBar.style.transform = 'translateY(0)';
            bottomBar.classList.remove('bottom-bar-hide');
            bottomBar.classList.add('bottom-bar-show');
          } else {
            bottomBar.style.transform = '';
            bottomBar.classList.add('bottom-bar-hide');
            bottomBar.classList.remove('bottom-bar-show');
          }
        }
        document.body.classList.toggle('bzmh-paged-bars-open', state.mode === 'paged' && state.barsVisible);
      }

      function toggleBars() {
        if (state.panelOpen) {
          closePanel();
          return;
        }
        setBarsVisible(!state.barsVisible);
      }

      // MARK: - 阅读设置面板与底栏按钮

      function buildPanel() {
        if (panelEl) return;
        panelBackdrop = document.createElement('div');
        panelBackdrop.id = 'bzmh-reader-panel-backdrop';
        panelBackdrop.onclick = closePanel;

        panelEl = document.createElement('div');
        panelEl.id = 'bzmh-reader-panel';
        panelEl.innerHTML = [
          '<div class="bzmh-rp-head">',
          '  <span class="bzmh-rp-title">阅读设置</span>',
          '  <button type="button" class="bzmh-rp-close" aria-label="关闭">×</button>',
          '</div>',
          '<div class="bzmh-rp-row" data-rp-row="mode">',
          '  <div class="bzmh-rp-label-line"><span class="bzmh-rp-label">阅读方式</span></div>',
          '  <div class="bzmh-rp-seg">',
          '    <button type="button" data-rp-mode="scroll">上下滚动</button>',
          '    <button type="button" data-rp-mode="paged">左右翻页</button>',
          '  </div>',
          '</div>',
          '<div class="bzmh-rp-row" data-rp-row="spread" style="' + ((isMac || window.innerWidth >= 720) ? '' : 'display:none;') + '">',
          '  <div class="bzmh-rp-label-line"><span class="bzmh-rp-label">翻页布局</span></div>',
          '  <div class="bzmh-rp-seg">',
          '    <button type="button" data-rp-spread="double">双页（宽屏默认）</button>',
          '    <button type="button" data-rp-spread="single">单页</button>',
          '  </div>',
          '  <div class="bzmh-rp-hint" data-rp-spread-hint></div>',
          '</div>',
          '<div class="bzmh-rp-row" data-rp-row="dir">',
          '  <div class="bzmh-rp-label-line"><span class="bzmh-rp-label">翻页方向</span></div>',
          '  <div class="bzmh-rp-seg">',
          '    <button type="button" data-rp-dir="rtl">左翻下一页</button>',
          '    <button type="button" data-rp-dir="ltr">右翻下一页</button>',
          '  </div>',
          '  <div class="bzmh-rp-hint" data-rp-dir-hint></div>',
          '</div>',
          '<div class="bzmh-rp-row" data-rp-row="anim">',
          '  <div class="bzmh-rp-switch-row">',
          '    <div>',
          '      <div class="bzmh-rp-label">翻页动画</div>',
          '      <div class="bzmh-rp-hint" data-rp-anim-hint style="margin-top:2px;"></div>',
          '    </div>',
          '    <button type="button" class="bzmh-rp-switch" data-rp-anim aria-label="翻页动画"></button>',
          '  </div>',
          '</div>'
        ].join('');

        document.body.appendChild(panelBackdrop);
        document.body.appendChild(panelEl);

        panelEl.querySelector('.bzmh-rp-close').onclick = closePanel;

        panelEl.querySelectorAll('[data-rp-mode]').forEach(function (btn) {
          btn.onclick = function () {
            var next = btn.getAttribute('data-rp-mode');
            if (next === state.mode) return;
            haptic('light');
            if (next === 'paged') {
              collectImages();
              state.index = detectScrollCurrentIndex();
            }
            var prevIndex = state.index;
            state.mode = next;
            savePref(KEYS.mode, next);
            applyMode(false, prevIndex);
            refreshPanelUI();
            refreshBottomButtonUI();
          };
        });

        panelEl.querySelectorAll('[data-rp-dir]').forEach(function (btn) {
          btn.onclick = function () {
            var next = btn.getAttribute('data-rp-dir');
            haptic('light');
            state.dir = next;
            savePref(KEYS.dir, next);
            if (state.mode !== 'paged') {
              collectImages();
              state.index = detectScrollCurrentIndex();
              state.mode = 'paged';
              savePref(KEYS.mode, 'paged');
              applyMode(false, state.index);
              refreshBottomButtonUI();
            } else {
              renderSlots(false);
            }
            refreshPanelUI();
          };
        });

        panelEl.querySelectorAll('[data-rp-spread]').forEach(function (btn) {
          btn.onclick = function () {
            var next = btn.getAttribute('data-rp-spread');
            if (next === state.spread && state.mode === 'paged') return;
            haptic('light');
            state.spread = next;
            savePref(KEYS.spread, next);
            if (state.mode !== 'paged') {
              collectImages();
              state.index = detectScrollCurrentIndex();
              state.mode = 'paged';
              savePref(KEYS.mode, 'paged');
              applyMode(false, state.index);
              refreshBottomButtonUI();
            } else {
              rebuildSpreads(state.index);
              renderSlots(true);
            }
            refreshPanelUI();
          };
        });

        panelEl.querySelector('[data-rp-anim]').onclick = function () {
          haptic('light');
          state.anim = !state.anim;
          savePref(KEYS.anim, state.anim);
          refreshPanelUI();
        };

        refreshPanelUI();
      }

      function refreshPanelUI() {
        if (!panelEl) return;
        panelEl.querySelectorAll('[data-rp-mode]').forEach(function (b) {
          b.classList.toggle('is-active', b.getAttribute('data-rp-mode') === state.mode);
        });
        panelEl.querySelectorAll('[data-rp-dir]').forEach(function (b) {
          b.classList.toggle('is-active', b.getAttribute('data-rp-dir') === state.dir);
        });
        panelEl.querySelectorAll('[data-rp-spread]').forEach(function (b) {
          b.classList.toggle('is-active', b.getAttribute('data-rp-spread') === state.spread);
        });
        var isPaged = state.mode === 'paged';
        var spreadRow = panelEl.querySelector('[data-rp-row="spread"]');
        var dirRow = panelEl.querySelector('[data-rp-row="dir"]');
        var animRow = panelEl.querySelector('[data-rp-row="anim"]');
        if (spreadRow) {
          spreadRow.style.display = (isMac || (window.innerWidth || 0) >= 720) ? '' : 'none';
          spreadRow.classList.toggle('is-muted', !isPaged);
        }
        if (dirRow) dirRow.classList.toggle('is-muted', !isPaged);
        if (animRow) animRow.classList.toggle('is-muted', !isPaged);
        var spreadHint = panelEl.querySelector('[data-rp-spread-hint]');
        if (spreadHint) {
          if (state.spread === 'double' && (window.innerWidth || 0) < DUAL_MIN_WIDTH) {
            spreadHint.textContent = '当前窗口窄于 860px，已自动切换为单页；拉宽后自动恢复双页';
          } else if (state.spread === 'double') {
            spreadHint.textContent = '宽屏同时呈现两页并带翻页动画，跨页横图自动居中单页展示';
          } else {
            spreadHint.textContent = '当前：每次展示单页内容';
          }
        }

        var dirHint = panelEl.querySelector('[data-rp-dir-hint]');
        if (dirHint) {
          if (!isPaged) {
            dirHint.textContent = '选择任一方向可自动切换为左右翻页模式';
          } else if (state.dir === 'rtl') {
            dirHint.textContent = '当前：点左侧或向右滑 → 下一页；点右侧或向左滑 → 上一页';
          } else {
            dirHint.textContent = '当前：点右侧或向左滑 → 下一页；点左侧或向右滑 → 上一页';
          }
        }

        var sw = panelEl.querySelector('[data-rp-anim]');
        var animHint = panelEl.querySelector('[data-rp-anim-hint]');
        if (sw) sw.classList.toggle('is-on', state.anim);
        if (animHint) {
          animHint.textContent = state.anim ? '已开启：翻页时平滑跟手滑动过渡' : '已关闭：点击或滑动后瞬时切页';
        }
      }

      function openPanel() {
        buildPanel();
        refreshPanelUI();
        state.panelOpen = true;
        document.body.classList.add('bzmh-panel-open');
        panelBackdrop.classList.add('is-open');
        panelEl.classList.add('is-open');
      }

      function closePanel() {
        if (!panelEl) return;
        state.panelOpen = false;
        document.body.classList.remove('bzmh-panel-open');
        panelBackdrop.classList.remove('is-open');
        panelEl.classList.remove('is-open');
      }

      var HOME_ICON_SVG =
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
          '<path d="M3.5 10.6L12 3.5l8.5 7.1"></path>' +
          '<path d="M5.8 9.2V19a1.5 1.5 0 0 0 1.5 1.5h9.4a1.5 1.5 0 0 0 1.5-1.5V9.2"></path>' +
          '<path d="M9.8 20.5v-5.3a1.2 1.2 0 0 1 1.2-1.2h2a1.2 1.2 0 0 1 1.2 1.2v5.3"></path>' +
        '</svg>';

      function wireHeaderHomeButton() {
        var btn = document.querySelector('.comic-chapter .header .btns.goto');
        if (!btn) return;
        btn.classList.add('bzmh-home-btn');
        btn.setAttribute('aria-label', '返回首页');
        btn.removeAttribute('onclick');
        btn.innerHTML = HOME_ICON_SVG;
        btn.onclick = function (e) {
          if (e) { e.preventDefault(); e.stopPropagation(); }
          haptic('light');
          if (typeof send_app_msg === 'function') {
            send_app_msg('call_page', ['home']);
          } else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.app_callback_handler) {
            window.webkit.messageHandlers.app_callback_handler.postMessage(
              JSON.stringify({ method: 'call_page', params: ['home'] })
            );
          }
        };
      }

      var MODE_ICON_SVG =
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
          '<rect x="2.8" y="2.8" width="18.4" height="18.4" rx="2.8"></rect>' +
          '<line x1="12" y1="2.8" x2="12" y2="21.2"></line>' +
          '<polyline points="9.1,9.6 6.8,12 9.1,14.4"></polyline>' +
          '<polyline points="14.9,9.6 17.2,12 14.9,14.4"></polyline>' +
        '</svg>';

      function wireBottomModeButton() {
        var btn = document.querySelector('.comic-chapter .bottom-bar .view-mode');
        if (!btn) {
          var lContent = document.querySelector('.comic-chapter .bottom-bar .l-content');
          if (!lContent) return;
          btn = document.createElement('div');
          btn.className = 'view-mode scroll';
          btn.innerHTML = '<i class="bzmh-rp-icon">' + MODE_ICON_SVG + '</i><span>翻页</span>';
          var children = lContent.children;
          if (children.length >= 2) lContent.insertBefore(btn, children[2]);
          else lContent.appendChild(btn);
        } else {
          var iconEl = btn.querySelector('i');
          if (iconEl) {
            iconEl.className = 'bzmh-rp-icon';
            iconEl.innerHTML = MODE_ICON_SVG;
          } else {
            var newIcon = document.createElement('i');
            newIcon.className = 'bzmh-rp-icon';
            newIcon.innerHTML = MODE_ICON_SVG;
            btn.insertBefore(newIcon, btn.firstChild);
          }
        }
        btn.classList.add('bzmh-rp-trigger');
        btn.style.display = 'flex';
        btn.removeAttribute('onclick');
        btn.onclick = function (e) {
          if (e) { e.preventDefault(); e.stopPropagation(); }
          if (state.panelOpen) closePanel();
          else openPanel();
        };
        window.toggle_view_mode = function () {
          if (state.panelOpen) closePanel();
          else openPanel();
        };
        refreshBottomButtonUI();
      }

      function refreshBottomButtonUI() {
        var btn = document.querySelector('.comic-chapter .bottom-bar .view-mode');
        if (!btn) return;
        var isPaged = state.mode === 'paged';
        btn.classList.toggle('swipe', isPaged);
        btn.classList.toggle('scroll', !isPaged);
        var toSwipe = btn.querySelector('#change_to_swipe_mode');
        var toScroll = btn.querySelector('#change_to_scroll_mode');
        if (toSwipe && toScroll) {
          toSwipe.textContent = isPaged ? '翻页设置' : '阅读模式';
          toSwipe.style.display = 'block';
          toScroll.style.display = 'none';
        } else {
          var sp = btn.querySelector('span');
          if (sp) sp.textContent = isPaged ? '翻页设置' : '阅读模式';
        }
      }

      // MARK: - 3 槽位虚拟化翻页舞台

      function buildStage() {
        if (stageEl) return;
        stageEl = document.createElement('div');
        stageEl.id = 'bzmh-pager-stage';

        function makeSlot() {
          var s = document.createElement('div');
          s.className = 'bzmh-pager-slot';
          stageEl.appendChild(s);
          return s;
        }
        slots = { left: makeSlot(), center: makeSlot(), right: makeSlot() };
        document.body.appendChild(stageEl);

        if (isMac) {
          edgePrevBtn = document.createElement('button');
          edgePrevBtn.id = 'bzmh-pager-prev';
          edgePrevBtn.type = 'button';
          edgePrevBtn.className = 'bzmh-pager-edge-btn';
          edgePrevBtn.setAttribute('aria-label', '向左翻页');
          edgePrevBtn.textContent = '‹';
          edgePrevBtn.onclick = function (e) {
            if (e) { e.preventDefault(); e.stopPropagation(); }
            turnPage(state.dir === 'rtl' ? 1 : -1, false);
          };
          edgeNextBtn = document.createElement('button');
          edgeNextBtn.id = 'bzmh-pager-next';
          edgeNextBtn.type = 'button';
          edgeNextBtn.className = 'bzmh-pager-edge-btn';
          edgeNextBtn.setAttribute('aria-label', '向右翻页');
          edgeNextBtn.textContent = '›';
          edgeNextBtn.onclick = function (e) {
            if (e) { e.preventDefault(); e.stopPropagation(); }
            turnPage(state.dir === 'ltr' ? 1 : -1, false);
          };
          document.body.appendChild(edgePrevBtn);
          document.body.appendChild(edgeNextBtn);
        }

        badgeEl = document.createElement('div');
        badgeEl.id = 'bzmh-pager-badge';
        document.body.appendChild(badgeEl);

        scrubberEl = document.createElement('div');
        scrubberEl.id = 'bzmh-pager-scrubber';
        scrubberEl.innerHTML = '<input type="range" min="1" max="1" value="1"><span class="bzmh-pager-scrub-num">1 / 1</span>';
        document.body.appendChild(scrubberEl);
        scrubberRange = scrubberEl.querySelector('input[type=range]');
        scrubberText = scrubberEl.querySelector('.bzmh-pager-scrub-num');

        scrubberRange.addEventListener('input', function () {
          var target = parseInt(scrubberRange.value, 10) - 1;
          if (!isNaN(target) && target >= 0 && target < origImgs.length) {
            scrubberText.textContent = (target + 1) + ' / ' + origImgs.length;
          }
        });
        scrubberRange.addEventListener('change', function () {
          var target = parseInt(scrubberRange.value, 10) - 1;
          if (!isNaN(target) && target >= 0 && target < origImgs.length) {
            jumpTo(target);
          }
        });

        bindStageGestures();
      }

      function isDualActive() {
        return state.spread === 'double' && (window.innerWidth || 0) >= DUAL_MIN_WIDTH;
      }

      function isWideImage(idx) {
        var dim = imgDims[idx];
        if (!dim || !dim.w || !dim.h) return false;
        return (dim.w / dim.h) > 1.05;
      }

      function findSpreadForPage(pageIdx) {
        if (!spreads.length) return 0;
        for (var i = 0; i < spreads.length; i++) {
          if (spreads[i].indexOf(pageIdx) >= 0) return i;
        }
        return Math.max(0, Math.min(spreads.length - 1, pageIdx));
      }

      function rebuildSpreads(anchorPageIdx) {
        var dual = isDualActive();
        state.lastDualActive = dual;
        spreads = [];
        var n = origImgs.length;
        if (!dual) {
          for (var i = 0; i < n; i++) spreads.push([i]);
        } else {
          var k = 0;
          while (k < n) {
            if (isWideImage(k)) {
              spreads.push([k]);
              k += 1;
            } else if (k + 1 < n && !isWideImage(k + 1)) {
              spreads.push([k, k + 1]);
              k += 2;
            } else {
              spreads.push([k]);
              k += 1;
            }
          }
        }
        var targetPage = typeof anchorPageIdx === 'number' ? anchorPageIdx : state.index;
        state.spreadIndex = findSpreadForPage(targetPage);
        if (spreads[state.spreadIndex] && spreads[state.spreadIndex].length) {
          state.index = spreads[state.spreadIndex][0];
        }
      }

      function neighborSpreadIndex(side) {
        // side: 'left' | 'right'
        if (state.dir === 'ltr') {
          return side === 'left' ? state.spreadIndex - 1 : state.spreadIndex + 1;
        } else {
          return side === 'left' ? state.spreadIndex + 1 : state.spreadIndex - 1;
        }
      }

      function isTallImage(idx, imgEl) {
        var vw = window.innerWidth || 390;
        var vh = window.innerHeight || 844;
        var dim = imgDims[idx] || { w: 0, h: 0 };
        var w = (imgEl && imgEl.naturalWidth) || dim.w;
        var h = (imgEl && imgEl.naturalHeight) || dim.h;
        if (!w || !h) return false;
        return (h / w) > (vh / vw) * 1.35;
      }

      function mountSingleImage(container, idx, slotEl, slotKey, allowTall) {
        var url = imgURLs[idx] || resolveImageURL(origImgs[idx]);
        if (url) imgURLs[idx] = url;

        var ph = document.createElement('div');
        ph.className = 'bzmh-pager-placeholder';
        ph.innerHTML = '<div class="bzmh-pager-spinner"></div><div>第 ' + (idx + 1) + ' 页</div>';
        container.appendChild(ph);

        if (!url) {
          ph.innerHTML = '<div>第 ' + (idx + 1) + ' 页暂无图片</div>';
          return;
        }

        var img = document.createElement('img');
        img.className = 'bzmh-pager-img';
        img.decoding = 'async';
        if (allowTall && isTallImage(idx, null)) slotEl.classList.add('is-tall');

        function handleLoaded() {
          if (slotEl._spreadKey !== slotKey) return;
          if (ph.parentNode) ph.parentNode.removeChild(ph);
          if (allowTall) slotEl.classList.toggle('is-tall', isTallImage(idx, img));
          if (img.naturalWidth > 0 && img.naturalHeight > 0) {
            var prevWide = isWideImage(idx);
            imgDims[idx] = { w: img.naturalWidth, h: img.naturalHeight };
            if (isDualActive() && prevWide !== isWideImage(idx)) {
              rebuildSpreads(state.index);
              renderSlots(true);
            }
          }
        }

        img.onload = handleLoaded;

        var retriedFallback = false;
        img.onerror = function () {
          if (slotEl._spreadKey !== slotKey) return;
          if (!retriedFallback && url.indexOf('bzmhimg://') === 0) {
            retriedFallback = true;
            img.src = fallbackHttpsURL(url);
            return;
          }
          ph.classList.add('is-error');
          ph.innerHTML = '<div>第 ' + (idx + 1) + ' 页加载失败</div><button type="button" class="bzmh-pager-retry">点击重试</button>';
          var rbtn = ph.querySelector('.bzmh-pager-retry');
          if (rbtn) {
            rbtn.onclick = function (ev) {
              ev.stopPropagation();
              ph.classList.remove('is-error');
              ph.innerHTML = '<div class="bzmh-pager-spinner"></div><div>重新加载中…</div>';
              retriedFallback = false;
              var sep = url.indexOf('?') >= 0 ? '&' : '?';
              img.src = url + sep + 'chapter_img_retry=' + Date.now();
            };
          }
        };

        img.src = url;
        container.appendChild(img);
        if (img.complete && img.naturalWidth > 0) {
          handleLoaded();
        }
      }

      function populateSlot(slotEl, spIdx) {
        var pages = (spIdx >= 0 && spIdx < spreads.length) ? spreads[spIdx] : null;
        var slotKey = pages ? (pages.join('-') + ':' + state.dir) : ('empty:' + spIdx);
        if (slotEl._spreadKey === slotKey && slotEl._hasContent) return;
        slotEl._spreadKey = slotKey;
        slotEl.scrollTop = 0;
        slotEl.classList.remove('is-tall', 'is-shadow');
        slotEl.innerHTML = '';

        if (!pages || !pages.length) {
          slotEl._hasContent = false;
          return;
        }
        slotEl._hasContent = true;

        if (pages.length === 1) {
          mountSingleImage(slotEl, pages[0], slotEl, slotKey, !isDualActive());
          return;
        }

        // 双页跨页渲染：ltr 为 [左=p0, 右=p1]，rtl 为 [左=p1, 右=p0]
        var leftIdx = state.dir === 'rtl' ? pages[1] : pages[0];
        var rightIdx = state.dir === 'rtl' ? pages[0] : pages[1];
        var wrap = document.createElement('div');
        wrap.className = 'bzmh-pager-spread';

        var leftHalf = document.createElement('div');
        leftHalf.className = 'bzmh-pager-half is-left';
        var rightHalf = document.createElement('div');
        rightHalf.className = 'bzmh-pager-half is-right';
        var spine = document.createElement('div');
        spine.className = 'bzmh-pager-spine';

        wrap.appendChild(leftHalf);
        wrap.appendChild(spine);
        wrap.appendChild(rightHalf);
        slotEl.appendChild(wrap);

        mountSingleImage(leftHalf, leftIdx, slotEl, slotKey, false);
        mountSingleImage(rightHalf, rightIdx, slotEl, slotKey, false);
      }

      function positionSlots(offsetPx, animate) {
        if (!slots) return;
        var w = window.innerWidth || 390;
        var tr = animate ? 'transform 260ms cubic-bezier(.22,.61,.36,1)' : 'none';
        var showShadow = animate || Math.abs(offsetPx) > 1;
        slots.left.classList.toggle('is-shadow', showShadow);
        slots.center.classList.toggle('is-shadow', showShadow);
        slots.right.classList.toggle('is-shadow', showShadow);

        slots.left.style.transition = tr;
        slots.center.style.transition = tr;
        slots.right.style.transition = tr;

        slots.left.style.transform = 'translate3d(' + (-w + offsetPx).toFixed(1) + 'px,0,0)';
        slots.center.style.transform = 'translate3d(' + offsetPx.toFixed(1) + 'px,0,0)';
        slots.right.style.transform = 'translate3d(' + (w + offsetPx).toFixed(1) + 'px,0,0)';
      }

      function renderSlots(forceReset) {
        if (!slots) return;
        if (!spreads.length && origImgs.length) rebuildSpreads(state.index);
        if (forceReset) {
          slots.left._spreadKey = '';
          slots.center._spreadKey = '';
          slots.right._spreadKey = '';
        }
        populateSlot(slots.center, state.spreadIndex);
        populateSlot(slots.left, neighborSpreadIndex('left'));
        populateSlot(slots.right, neighborSpreadIndex('right'));
        positionSlots(0, false);
        updatePageIndicator();
        triggerPrefetchAndProgress();
      }

      function updatePageIndicator() {
        var total = origImgs.length || 1;
        var pages = spreads[state.spreadIndex] || [state.index];
        var first = Math.min(total, (pages[0] || 0) + 1);
        var last = Math.min(total, (pages[pages.length - 1] || 0) + 1);
        var label = (pages.length > 1 && last !== first) ? (first + '-' + last + ' / ' + total) : (first + ' / ' + total);
        if (badgeEl) badgeEl.textContent = label;
        if (scrubberRange) {
          scrubberRange.max = String(total);
          scrubberRange.value = String(first);
        }
        if (scrubberText) scrubberText.textContent = label;
      }

      function triggerPrefetchAndProgress() {
        var total = origImgs.length;
        if (!total) return;

        var curPages = spreads[state.spreadIndex] || [state.index];
        var lastPageInSpread = curPages[curPages.length - 1] || state.index;

        // 通知原生三级图片调度器聚焦当前跨页及后续两页
        var t1 = [];
        var t2 = [];
        for (var p = 0; p < curPages.length; p++) {
          if (imgURLs[curPages[p]]) t1.push(imgURLs[curPages[p]]);
        }
        if (lastPageInSpread + 1 < total && imgURLs[lastPageInSpread + 1]) t1.push(imgURLs[lastPageInSpread + 1]);
        if (lastPageInSpread + 2 < total && imgURLs[lastPageInSpread + 2]) t2.push(imgURLs[lastPageInSpread + 2]);
        if (lastPageInSpread + 3 < total && imgURLs[lastPageInSpread + 3]) t2.push(imgURLs[lastPageInSpread + 3]);
        if (state.index - 1 >= 0 && imgURLs[state.index - 1]) t2.push(imgURLs[state.index - 1]);
        try {
          if (typeof send_app_msg === 'function' && (t1.length || t2.length)) {
            send_app_msg('image_tier_focus', [t1, t2, state.index]);
          }
        } catch (e) {}

        // 读到后半段时预热下一话
        if (!state.prefetchSent && lastPageInSpread >= Math.floor(total * 0.5)) {
          var comicId = chapterRoot.getAttribute('data-comic-id') || '';
          var nextSec = chapterRoot.getAttribute('data-next-section-slot');
          var nextChap = parseInt(chapterRoot.getAttribute('data-next-chapter-slot') || '-1', 10);
          if (comicId && !isNaN(nextChap) && nextChap >= 0 && typeof send_app_msg === 'function') {
            state.prefetchSent = true;
            send_app_msg('prefetch_chapter', [comicId, nextSec || '0', String(nextChap)]);
          }
        }

        // 到达最后一页时标记本章已读完
        if (!state.doneSent && lastPageInSpread >= total - 1) {
          state.doneSent = true;
          var cid = chapterRoot.getAttribute('data-comic-id') || '';
          var slot = parseInt(chapterRoot.getAttribute('data-chapter-slot') || '-1', 10);
          if (cid && !isNaN(slot) && slot >= 0 && typeof send_app_msg === 'function') {
            send_app_msg('archive_mark_done', [cid, slot]);
          }
        }
      }

      // MARK: - 翻页动作与章节衔接

      function goToPrevChapter() {
        var prevBtn = document.getElementById('prev-chapter');
        if (prevBtn && !prevBtn.classList.contains('disable')) {
          showMiniToast('上一话');
          prevBtn.click();
        } else {
          showMiniToast('已经是第一页了');
        }
      }

      function goToNextChapter() {
        var nextBtn = document.getElementById('next-chapter');
        if (nextBtn && !nextBtn.classList.contains('disable')) {
          showMiniToast('下一话');
          nextBtn.click();
          return;
        }
        var comicId = chapterRoot.getAttribute('data-comic-id') || '';
        var nextSec = parseInt(chapterRoot.getAttribute('data-next-section-slot') || '-1', 10);
        var nextChap = parseInt(chapterRoot.getAttribute('data-next-chapter-slot') || '-1', 10);
        if (comicId && !isNaN(nextChap) && nextChap >= 0 && typeof send_app_msg === 'function') {
          showMiniToast('下一话');
          send_app_msg('call_page', ['chapter', comicId, isNaN(nextSec) || nextSec < 0 ? 0 : nextSec, nextChap]);
          return;
        }
        var pop = document.getElementById('pop');
        if (pop) {
          pop.style.display = 'block';
        } else {
          showMiniToast('已是最新一话');
        }
      }

      function jumpTo(targetIdx) {
        if (targetIdx < 0 || targetIdx >= origImgs.length) return;
        state.spreadIndex = findSpreadForPage(targetIdx);
        state.index = (spreads[state.spreadIndex] && spreads[state.spreadIndex][0]) || targetIdx;
        renderSlots(false);
      }

      /// delta: +1 下一个跨页，-1 上一个跨页
      function turnPage(delta, fromDrag) {
        if (state.animating) return;
        var targetSp = state.spreadIndex + delta;
        if (targetSp < 0) {
          if (fromDrag) positionSlots(0, state.anim);
          goToPrevChapter();
          return;
        }
        if (targetSp >= spreads.length) {
          if (fromDrag) positionSlots(0, state.anim);
          goToNextChapter();
          return;
        }

        if (state.barsVisible) setBarsVisible(false);

        var nextPageIdx = (spreads[targetSp] && spreads[targetSp][0]) || 0;
        if (!state.anim) {
          state.spreadIndex = targetSp;
          state.index = nextPageIdx;
          renderSlots(false);
          return;
        }

        // 计算视觉滑动方向：
        // ltr 下，下一页从右侧滑入（整体左移 -w），上一页从左侧滑入（整体右移 +w）
        // rtl 下，下一页从左侧滑入（整体右移 +w），上一页从右侧滑入（整体左移 -w）
        var w = window.innerWidth || 390;
        var moveDir = (state.dir === 'ltr') ? -delta : delta;
        var targetOffset = moveDir * w;

        state.animating = true;
        positionSlots(targetOffset, true);

        setTimeout(function () {
          state.animating = false;
          state.spreadIndex = targetSp;
          state.index = nextPageIdx;
          // 旋转槽位引用，避免刚滑入的新当前页重新渲染闪烁
          if (moveDir < 0) {
            var oldLeft = slots.left;
            slots.left = slots.center;
            slots.center = slots.right;
            slots.right = oldLeft;
          } else {
            var oldRight = slots.right;
            slots.right = slots.center;
            slots.center = slots.left;
            slots.left = oldRight;
          }
          renderSlots(false);
        }, 265);
      }

      // MARK: - 手势与热区

      function bindStageGestures() {
        if (!stageEl || stageEl.__bzmhGesturesBound) return;
        stageEl.__bzmhGesturesBound = true;

        stageEl.addEventListener('touchstart', function (e) {
          if (state.mode !== 'paged') return;
          e.stopPropagation();
          if (state.animating || !e.touches || e.touches.length !== 1) return;
          state.dragging = true;
          state.lockAxis = null;
          state.startX = e.touches[0].clientX;
          state.startY = e.touches[0].clientY;
          state.startTime = Date.now();
          state.dragX = 0;
        }, { passive: true });

        stageEl.addEventListener('touchmove', function (e) {
          if (state.mode !== 'paged') return;
          e.stopPropagation();
          if (!state.dragging || state.animating || !e.touches || e.touches.length !== 1) return;
          var dx = e.touches[0].clientX - state.startX;
          var dy = e.touches[0].clientY - state.startY;
          if (!state.lockAxis) {
            if (Math.abs(dx) < 8 && Math.abs(dy) < 8) return;
            state.lockAxis = Math.abs(dx) >= Math.abs(dy) ? 'x' : 'y';
          }
          if (state.lockAxis !== 'x') return;
          e.preventDefault();
          state.dragX = dx;
          if (state.anim) {
            // 边界阻尼
            var side = dx > 0 ? 'left' : 'right';
            var nSp = neighborSpreadIndex(side);
            var clamped = (nSp < 0 || nSp >= spreads.length) ? dx * 0.32 : dx;
            positionSlots(clamped, false);
          }
        }, { passive: false });

        function finishTouch(e) {
          if (state.mode !== 'paged') return;
          if (e) e.stopPropagation();
          if (!state.dragging) return;
          state.dragging = false;

          var elapsed = Date.now() - state.startTime;
          var endX = (e && e.changedTouches && e.changedTouches[0]) ? e.changedTouches[0].clientX : state.startX + state.dragX;
          var endY = (e && e.changedTouches && e.changedTouches[0]) ? e.changedTouches[0].clientY : state.startY;
          var dx = endX - state.startX;
          var dy = endY - state.startY;

          state.lastTouchTime = Date.now();
          // 1. 轻触点击（位移极小）
          if (state.lockAxis === null && Math.abs(dx) < 12 && Math.abs(dy) < 12 && elapsed < 350) {
            handleTap(endX);
            return;
          }

          // 2. 横向滑动翻页
          if (state.lockAxis === 'x') {
            var w = window.innerWidth || 390;
            var threshold = Math.min(80, w * 0.18);
            var isQuickFlick = Math.abs(dx) > 28 && elapsed < 260;
            if (Math.abs(dx) >= threshold || isQuickFlick) {
              // dx < 0 表示向左滑（手指右→左），dx > 0 表示向右滑（手指左→右）
              var delta = (state.dir === 'ltr') ? (dx < 0 ? 1 : -1) : (dx > 0 ? 1 : -1);
              turnPage(delta, true);
            } else if (state.anim) {
              positionSlots(0, true);
            }
          }
          state.lockAxis = null;
          state.dragX = 0;
        }

        stageEl.addEventListener('touchend', finishTouch, { passive: true });
        stageEl.addEventListener('touchcancel', function (e) {
          if (state.mode !== 'paged') return;
          e.stopPropagation();
          state.dragging = false;
          state.lockAxis = null;
          state.dragX = 0;
          if (state.anim) positionSlots(0, true);
        }, { passive: true });

        // 桌面端鼠标点击热区（过滤刚刚结束的触屏事件，避免移动端重复触发）
        stageEl.addEventListener('click', function (e) {
          if (state.mode !== 'paged') return;
          if (Date.now() - state.lastTouchTime < 450) return;
          if (e.target && e.target.closest && e.target.closest('button')) return;
          handleTap(e.clientX);
        });

        // 原生 Mac 键盘方向键 / 触控板双指横滑统一入口（自动适配 LTR/RTL，防止与 DOM 事件重复触发）
        window.__bzmhPagerNav = function (visualDir) {
          if (state.mode !== 'paged' || state.panelOpen) return false;
          window.__bzmhLastNativeNavAt = Date.now();
          if (visualDir === 'left') {
            turnPage(state.dir === 'rtl' ? 1 : -1, false);
            return true;
          }
          if (visualDir === 'right') {
            turnPage(state.dir === 'ltr' ? 1 : -1, false);
            return true;
          }
          return false;
        };

        // 桌面端滚轮 / Mac 触控板双指滑动翻页（累积位移，兼容触控板细粒度帧事件，节流 400ms 防惯性连跳）
        if (!window.__bzmhPagerWheelBound) {
          window.__bzmhPagerWheelBound = true;
          var wheelAccX = 0;
          var wheelAccY = 0;
          var wheelLastEventAt = 0;
          document.addEventListener('wheel', function (e) {
            if (state.mode !== 'paged' || state.panelOpen) return;
            var absX = Math.abs(e.deltaX);
            var absY = Math.abs(e.deltaY);
            if (absX < 0.5 && absY < 0.5) return;
            var isHoriz = absX > absY;
            if (!isHoriz && slots && slots.center && slots.center.classList.contains('is-tall')) return;
            e.preventDefault();

            var now = Date.now();
            if (now - wheelLastEventAt > 140) {
              wheelAccX = 0;
              wheelAccY = 0;
            }
            wheelLastEventAt = now;

            if (now - (window.__bzmhLastNativeNavAt || 0) < 380 || now - state.lastWheelTime < 400) {
              wheelAccX = 0;
              wheelAccY = 0;
              return;
            }

            if (isHoriz) {
              wheelAccX += e.deltaX;
              if (Math.abs(wheelAccX) >= 36) {
                var dirX = wheelAccX > 0 ? 1 : -1;
                wheelAccX = 0;
                wheelAccY = 0;
                state.lastWheelTime = now;
                var deltaXDir = (state.dir === 'ltr') ? dirX : -dirX;
                turnPage(deltaXDir, false);
              }
            } else {
              wheelAccY += e.deltaY;
              if (Math.abs(wheelAccY) >= 48) {
                var dirY = wheelAccY > 0 ? 1 : -1;
                wheelAccX = 0;
                wheelAccY = 0;
                state.lastWheelTime = now;
                turnPage(dirY, false);
              }
            }
          }, { passive: false });
        }

        // 桌面端键盘快捷键（← / → / Space / Shift+Space / Esc）
        if (!window.__bzmhPagerKeyBound) {
          window.__bzmhPagerKeyBound = true;
          document.addEventListener('keydown', function (e) {
            if (state.mode !== 'paged') return;
            var tag = e.target && e.target.tagName ? e.target.tagName.toLowerCase() : '';
            if (tag === 'input' || tag === 'textarea' || tag === 'select') return;
            if (e.key === 'Escape') {
              if (state.panelOpen) { e.preventDefault(); closePanel(); }
              else if (state.barsVisible) { e.preventDefault(); setBarsVisible(false); }
              return;
            }
            if (state.panelOpen) return;
            if (Date.now() - (window.__bzmhLastNativeNavAt || 0) < 120) return;
            if (e.key === 'ArrowLeft') {
              e.preventDefault();
              turnPage(state.dir === 'rtl' ? 1 : -1, false);
            } else if (e.key === 'ArrowRight') {
              e.preventDefault();
              turnPage(state.dir === 'ltr' ? 1 : -1, false);
            } else if (e.key === ' ' || e.code === 'Space') {
              e.preventDefault();
              turnPage(e.shiftKey ? -1 : 1, false);
            }
          });
        }
      }

      function handleTap(clientX) {
        if (state.panelOpen) {
          closePanel();
          return;
        }
        if (state.barsVisible) {
          setBarsVisible(false);
          return;
        }
        var w = window.innerWidth || 390;
        var ratio = clientX / w;
        if (ratio < 0.32) {
          // 点击左侧热区：rtl 时为下一页，ltr 时为上一页
          turnPage(state.dir === 'rtl' ? 1 : -1, false);
        } else if (ratio > 0.68) {
          // 点击右侧热区：ltr 时为下一页，rtl 时为上一页
          turnPage(state.dir === 'ltr' ? 1 : -1, false);
        } else {
          toggleBars();
        }
      }

      // MARK: - 模式应用

      function applyMode(isInit, scrollBackIndex) {
        var isPaged = state.mode === 'paged';
        notifyNativeMode();

        if (isPaged) {
          collectImages();
          rebuildSpreads(state.index);
          buildStage();
          document.documentElement.classList.add('bzmh-paged-active');
          document.body.classList.add('bzmh-paged-active');
          if (isMac) document.body.classList.add('bzmh-mac-desktop');
          setBarsVisible(false);
          renderSlots(true);
        } else {
          document.documentElement.classList.remove('bzmh-paged-active');
          document.body.classList.remove('bzmh-paged-active', 'bzmh-paged-bars-open');
          if (!isInit && typeof scrollBackIndex === 'number' && origImgs[scrollBackIndex]) {
            setTimeout(function () {
              try {
                origImgs[scrollBackIndex].scrollIntoView({ behavior: 'auto', block: 'start' });
              } catch (e) {}
            }, 30);
          }
        }
      }

      // MARK: - 启动

      function boot() {
        injectStyles();
        loadInitialPrefs();
        collectImages();
        wireHeaderHomeButton();
        wireBottomModeButton();
        applyMode(true);
        syncPrefsFromNative();

        // 若原站异步解锁最新章后才释放图片列表，自动补刷一次
        var mo = new MutationObserver(function () {
          var prevCount = origImgs.length;
          collectImages();
          if (origImgs.length !== prevCount && state.mode === 'paged') {
            rebuildSpreads(state.index);
            renderSlots(true);
          }
          var homeBtn = document.querySelector('.comic-chapter .header .btns.goto');
          if (homeBtn && !homeBtn.classList.contains('bzmh-home-btn')) {
            wireHeaderHomeButton();
          }
          var btn = document.querySelector('.comic-chapter .bottom-bar .view-mode');
          if (btn && !btn.classList.contains('bzmh-rp-trigger')) {
            wireBottomModeButton();
          }
        });
        mo.observe(chapterRoot, { childList: true, subtree: true, attributes: true, attributeFilter: ['style', 'hidden'] });

        window.addEventListener('resize', function () {
          if (state.mode === 'paged' && slots) {
            if (isDualActive() !== state.lastDualActive) {
              rebuildSpreads(state.index);
              renderSlots(true);
              refreshPanelUI();
            } else {
              positionSlots(0, false);
            }
          }
        });
      }

      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', boot, { once: true });
      } else {
        boot();
      }
    })();
    """#
}
