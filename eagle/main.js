// EAGLE EYE: wires the page to the real Supabase (public anon key only, from config.js) and the public CDN files.
// The anon key is public by design (the website ships it too). The secret key is NEVER here: every number comes
// from admin-only functions that refuse anybody who is not is_admin on the server.
import { startEagle } from './app.js';

const cfg = window.EAGLE_CONFIG || {};
const root = document.getElementById('app');

if (!cfg.supabaseUrl || !cfg.anonKey || !window.supabase) {
  root.textContent = 'Eagle Eye is not set up (config.js missing). Run eagle/deploy.py.';
} else {
  // never cache an answer: every call goes to the server
  const noStore = (url, opts = {}) => fetch(url, { ...opts, cache: 'no-store' });
  const sb = window.supabase.createClient(cfg.supabaseUrl, cfg.anonKey, {
    auth: { flowType: 'pkce', persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, storageKey: 'eagle-eye-auth' },
    global: { fetch: noStore },
  });

  const CDN = 'https://files.kampus-link.com/';
  const TELEGRAM = 'https://raw.githubusercontent.com/Broeshasha/kampuslinkapp/telegram-state/sent.json';

  /** The small public status files (no keys, no student data). One missing file never hides the others. */
  async function readCdn() {
    const bust = `t=${Math.floor(Date.now() / 60000)}`;
    let any = false;
    const getJson = async (url) => {
      try {
        const r = await fetch(`${url}?${bust}`, { cache: 'no-store', credentials: 'omit' });
        any = true;
        return r.ok ? await r.json() : null;
      } catch (_) {
        return null;
      }
    };
    const [hb, check, nb, vid, tg] = await Promise.all([
      getJson(CDN + 'v1/autopilot/heartbeat.json'), getJson(CDN + 'v1/autopilot/check.json'), getJson(CDN + 'v1/nb/index.json'),
      getJson(CDN + 'v2/video/config.json'), getJson(TELEGRAM),
    ]);
    const streams = check && Array.isArray(check.streams) && check.streams.length ? check.streams.map(String) : ['se', 'm'];
    const ix = {};
    await Promise.all(streams.map(async (s) => { ix[s] = await getJson(CDN + `v1/daily5/${s}/index.json`); }));
    return {
      readOk: any,
      heartbeatAt: hb && hb.at ? new Date(hb.at) : null,
      check: check && typeof check === 'object' ? check : null,
      nbIndex: nb,
      videos: vid && typeof vid === 'object' ? String(vid.videos ?? '?') : null,
      telegram: tg && typeof tg === 'object' ? tg : null,
      daily5Indexes: ix,
    };
  }

  // remove ?code=... from the address bar after the Google sign-in comes back
  const cleanUrl = () => { if (location.search || location.hash) history.replaceState(null, '', location.pathname); };

  startEagle({
    root,
    api: { rpc: (name, params) => sb.rpc(name, params || {}) },
    cdn: readCdn,
    auth: {
      getSession: async () => { const { data } = await sb.auth.getSession(); cleanUrl(); return data.session; },
      signIn: () => sb.auth.signInWithOAuth({ provider: 'google', options: { redirectTo: location.origin + '/' } }),
      signOut: () => sb.auth.signOut(),
      onChange: (cb) => sb.auth.onAuthStateChange((ev) => cb(ev)),
    },
  });
}
