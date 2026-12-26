#!/usr/bin/env python3
"""For the lead, once, on the founder's PC, before arming (keys: Windows Credential Manager through the content tools; never printed):
  python tools/v2auto/send.py --dir C:/kampuslink-content/_cdn_out/_v2auto                 only looks: which files are online already
  python tools/v2auto/send.py --dir ... --files     1) puts the finished files on Cloudflare and reads every one back (nothing points to them yet)
  python tools/v2auto/send.py --dir ... --packages  2) loads the 9 packages into the closed table of SQL 280 (only works while the switch is off)"""
import argparse
import concurrent.futures as cf
import glob
import hashlib
import json
import os
import sys

a = argparse.ArgumentParser()
a.add_argument("--dir", required=True)
a.add_argument("--content", default="C:/kampuslink-content")
a.add_argument("--files", action="store_true")
a.add_argument("--packages", action="store_true")
a = a.parse_args()
sys.path.insert(0, os.path.join(a.content, "tools"))
os.environ.setdefault("KAMPUS_SUPABASE_URL", "https://fumhbixyhdflfkweabir.supabase.co")
import cdn_publish as cp  # noqa: E402

packs = [json.load(open(p, encoding="utf-8")) for p in sorted(glob.glob(os.path.join(a.dir, "30??.json")))]
if len(packs) != 9:
    raise SystemExit(f"{len(packs)} packages, not 9: run freeze.py again")
todo = {f["path"]: f["sha256"] for p in packs for f in p["body"]["files"]}
if a.files:
    cp.ask_missing(True)
    r2 = cp.R2()


def one(kv):
    path, sha = kv
    body = open(os.path.join(a.dir, "files", *path.split("/")), "rb").read()
    if hashlib.sha256(body).hexdigest() != sha:
        raise SystemExit(f"{path}: the local file is damaged. Stopped.")
    if cp.public_get(path) == body:
        return True
    if not a.files:
        return False
    r2.put(path, body)
    if cp.public_get(path) != body:
        raise SystemExit(f"{path}: reads back differently. Stopped.")
    return True


if a.files or not a.packages:
    with cf.ThreadPoolExecutor(4) as ex:
        got = list(ex.map(one, sorted(todo.items())))
    print(f"online and right: {sum(got)} of {len(got)} files")
if a.packages:
    cp.ask_missing(False)
    for p in packs:
        print(p["body"]["module_id"], json.dumps(cp.rpc("v2_update_load", {"p": p})))
