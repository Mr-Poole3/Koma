const FALLBACK_PAGE_HOSTS = ['ioscn1.baozimh.com', 'ioscn1.bzmgapp.com'];
const FALLBACK_HOME_PATH = '/baozimhapp/homepage';
const REFERER = 'https://ioscn.baozimh.com/';
const USER_AGENT =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 Koma/1.0';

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

  async probeAndPick() {
    const controllers = [];
    try {
      const winner = await Promise.any(
        this.pageHosts.map(async (host) => {
          const ac = new AbortController();
          controllers.push(ac);
          const timer = setTimeout(() => ac.abort(), 3500);
          try {
            const resp = await fetch(`https://${host}${FALLBACK_HOME_PATH}`, {
              headers: {
                'User-Agent': this.userAgent,
                Referer: this.referer,
              },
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

module.exports = { HostResolver, FALLBACK_HOME_PATH, USER_AGENT, REFERER };
