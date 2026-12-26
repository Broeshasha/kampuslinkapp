# Get Fhemt found on Google and Bing: your steps

Do this AFTER the lead says "the new pages are live". It takes about 30 minutes. It is free.
**No promise:** Google decides alone what it shows and when. The first pages usually appear after some days to some weeks.
Searching the name "Fhemt" should work first. Words like "باك 2027" have many competitors and can take months.

## Step 1. Let the robots in (Cloudflare) - do this first
Our test on 26 December: a request that says "I am Googlebot", "Bingbot", "GPTBot" or "ClaudeBot" gets a Cloudflare block page
(error 403). PerplexityBot and normal phones get the page. Our test came from your PC, so Cloudflare may only be blocking
FAKE robots, which is good. We cannot see that from here. You can check it:

1. Open https://dash.cloudflare.com and sign in. Click **kampus-link.com**.
2. In the left menu find **AI Crawl Control** (older name: AI Audit). Look at the list of crawlers.
   GPTBot, OAI-SearchBot, ChatGPT-User, ClaudeBot, Claude-SearchBot, Claude-User, PerplexityBot must be on **Allow**.
   If one is on **Block**, change it to **Allow**.
3. In the left menu open **Security**, then **Settings**. Find **Block AI bots** (or "Block AI training bots").
   It must be **off / do not block**.
4. On the same page look for **Managed robots.txt** (or "Instruct AI bot traffic with robots.txt"). It must be **off**: we have our own robots.txt.
5. Do not change any other security setting. Cloudflare moves its menus often: if you do not find a name, use the search box at the top.
6. The real test for Google is step 4 below ("Test live URL"). If it says **blocked** or **403**: open Cloudflare **Security**, then
   **Events** (or Analytics > Events), click the newest line with "Googlebot", and note the name written next to **Service** and **Rule**.
   Send a screenshot to the lead. Do not turn things off by guessing.

## Step 2. Google Search Console: add the site
1. Open https://search.google.com/search-console and sign in with your Google account (the one you use for Play Console is best).
2. Click **Add property** (top left, in the list of sites).
3. Choose the LEFT box, **Domain**. Type `kampus-link.com` (no https, no www). Click **Continue**.
   This covers kampus-link.com and site.kampus-link.com together.
4. Two things can happen:
   - **"Ownership auto verified"**: good, click **Go to property**. This is possible: your domain already has a Google code in its DNS.
   - **A box with a code** `google-site-verification=...`: do the DNS steps here, then come back.

**DNS steps (only if Google shows a code)**
1. In Google click **Copy**. Keep this page open.
2. In a new tab open https://dash.cloudflare.com, click **kampus-link.com**, then **DNS**, then **Records**.
3. Click **Add record**. Type: **TXT**. Name: `@`. Content: paste the code. TTL: Auto. Click **Save**.
4. Do NOT delete or change the other records. There is already one Google code: leave it, two are allowed.
5. Go back to Google and click **Verify**. If it fails, wait 10 minutes and click **Verify** again.

## Step 3. Google: send the sitemaps
1. In Search Console, left menu: **Sitemaps**.
2. Type `https://kampus-link.com/sitemap.xml` and click **Submit**.
3. Type `https://site.kampus-link.com/sitemap.xml` and click **Submit**.
4. The status should become **Success**. "Couldn't fetch" on the first day is common: look again the next day.

## Step 4. Google: ask for the pages
1. At the top there is a search bar, "Inspect any URL". Paste `https://kampus-link.com/` and press Enter.
2. Click **Test live URL** and wait 1 to 2 minutes. You want **"URL is available to Google"**.
   If it says blocked or 403, go back to Step 1, point 6.
3. Click **Request indexing**.
4. Do the same for these addresses:
   - `https://kampus-link.com/fr/`
   - `https://kampus-link.com/en/`
   - `https://kampus-link.com/faq/`
   - `https://kampus-link.com/fr/faq/`
   - `https://kampus-link.com/en/faq/`
5. Ask once per page. Asking again and again does not make it faster.

## Step 5. Bing Webmaster (also helps other search engines and some AI assistants)
1. Open https://www.bing.com/webmasters and sign in (a Google account works).
2. Choose **Import from Google Search Console**, click **Import**, choose your account, allow it, tick `kampus-link.com`, click **Import**.
   No code is needed this way.
3. If the import does not work: **Add site manually**, type `https://kampus-link.com`, choose the **CNAME** or **meta tag / file** choice
   and send the lead a screenshot. With DNS (CNAME) you add the record in Cloudflare as in Step 2, with **Proxy status: DNS only** (grey cloud).
4. Left menu: **Sitemaps**, then **Submit sitemap**: the same two addresses as in Step 3.
5. Left menu: **URL Submission**, then **Submit URLs**: paste the six addresses of the pages, one per line.

## Step 6. What to expect
| When | What you may see |
|---|---|
| 1 to 7 days | Search Console: sitemap **Success**, first pages "Crawled" |
| 1 to 4 weeks | Search `site:kampus-link.com` on Google shows some pages; "Fhemt" may show them |
| 1 to 6 months | Other words, slowly. More real articles on the blog and real links from other sites help most |

Look once a week: Search Console, **Pages** (what is indexed) and **Performance** (words people typed).
- "Page with redirect" and "Alternate page with proper canonical tag" are normal for old addresses.
- site.kampus-link.com home will show "Alternate page with canonical": this is wanted. The main home is kampus-link.com.
- Never pay anyone who promises "first place on Google", and never buy links.

AI assistants: there is no form to fill in. They read the web and search engines when they want. robots.txt welcomes them and
https://kampus-link.com/llms.txt gives them a short true description.
