// Free-plan usage of kl-live for the last 24 h (Cloudflare GraphQL Analytics API). Read only.
// Env: CLOUDFLARE_API_TOKEN (needs "Account Analytics: Read"), CLOUDFLARE_ACCOUNT_ID.
// Duration / storage are for ALL Durable Objects of the account (only kl-live has any).
// Prints numbers next to the Workers FREE plan daily limits. Never fails the job (best effort).
const TOKEN = process.env.CLOUDFLARE_API_TOKEN;
const ACC = process.env.CLOUDFLARE_ACCOUNT_ID;
const SCRIPT = process.argv[2] || 'kl-live';
const until = new Date();
const since = new Date(until.getTime() - 24 * 3600 * 1000);
const FREE = { requests: 100000, workerRequests: 100000, gbSeconds: 13000, storageGB: 5 }; // Cloudflare docs, Free plan

const query = `query ($acc: String!, $since: Time!, $until: Time!, $script: String!, $d1: Date!, $d2: Date!) {
  viewer { accounts(filter: { accountTag: $acc }) {
    worker: workersInvocationsAdaptive(limit: 10, filter: { scriptName: $script, datetime_geq: $since, datetime_leq: $until }) {
      sum { requests errors subrequests } }
    doReq: durableObjectsInvocationsAdaptiveGroups(limit: 10, filter: { scriptName: $script, datetime_geq: $since, datetime_leq: $until }) {
      sum { requests } }
    doTime: durableObjectsPeriodicGroups(limit: 10, filter: { datetime_geq: $since, datetime_leq: $until }) {
      sum { activeTime cpuTime inboundWebsocketMsgCount outboundWebsocketMsgCount } }
    doStore: durableObjectsStorageGroups(limit: 10, filter: { date_geq: $d1, date_leq: $d2 }) {
      max { storedBytes } }
  } } }`;

const day = (d) => d.toISOString().slice(0, 10);
try {
  if (!TOKEN || !ACC) throw new Error('CLOUDFLARE_API_TOKEN / CLOUDFLARE_ACCOUNT_ID missing');
  const r = await fetch('https://api.cloudflare.com/client/v4/graphql', {
    method: 'POST',
    headers: { authorization: `Bearer ${TOKEN}`, 'content-type': 'application/json' },
    body: JSON.stringify({ query, variables: { acc: ACC, since: since.toISOString(), until: until.toISOString(),
      script: SCRIPT, d1: day(since), d2: day(until) } }),
  });
  const j = await r.json();
  if (j.errors && j.errors.length) throw new Error(JSON.stringify(j.errors).slice(0, 400));
  const a = j.data.viewer.accounts[0] || {};
  const sum = (rows, k, f = 'sum') => (rows || []).reduce((s, x) => s + Number(x[f]?.[k] || 0), 0);
  const wReq = sum(a.worker, 'requests');
  const doReq = sum(a.doReq, 'requests');
  const activeUs = sum(a.doTime, 'activeTime'); // microseconds
  const gbs = (activeUs / 1e6) * 0.128;         // billed at 128 MB per active object
  const wsIn = sum(a.doTime, 'inboundWebsocketMsgCount');
  const wsOut = sum(a.doTime, 'outboundWebsocketMsgCount');
  const stored = Math.max(0, ...(a.doStore || []).map((x) => Number(x.max?.storedBytes || 0)));
  const pct = (v, lim) => `${((100 * v) / lim).toFixed(1)}% of free`;
  console.log(`USAGE kl-live, last 24 h (${since.toISOString()} -> ${until.toISOString()})`);
  console.log(`  Worker requests        ${wReq}  (${pct(wReq, FREE.workerRequests)} 100,000/day, shared by all Workers)`);
  console.log(`  Durable Object requests ${doReq}  (${pct(doReq, FREE.requests)} 100,000/day; incoming WebSocket msgs count 20:1)`);
  console.log(`  Durable Object duration ${gbs.toFixed(1)} GB-s  (${pct(gbs, FREE.gbSeconds)} 13,000 GB-s/day)`);
  console.log(`  WebSocket messages      in ${wsIn}, out ${wsOut}`);
  console.log(`  Durable Object storage  ${(stored / 1e6).toFixed(2)} MB  (${pct(stored / 1e9, FREE.storageGB)} 5 GB, whole account)`);
} catch (e) {
  console.log('USAGE not available from the API:', String(e).slice(0, 300));
  console.log('Read it in the dashboard instead: Workers & Pages > kl-live > Metrics, and Storage & Databases > Durable Objects.');
}
