#!/usr/bin/env python3
"""Weekly job: publishes the next article of queue.json on kampus-link.com/blog/. Plain code, no AI, no secrets.

  python tools/site/weekly.py web            write the next article (only the blog files and sitemap.xml change)
  python tools/site/weekly.py web --dry-run  check it and write nothing
  python tools/site/weekly.py --wait SLUG    wait until both pages are really online (20 minutes at most)

Exit 0 = fine. Exit 1 = a check failed, nothing was written. Exit 3 = nothing to do (too early, or the queue is empty).
"""
import datetime as dt
import json
import os
import sys
import time
import urllib.request
from pathlib import Path

import blog
import build as b

ALGIERS = dt.timezone(dt.timedelta(hours=1))
MIN_DAYS = 5  # a second run in the same week does nothing


def pick(published, queue, today):
    """(next queue entry or None, reason)."""
    done = {p['id']: p['date'] for p in published}
    left = [a for a in queue['articles'] if a['id'] not in done]
    dates = [dt.date.fromisoformat(done[a['id']]) for a in queue['articles'] if a['id'] in done]
    if dates and (today - max(dates)).days < MIN_DAYS:
        return None, 'too early'
    return (left[0], len(left) - 1) if left else (None, 'empty')


def make(published, queue, today):
    """(entry, new published list, files to write, problems, how many are left)."""
    entry, info = pick(published, queue, today)
    if not entry:
        return None, published, {}, [], info
    new = [*published, {'id': entry['id'], 'date': today.isoformat()}]
    files, urls = blog.site(new, queue)
    paths = {'/app', *b.HOME.values(), *b.FAQ.values(), *[u for _, g in urls for u in g.values()]}
    slug, problems = blog.weekly(entry)['slug'], []
    for lang in blog.LANGS:
        page = files[blog.url(lang, slug)[1:] + 'index.html']
        problems += [f'{lang}: {x}' for x in blog.check(page, lang, paths)]
    slugs = [u['ar'] for _, u in urls]
    if len(slugs) != len(set(slugs)):
        problems.append('the same address twice')
    files['sitemap.xml'] = b.sitemap(urls)
    return slug, new, files, problems, info


def out(**values):
    for k, v in values.items():
        print(f'{k}={v}')
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as f:
            f.writelines(f'{k}={v}\n' for k, v in values.items())


def online(slug, lang, opener=urllib.request.urlopen):
    """True when the real page answers. An unknown address answers 200 with the app page, so the canonical line is checked."""
    address = b.ROOT + blog.url(lang, slug)
    req = urllib.request.Request(f'{address}?check={int(time.time())}', headers={'user-agent': 'fhemt-blog-check'})
    try:
        with opener(req, timeout=30) as r:
            return f'<link rel="canonical" href="{address}">' in r.read().decode('utf-8', 'replace')
    except OSError as err:
        print(f'{address}: {type(err).__name__} {getattr(err, "code", "")}')
        return False


def wait(slug, minutes=20):
    end = time.time() + minutes * 60
    while True:
        if all(online(slug, c) for c in blog.LANGS):
            return True
        if time.time() > end:
            return False
        time.sleep(30)


def main(args):
    if args[0] == '--wait':
        out(online='yes' if wait(args[1]) else 'no')
        return 0
    web, dry = Path(args[0]), '--dry-run' in args
    if not (web / 'manifest.json').exists():
        print('Give the web folder of this repo.')
        return 1
    slug, new, files, problems, info = make(blog.load('published.json'), blog.load('queue.json'), dt.datetime.now(ALGIERS).date())
    if not slug:
        out(result=str(info).replace(' ', '_'))
        return 3
    if problems:
        print('NOT published:', *problems, sep='\n- ')
        out(result='refused')
        return 1
    if not dry:
        for name, text in files.items():
            f = web / name
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text, encoding='utf-8', newline='\n')
        (blog.HERE / 'published.json').write_text(json.dumps(new, indent=1) + '\n', encoding='utf-8', newline='\n')
    out(result='checked' if dry else 'written', slug=slug, left=info)
    return 0


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
