# The Fhemt blog, for the founder

- Arabic: https://kampus-link.com/blog/
- French: https://kampus-link.com/fr/blog/

There are 9 first articles. After that, a job adds one new article every Wednesday morning (about 10:23), in Arabic and French.
35 articles are prepared, so it can run for about 8 months.

The job uses no AI. It takes our checked lesson notes and puts them in a fixed page: key ideas, one solved example, common mistakes,
three exercises with solutions.

## 1. Turn it on or off

The switch is OFF until you turn it on.

1. Open https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions
2. Turn on: "New repository variable", name `BLOG_LIVE`, value `true`.
3. Turn off: change the value to `false`, or delete the variable.

Turning it off stops new articles. The articles already online stay online.

Try it first without publishing: GitHub > Actions > "Blog weekly article" > Run workflow > `dry-run`.
To publish one now: the same place, choose `publish`. The switch must be on. It refuses if the last one is less than 5 days old.

## 2. The Telegram messages

| Message | What it means | What you do |
|---|---|---|
| BLOG: new article online: (link) | Everything worked. | Nothing. You can share the link. |
| BLOG: new article saved, but I could not see it online after 20 minutes | The article is on GitHub, but the website does not show it yet. | Open the link later that day. See part 3. |
| BLOG: this week's article was not published | A check failed. The website is unchanged. | Nothing. It tries again next week. If it comes 3 weeks in a row, turn the switch off. |
| BLOG: all prepared articles are published | The 35 articles are used. | Turn the switch off, or ask an engineer for new ones. |

## 3. The article is saved but not online

The website is built by Cloudflare after each change on GitHub. It takes about 4 minutes.
We have not yet seen Cloudflare do this after a change made by the job itself, so watch the first one.

1. Cloudflare > Workers & Pages > `kampuslinkapp` > Deployments (or Builds).
2. If the last build is red, press "Retry build".
3. If there is no build for the new article, it goes online with the next change on GitHub. Nothing is lost.

## 4. Remove or change an article

- To hide an article: open `tools/site/published.json` on GitHub, delete its line, then an engineer must run
  `python tools/site/build.py web`, delete its two folders in `web/blog/` and `web/fr/blog/`, and save. This is not a one-click job.
- Do not edit the pages in `web/blog/` by hand. The job checks them and stops if they were changed.
- The first articles are in `tools/site/articles.py`. The prepared weekly ones are in `tools/site/queue.json`.

## 5. Things to check once in a while

- **Coefficients** (`coefficients-bac-algerie`): if the ministry changes them, this article and the three "how to revise" articles must change.
- **Bac 2027 date**: the weekly plan article says no official date was found on 26 December 2026. When the ONEC announces it, that sentence must change.
- **Arabic and French**: a teacher or a native reader should read the first articles.
