#!/usr/bin/env python3
"""Prints the public Night Battle day files (v1/nb/<day>.json) that differ from the CDN copy (generated_at ignored),
one path per line, so the job uploads only those.

  python tools/nb/changed_days.py _nb/public
"""
from __future__ import annotations

import json
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

CDN = 'https://files.kampus-link.com/'


def same(local: dict, remote: dict | None) -> bool:
    if not isinstance(remote, dict):
        return False
    strip = lambda d: {k: v for k, v in d.items() if k != 'generated_at'}  # noqa: E731
    return strip(local) == strip(remote)


def fetch(key: str) -> dict | None:
    try:
        req = urllib.request.Request(CDN + key, headers={'User-Agent': 'fhemt-nb'})
        with urllib.request.urlopen(req, timeout=20) as r:
            return json.loads(r.read().decode('utf-8'))
    except Exception:
        return None


def main(root: str) -> int:
    base = Path(root)
    files = sorted((base / 'v1/nb').glob('2*.json'))
    keys = [f.relative_to(base).as_posix() for f in files]
    with ThreadPoolExecutor(max_workers=12) as ex:
        remote = list(ex.map(fetch, keys))
    for f, r in zip(files, remote):
        if not same(json.loads(f.read_text(encoding='utf-8')), r):
            print(f.as_posix())
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
