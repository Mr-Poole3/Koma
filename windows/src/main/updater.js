const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawn } = require('child_process');
const { app, shell } = require('electron');

const GITEE_OWNER = 'Cooper31';
const GITEE_REPO = 'koma-anime-feed';
const UA = 'Koma-Updater/1.0';

function normalizeVersion(raw) {
  return String(raw || '').trim().replace(/^[vV]/, '');
}

function compareSemver(a, b) {
  const pa = normalizeVersion(a).split('.').map((n) => parseInt(n, 10) || 0);
  const pb = normalizeVersion(b).split('.').map((n) => parseInt(n, 10) || 0);
  const len = Math.max(pa.length, pb.length);
  for (let i = 0; i < len; i++) {
    const va = pa[i] || 0;
    const vb = pb[i] || 0;
    if (va !== vb) return va > vb ? 1 : -1;
  }
  return 0;
}

class WindowsUpdater {
  constructor(store) {
    this.store = store;
  }

  get currentVersion() {
    return app.getVersion() || '1.0.0';
  }

  async _fetchJSON(url, timeoutMs = 12000) {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), timeoutMs);
    try {
      const res = await fetch(url, {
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

  _parseManifest(root) {
    if (!root || typeof root !== 'object') return null;
    const plat = root.platforms && root.platforms.windows;
    const version = normalizeVersion((plat && plat.version) || root.version || root.tag);
    const url = plat && plat.url;
    if (!version || !url) return null;
    return {
      version,
      build: (plat && plat.build) || root.build || 0,
      notes: (root.notes || '').trim(),
      downloadUrl: url,
      releasePageUrl: root.release_page || `https://gitee.com/${GITEE_OWNER}/${GITEE_REPO}/releases`,
      sha256: plat && plat.sha256 ? String(plat.sha256).trim().toLowerCase() : null,
      fileName: path.basename(new URL(url).pathname) || 'Koma-Windows-x64-Setup.exe',
    };
  }

  async fetchLatestRelease() {
    // 1. Gitee Contents API
    const apiObj = await this._fetchJSON(
      `https://gitee.com/api/v5/repos/${GITEE_OWNER}/${GITEE_REPO}/contents/version.json?ref=master`
    );
    if (apiObj && typeof apiObj.content === 'string') {
      try {
        const parsed = JSON.parse(Buffer.from(apiObj.content, 'base64').toString('utf8'));
        const info = this._parseManifest(parsed);
        if (info) return info;
      } catch (_) {}
    }

    // 2. Gitee Raw fallback
    const rawObj = await this._fetchJSON(
      `https://gitee.com/${GITEE_OWNER}/${GITEE_REPO}/raw/master/version.json`
    );
    const rawInfo = this._parseManifest(rawObj);
    if (rawInfo) return rawInfo;

    // 3. Gitee Releases Latest API fallback
    const rel = await this._fetchJSON(
      `https://gitee.com/api/v5/repos/${GITEE_OWNER}/${GITEE_REPO}/releases/latest`
    );
    if (rel && rel.tag_name) {
      const version = normalizeVersion(rel.tag_name);
      const assets = Array.isArray(rel.assets) ? rel.assets : [];
      const exe = assets.find((a) => String(a.name || '').toLowerCase().endsWith('.exe'));
      if (exe && exe.browser_download_url) {
        return {
          version,
          build: 0,
          notes: (rel.body || '').trim(),
          downloadUrl: exe.browser_download_url,
          releasePageUrl: `https://gitee.com/${GITEE_OWNER}/${GITEE_REPO}/releases/tag/${rel.tag_name}`,
          sha256: null,
          fileName: exe.name || 'Koma-Windows-x64-Setup.exe',
        };
      }
    }
    return null;
  }

  async checkForUpdate(userInitiated = false) {
    const release = await this.fetchLatestRelease();
    if (!release) {
      return { status: 'error', currentVersion: this.currentVersion };
    }
    if (compareSemver(release.version, this.currentVersion) <= 0) {
      return { status: 'up-to-date', currentVersion: this.currentVersion };
    }
    if (!userInitiated && this.store.getIgnoredUpdateVersion() === release.version) {
      return { status: 'ignored', currentVersion: this.currentVersion };
    }
    return { status: 'available', currentVersion: this.currentVersion, release };
  }

  async downloadAndInstall(release, onProgress) {
    try {
      const res = await fetch(release.downloadUrl, {
        headers: { 'User-Agent': UA },
        redirect: 'follow',
      });
      if (!res.ok) {
        return { status: 'browser-fallback', reason: `HTTP ${res.status}`, releasePageUrl: release.releasePageUrl };
      }
      const ct = (res.headers.get('content-type') || '').toLowerCase();
      if (ct.includes('text/html')) {
        return {
          status: 'browser-fallback',
          reason: 'Gitee 当前要求在浏览器完成大文件下载校验',
          releasePageUrl: release.releasePageUrl,
        };
      }

      const total = parseInt(res.headers.get('content-length') || '0', 10) || 0;
      const updateDir = path.join(os.tmpdir(), 'koma-updates');
      fs.mkdirSync(updateDir, { recursive: true });
      const dest = path.join(updateDir, release.fileName || 'Koma-Windows-x64-Setup.exe');
      if (fs.existsSync(dest)) fs.unlinkSync(dest);

      const hasher = crypto.createHash('sha256');
      const ws = fs.createWriteStream(dest);
      const reader = res.body.getReader();
      let written = 0;
      let checkedHeader = false;

      while (true) {
        const { done, value } = await reader.read();
        if (done) break;
        const buf = Buffer.from(value);
        if (!checkedHeader && buf.length >= 2) {
          checkedHeader = true;
          // Windows PE (.exe) starts with 'MZ' (0x4D 0x5A)
          if (buf[0] !== 0x4d || buf[1] !== 0x5a) {
            ws.close();
            try { fs.unlinkSync(dest); } catch (_) {}
            return {
              status: 'browser-fallback',
              reason: 'Gitee 返回了网页校验页，请改用浏览器下载',
              releasePageUrl: release.releasePageUrl,
            };
          }
        }
        ws.write(buf);
        hasher.update(buf);
        written += buf.length;
        if (total > 0 && onProgress) {
          onProgress(Math.min(1, written / total));
        }
      }

      await new Promise((resolve, reject) => {
        ws.on('finish', resolve);
        ws.on('error', reject);
        ws.end();
      });

      if (release.sha256) {
        const actual = hasher.digest('hex').toLowerCase();
        if (actual !== release.sha256) {
          try { fs.unlinkSync(dest); } catch (_) {}
          return { status: 'error', message: '安装包 SHA-256 校验失败，请重试' };
        }
      }

      if (onProgress) onProgress(1);

      // Launch NSIS installer detached and quit current app so files can be replaced cleanly
      if (process.platform === 'win32') {
        const child = spawn(dest, [], { detached: true, stdio: 'ignore' });
        child.unref();
        setTimeout(() => app.quit(), 600);
      } else {
        await shell.openPath(dest);
      }
      return { status: 'installing', path: dest };
    } catch (e) {
      return { status: 'error', message: e.message || '下载失败' };
    }
  }
}

module.exports = { WindowsUpdater };
