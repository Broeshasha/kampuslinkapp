// Eagle Eye host lock (Cloudflare Pages "advanced mode"). deploy.py copies this to dist/_worker.js and fills the headers.
// Every request goes through here. Only https://eagle.kampus-link.com (which Cloudflare Access protects) is served.
// fhemt-eagle.pages.dev and every preview address (xxxx.fhemt-eagle.pages.dev) get 403 and no page at all.
export const ALLOWED_HOST = 'eagle.kampus-link.com';
export const HEADERS = __HEADERS_JSON__;

export default {
  async fetch(request, env) {
    const host = new URL(request.url).hostname.toLowerCase();
    if (host !== ALLOWED_HOST) {
      return new Response('Not available here.\n', {
        status: 403,
        headers: { ...HEADERS, 'Content-Type': 'text/plain; charset=utf-8' },
      });
    }
    const res = await env.ASSETS.fetch(request);
    const out = new Response(res.body, res);
    for (const [k, v] of Object.entries(HEADERS)) out.headers.set(k, v);
    return out;
  },
};
