// CORS for the website (founder 10 Dec): the Flutter web app on kampus-link.com calls this Worker from the browser
// with a login token (authorization header), so the browser first sends an OPTIONS check and then only reads the
// answer when it carries access-control-allow-origin. The Android app does not need any of this.
// Only our own site (and a local dev server) may read answers; any other site gets no CORS headers.
// Same file in kl-home, kl-channels and kl-challenge (keep them equal; test/cors.test.mjs).

const ALLOWED = [/^https:\/\/kampus-link\.com$/, /^https:\/\/www\.kampus-link\.com$/, /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/];

export function allowedOrigin(request) {
  const o = request.headers.get('origin') || '';
  return ALLOWED.some((re) => re.test(o)) ? o : null;
}

/// The browser's OPTIONS check: 204 with what we allow, or null when it is not an OPTIONS request.
export function preflight(request) {
  if (request.method !== 'OPTIONS') return null;
  const o = allowedOrigin(request);
  if (!o) return new Response(null, { status: 403 });
  return new Response(null, {
    status: 204,
    headers: {
      'access-control-allow-origin': o,
      'access-control-allow-methods': 'GET, POST, OPTIONS',
      'access-control-allow-headers': 'authorization, content-type',
      'access-control-max-age': '86400',
      vary: 'Origin',
    },
  });
}

/// Adds the CORS headers to an answer for our own site (other callers: the answer is unchanged).
export function withCors(request, response) {
  const o = allowedOrigin(request);
  if (!o) return response;
  const r = new Response(response.body, response);
  r.headers.set('access-control-allow-origin', o);
  const vary = r.headers.get('vary');
  r.headers.set('vary', vary ? `${vary}, Origin` : 'Origin');
  return r;
}

/// Wraps a Worker's handler: OPTIONS answered here, every other answer gets the CORS headers.
export const corsFetch = (handler) => async (request, ...rest) =>
  preflight(request) || withCors(request, await handler(request, ...rest));
