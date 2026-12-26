"""The backup's private store: R2 over the S3 API (or a folder, for tests). Standard library only.
Errors carry a call name and a status, never a key, a URL or a response body."""
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timezone

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "brain"))
from nightly.io_live import EMPTY_SHA256, _q, sigv4_headers  # noqa: E402  (same signing code as the brain job)

BUCKET = "kl-db-backup"
ROOT = "db-backup/v1/"          # the backup reads, writes and deletes ONLY below this folder
COLD = "db-archive/v1/"         # archive.py: old raw rows, kept for good (nothing here ever deletes below it)


class StoreError(Exception):
    pass


def _inside(key):
    if not key.startswith((ROOT, COLD)) or ".." in key:
        raise StoreError("key outside the backup folders")
    return key


def _deletable(key):
    if not key.startswith(ROOT):
        raise StoreError("the archive is never deleted")
    return _inside(key)


class R2:
    def __init__(self, account, key_id, secret, bucket=BUCKET, base=None):
        self.host = f"{account.strip()}.r2.cloudflarestorage.com"
        self.base = base or f"https://{self.host}"
        self.key_id, self.secret, self.bucket = key_id.strip(), secret.strip(), bucket

    def _call(self, method, key, query=None, data=None):
        query = query or {}
        path = f"/{self.bucket}" + (f"/{key}" if key else "")
        sha = hashlib.sha256(data).hexdigest() if data is not None else EMPTY_SHA256
        last = None
        for _ in range(4):
            h = sigv4_headers(method, self.host, path, query, self.key_id, self.secret, datetime.now(timezone.utc), payload_hash=sha)
            url = self.base + _q(path, safe="/-_.~") + ("?" + "&".join(f"{_q(k)}={_q(v)}" for k, v in sorted(query.items())) if query else "")
            try:
                with urllib.request.urlopen(urllib.request.Request(url, headers=h, data=data, method=method), timeout=120) as r:
                    return r.read()
            except urllib.error.HTTPError as e:
                if e.code < 500 and e.code != 429:
                    raise StoreError(f"R2 {method}: HTTP {e.code}") from None
                last = f"HTTP {e.code}"
            except (urllib.error.URLError, TimeoutError, OSError) as e:
                last = type(e).__name__
        raise StoreError(f"R2 {method}: {last}")

    def put(self, key, data):
        self._call("PUT", _inside(key), data=data)

    def get(self, key):
        return self._call("GET", _inside(key))

    def delete(self, key):
        self._call("DELETE", _deletable(key))

    def list(self, prefix):
        out, token = [], None
        while True:
            q = {"list-type": "2", "prefix": _inside(prefix), "max-keys": "1000"}
            if token:
                q["continuation-token"] = token
            root = ET.fromstring(self._call("GET", "", q))
            ns = root.tag.split("}")[0] + "}" if root.tag.startswith("{") else ""
            out += [c.findtext(f"{ns}Key") for c in root.findall(f"{ns}Contents")]
            token = root.findtext(f"{ns}NextContinuationToken")
            if (root.findtext(f"{ns}IsTruncated") or "").lower() != "true" or not token:
                return out


class Folder:
    """Same calls on a local folder (tests, or a backup copied to a disk)."""

    def __init__(self, path):
        self.path = path

    def _p(self, key):
        return os.path.join(self.path, *_inside(key).split("/"))

    def put(self, key, data):
        os.makedirs(os.path.dirname(self._p(key)), exist_ok=True)
        with open(self._p(key), "wb") as f:
            f.write(data)

    def get(self, key):
        try:
            with open(self._p(key), "rb") as f:
                return f.read()
        except FileNotFoundError:
            raise StoreError("not found") from None

    def delete(self, key):
        os.remove(self._p(_deletable(key)))

    def list(self, prefix):
        out = []
        for d, _, files in os.walk(self.path):
            for n in files:
                k = os.path.relpath(os.path.join(d, n), self.path).replace(os.sep, "/")
                if k.startswith(prefix):
                    out.append(k)
        return sorted(out)


def check_private(account, token, bucket=BUCKET, base="https://api.cloudflare.com/client/v4"):
    """Stops unless Cloudflare itself says: the bucket has no public r2.dev link and no public domain."""
    def ask(what):
        req = urllib.request.Request(f"{base}/accounts/{account.strip()}/r2/buckets/{bucket}/domains/{what}",
                                     headers={"authorization": f"Bearer {token.strip()}"})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                d = json.loads(r.read())
        except urllib.error.HTTPError as e:
            raise StoreError(f"REFUSED: cannot check that the bucket is private (Cloudflare HTTP {e.code}; 404 = bucket missing, 403 = token has no R2 right)") from None
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as e:
            raise StoreError(f"REFUSED: cannot check that the bucket is private ({type(e).__name__})") from None
        if d.get("success") is not True or not isinstance(d.get("result"), dict):
            raise StoreError("REFUSED: cannot check that the bucket is private (odd answer)")
        return d["result"]
    if ask("managed").get("enabled") is not False:
        raise StoreError("REFUSED: the r2.dev public link of the backup bucket is ON. Turn it off in Cloudflare.")
    if ask("custom").get("domains") != []:
        raise StoreError("REFUSED: the backup bucket has a public domain. Remove it in Cloudflare.")
