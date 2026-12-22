const crypto = require('crypto');

const FALLBACK_PAGE_HOSTS = ['ioscn1.baozimh.com', 'ioscn1.bzmgapp.com'];
const FALLBACK_HOME_PATH = '/baozimhapp/homepage';
const REFERER = 'https://ioscn.baozimh.com/';
const APP_ID = 'baozimh_ios';
const APP_VERSION = '1.2.9';
const USER_AGENT = `${APP_ID}/${APP_VERSION}/cn/apex`;

function getNetFetch() {
  try {
    const { net } = require('electron');
    if (net && typeof net.fetch === 'function') return net.fetch.bind(net);
  } catch (_) {}
  return globalThis.fetch;
}

function makeDeviceCode(deviceId) {
  const hash = crypto.createHash('md5').update(String(deviceId || '')).digest('hex');
  return `${hash}DeviceInfo.getDeviceId()`;
}

function buildMangaHeaders(deviceId, tsid = '') {
  const id = String(deviceId || '00000000-0000-4000-8000-000000000001');
  const h = {
    'User-Agent': USER_AGENT,
    'app-id': APP_ID,
    'app-version': APP_VERSION,
    'device-id': id,
    'device-code': makeDeviceCode(id),
    Referer: REFERER,
    Accept: '*/*',
    'Accept-Language': 'zh-CN,zh-Hans;q=0.9',
  };
  if (tsid) h.TSID = String(tsid);
  return h;
}

class HostResolver {
  constructor() {
    this.pageHosts = [...FALLBACK_PAGE_HOSTS];
    this.currentHost = FALLBACK_PAGE_HOSTS[0];
    this.referer = REFERER;
    this.userAgent = USER_AGENT;
  }

  pageURL(relPath, hostOverride) {
    const h = hostOverride || this.currentHost || FALLBACK_PAGE_HOSTS[0];
    const p = relPath.startsWith('/') ? relPath : `/${relPath}`;
    return `https://${h}${p}`;
  }

  homeURL() {
    return this.pageURL(FALLBACK_HOME_PATH);
  }

  async probeAndPick(deviceId) {
    const netFetch = getNetFetch();
    const controllers = [];
    try {
      const winner = await Promise.any(
        this.pageHosts.map(async (host) => {
          const ac = new AbortController();
          controllers.push(ac);
          const timer = setTimeout(() => ac.abort(), 3500);
          try {
            const resp = await netFetch(`https://${host}${FALLBACK_HOME_PATH}`, {
              headers: buildMangaHeaders(deviceId),
              signal: ac.signal,
            });
            if (!resp.ok) throw new Error(`HTTP ${resp.status}`);
            const text = await resp.text();
            if (text.length < 2048 || (!text.includes('bzmh') && !text.includes('baozimh'))) {
              throw new Error('Not manga page');
            }
            return host;
          } finally {
            clearTimeout(timer);
          }
        })
      );
      this.currentHost = winner;
      this.pageHosts = [winner, ...this.pageHosts.filter((h) => h !== winner)];
    } catch (_) {
      // Keep fallback host
    } finally {
      controllers.forEach((ac) => {
        try { ac.abort(); } catch (_) {}
      });
    }
    return this.currentHost;
  }
}

module.exports = {
  HostResolver,
  FALLBACK_HOME_PATH,
  USER_AGENT,
  REFERER,
  APP_ID,
  APP_VERSION,
  makeDeviceCode,
  buildMangaHeaders,
};
