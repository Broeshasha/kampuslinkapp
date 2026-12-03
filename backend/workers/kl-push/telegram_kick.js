// Telegram kick: GitHub's own cron for "Telegram daily posts" is unreliable (3 Dec: no run at all from 13:00 to
// 17:59 Algiers). Every 15-min kl-push run asks GitHub to start that workflow (workflow_dispatch, mode=auto)
// between 06:00 and 21:59 Algiers. Double starts are harmless: the workflow sends only what is due and not yet
// sent (sent.json on branch telegram-state, one run at a time).
// Never slows or breaks the push job: it runs beside it, has a 5 s timeout and never throws (failures are logged).
// Secret GH_DISPATCH_TOKEN = fine-grained GitHub token, this repo only, "Actions: read and write" only.
// No secret -> it does nothing.

export const KICK_URL =
  'https://api.github.com/repos/Broeshasha/kampuslinkapp/actions/workflows/telegram_daily.yml/dispatches';
export const KICK_TIMEOUT_MS = 5000;

// Algeria = UTC+1 all year (no summer time)
export function algiersHour(now = new Date()) {
  return (now.getUTCHours() + 1) % 24;
}

export async function kickTelegram(env, now = new Date()) {
  const token = (env && env.GH_DISPATCH_TOKEN ? String(env.GH_DISPATCH_TOKEN) : '').trim();
  if (!token) return { kicked: false, why: 'no token' };
  const h = algiersHour(now);
  if (h < 6 || h >= 22) return { kicked: false, why: 'outside 06:00-21:59' };
  try {
    const res = await fetch(KICK_URL, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${token}`,
        accept: 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28',
        'user-agent': 'kl-push',
        'content-type': 'application/json',
      },
      body: JSON.stringify({ ref: 'main', inputs: { mode: 'auto' } }),
      signal: AbortSignal.timeout(KICK_TIMEOUT_MS),
    });
    if (res.status === 204 || res.status === 200) return { kicked: true };
    return { kicked: false, why: `github ${res.status}` }; // 401 = token expired / wrong, 404 = no access
  } catch (e) {
    return { kicked: false, why: e && e.name === 'TimeoutError' ? 'timeout' : 'network' }; // never the token
  }
}

export function logKick(r) {
  if (r.kicked || r.why === 'outside 06:00-21:59') console.log('kl-push telegram kick', JSON.stringify(r));
  else console.error('kl-push telegram kick failed', JSON.stringify(r));
}
