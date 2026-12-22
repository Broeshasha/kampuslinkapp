# Eagle Eye (standalone): https://eagle.kampus-link.com

The Fhemt founder dashboard as one small web page, next to the in-app version (/founder/god, ships with +21).
NOT part of the Flutter app and NOT on kampus-link.com. Plain HTML/JS, no build step, no packages.

- Login: the founder's normal Fhemt admin account (Google, through Supabase). The page has only the PUBLIC anon key.
  The real lock is on the server: every god_* function refuses anybody who is not `is_admin` ("not_admin").
- Extra lock: Cloudflare Access (only the founder's e-mail, one-time code), see step 4 below.
- Data: only the live functions from SQL 186/188: god_today, god_days, god_system, god_switches, god_set_switch,
  god_set_manual, god_refresh, god_journey_admin, god_journey_set, god_milestone_save, god_decision_save.
  Plus the small public status files on files.kampus-link.com (heartbeat, 09:00 check, horizons) and the Telegram state.
- Totals only. A group of 1-9 students shows as "<10". Nothing is saved in the browser (no copies of numbers),
  every API answer is fetched with `cache: no-store`, the site sends `Cache-Control: no-store`.
- Security: strict Content-Security-Policy (scripts only from this site + the pinned, hash-checked supabase-js),
  `noindex` + robots.txt `Disallow: /`, no frames, no referrer.

## Files

| file | what |
| --- | --- |
| `index.html` | the page shell (loads supabase-js 2.45.4 from jsDelivr with an integrity hash) |
| `main.js` | connects to Supabase + reads the public CDN files |
| `app.js` | the dashboard (tiles, 8 cards, switch sheet with YES, journey) |
| `logic.js` | the pure rules ("<10", sums, health checks, YES, texts), same as the app's god_values.dart |
| `style.css`, `icon.svg`, `robots.txt` | look, icon, no search engines |
| `_headers.template` | security headers; deploy.py fills in the Supabase address |
| `_worker.template.js` | host lock: only eagle.kampus-link.com is served, *.pages.dev gets 403; sets the security headers |
| `deploy.py` | builds `dist/` (+ `config.js` from `C:\kampuslink\.env`, public anon key only) and uploads it |
| `test/` | tests + demo page (never uploaded) |

## Tests

```powershell
cd C:\kampuslink-eagle\eagle; npm test
```
Logic tests (Node, no packages). UI tests run in a browser with a fake server:
`python -m http.server 8788 --directory C:\kampuslink-eagle\eagle`, then open http://localhost:8788/test/harness.html
(and http://localhost:8788/test/demo.html for the demo screen). Screenshots: `docs/claude/screens_eagle/`.

## Founder steps (one time, slow and exact)

The folder is `C:\kampuslink-eagle` (its own copy of the repo on branch `feat/eagle-eye-web`).

### 1. Allow the Google sign-in to come back to Eagle Eye (Supabase)
1. Open https://supabase.com/dashboard and click the Fhemt project.
2. Left menu: **Authentication** > **URL Configuration**.
3. Under **Redirect URLs** click **Add URL**, type `https://eagle.kampus-link.com/**` and click **Save URLs**.
   (Do not change "Site URL".)

### 2. Upload the page (PowerShell)
1. `wrangler login` - a browser opens; click **Allow**. (Only once.)
2. First time:
   ```powershell
   python C:\kampuslink-eagle\eagle\deploy.py --create
   ```
   Next times (after a change): `python C:\kampuslink-eagle\eagle\deploy.py`
3. It ends with `DONE. Live ONLY at https://eagle.kampus-link.com` (the pages.dev address answers 403 on purpose).
   If it says "fetch failed" / timeout: the laptop's connection to Cloudflare dropped. Wait a minute, run it again.

### 3. Add the address eagle.kampus-link.com (Cloudflare)
1. Open https://dash.cloudflare.com > **Workers & Pages** > click **fhemt-eagle**.
2. Tab **Custom domains** > **Set up a custom domain**.
3. Type `eagle.kampus-link.com` > **Continue** > **Activate domain**.
4. Wait until it says **Active** (1 to 10 minutes). Cloudflare makes the DNS record itself.

### 4. Extra lock: only your e-mail can even open the page (Cloudflare Zero Trust Access, free)
1. Open https://one.dash.cloudflare.com (Zero Trust). The first time it asks for a **team name**: type any short
   name (for example `fhemt`), then choose the **Free** plan (50 users, 0 $). If it asks for a payment card for the
   free plan, you may add it; the Free plan costs nothing.
2. Left menu: **Access** > **Applications** > **Add an application** > **Self-hosted**.
3. **Application name**: `Eagle Eye`. **Session duration**: `24 hours`.
4. **Add public hostname**: Subdomain `eagle`, Domain `kampus-link.com`, Path empty.
5. **Access policies** > **Create new policy**: Policy name `Founder only`, Action **Allow**.
   Under **Add rules** > **Include** > Selector **Emails** > type YOUR e-mail (the one you read every day). Save the policy.
6. **Login methods**: leave **One-time PIN** ticked (it is there by default). Click **Next** until **Save**.
7. Test in a private window: open https://eagle.kampus-link.com. Cloudflare asks your e-mail, sends a code, you type it.
   Then Eagle Eye asks **Sign in with Google**: use your Fhemt admin account. A student account sees "Not available".
8. The second address `fhemt-eagle.pages.dev` (and every preview address `xxxx.fhemt-eagle.pages.dev`) is closed
   by the page itself: `_worker.js` (from `_worker.template.js`) answers **403 "Not available here."** for every host
   except `eagle.kampus-link.com`, before any file is sent. Nothing to click. Check: open https://fhemt-eagle.pages.dev
   -> you must see "Not available here." (tested in `test/worker.test.js`).

### Way back
- Hide it now: Zero Trust > Access > Applications > Eagle Eye: remove your e-mail from the policy (nobody gets in).
- Remove it: Workers & Pages > fhemt-eagle > Settings > Delete project. Nothing in the app or database changes.
