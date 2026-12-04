// Divisions + weekly groups + seasons (LIVE_DESIGN 13, 13.8, 14). Pure rules, unit-tested.
// Founder 5 Dec: exactly 5 divisions, Bronze, Silver, Gold, Diamond, Bac Legend ('legend'). The app shows the names.
export const DIVS = ['bronze', 'silver', 'gold', 'diamond', 'legend'];

// Index of a stored division. 'platinum' (removed 5 Dec) counts as gold, never drops to bronze; unknown -> bronze.
export function divIndex(div) {
  const d = DIVS.indexOf(div === 'platinum' ? 'gold' : div);
  return Math.max(0, d);
}
export const GROUP_MAX = 30;
export const GROUP_MIN = 10;
const ALGIERS_OFFSET_MS = 60 * 60 * 1000; // UTC+1, no DST

// Monday 00:00 Algiers of the week containing ts -> "YYYY-MM-DD" (week id) + its UTC ms.
export function weekOf(ts) {
  const local = new Date(ts + ALGIERS_OFFSET_MS);
  const dow = (local.getUTCDay() + 6) % 7; // 0 = Monday
  const mondayLocal = Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate() - dow);
  const startUtc = mondayLocal - ALGIERS_OFFSET_MS;
  return { id: new Date(mondayLocal).toISOString().slice(0, 10), start: startUtc, end: startUtc + 7 * 86400000 };
}

export function moveCounts(size) {
  if (size >= GROUP_MAX) return { up: 7, down: 5 };
  if (size < 2) return { up: 0, down: 0 };
  return { up: Math.max(1, Math.round(size * 0.25)), down: size >= GROUP_MIN ? Math.max(1, Math.round(size * 0.15)) : 0 };
}

// Splits n players into ceil(n/30) groups of near-equal size.
function chunkEven(list) {
  const g = Math.ceil(list.length / GROUP_MAX);
  const out = Array.from({ length: g }, () => []);
  list.forEach((p, i) => out[i % g].push(p));
  return out;
}

function shuffle(a, rnd) {
  for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(rnd() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; }
  return a;
}

// players: [{ uid, div }] -> [{ div, members:[uid] }]. A division with < 10 players joins the division below
// for this week (members keep their own division for promotion/demotion).
export function makeGroups(players, rnd = Math.random) {
  const byDiv = DIVS.map(() => []);
  for (const p of players) byDiv[divIndex(p.div)].push(p.uid);
  for (let d = DIVS.length - 1; d > 0; d--) {
    if (byDiv[d].length && byDiv[d].length < GROUP_MIN) { byDiv[d - 1].push(...byDiv[d]); byDiv[d] = []; }
  }
  const groups = [];
  byDiv.forEach((uids, d) => {
    if (!uids.length) return;
    for (const members of chunkEven(shuffle([...uids], rnd))) groups.push({ div: DIVS[d], members });
  });
  return groups;
}

// rows: [{ uid, div, pts, correct, ms, games }] of ONE group -> sorted standings with zone + new division.
export function settleGroup(rows) {
  const sorted = [...rows].sort((a, b) => (b.pts - a.pts) || (b.correct - a.correct) || (a.ms - b.ms) || (a.uid < b.uid ? -1 : 1));
  const { up, down } = moveCounts(sorted.length);
  return sorted.map((r, i) => {
    const d = divIndex(r.div);
    let move = 0;
    if (i < up && r.games > 0 && d < DIVS.length - 1) move = 1;
    else if (i >= sorted.length - down && r.games > 0 && d > 0) move = -1;
    return { ...r, pos: i + 1, move, newDiv: DIVS[d + move] };
  });
}

export function seasonReset(div) {
  const d = divIndex(div);
  return DIVS[Math.max(0, d - 1)];
}

export function higher(a, b) {
  return divIndex(a) >= divIndex(b) ? a : b;
}
