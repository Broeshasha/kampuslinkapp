// kampus-link.com router (Cloudflare Workers Builds project "kampuslinkapp"). Runs only for "/" and "/app"
// (wrangler.jsonc run_worker_first); every other path is served straight from build/web as before
// (assets, /c/<code> challenge links and deep links fall back to the Flutter index.html).
//   "/"            -> landing.html, unless the request carries a sign-in answer (?code= / ?error=) -> the app
//   "/app", "/app/" -> the Flutter app (index.html; its base href stays "/")
const SIGN_IN = ['code', 'error', 'error_description', 'access_token'];

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const toAsset = (path) => env.ASSETS.fetch(new Request(new URL(path, url), request));
    if (url.pathname === '/app' || url.pathname === '/app/') return toAsset('/');
    if (url.pathname === '/' && !SIGN_IN.some((k) => url.searchParams.has(k))) return toAsset('/landing');
    return env.ASSETS.fetch(request);
  },
};
