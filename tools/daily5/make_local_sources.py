"""Writes a sources file for a dry run on the content repo's local CDN copy
(same shape as the daily5_sources() SQL function). By hand:

  python tools/daily5/make_local_sources.py C:/kampuslink-content/_cdn_out out.json
"""
import glob
import json
import os
import sys

# SE today (app_config.bac_subjects.se); M is added when the stream opens.
SE = {3001: ('svt', 6), 3004: ('math', 5), 3002: ('phys', 5), 3003: ('phys', 5)}


def main(cdn_dir: str, out: str) -> None:
    base = os.path.join(cdn_dir, 'v1', 'm')
    mods = []
    for mid, (subject, coef) in SE.items():
        found = sorted(glob.glob(os.path.join(base, str(mid), '*', 'manifest.json')))
        if not found:
            continue
        rel = os.path.relpath(found[-1], cdn_dir).replace(os.sep, '/')
        mods.append({'module_id': mid, 'subject': subject, 'coef': coef, 'cdn_path': rel})
    with open(out, 'w', encoding='utf-8') as f:
        json.dump({'streams': {'se': mods}}, f, indent=1)
    print(mods)


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
