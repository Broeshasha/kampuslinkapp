"""Brain V1 stage 4: the nightly job's I/O (R2 over the S3 API, Supabase RPCs, the public CDN).

Standard library only: R2 requests are signed with a small AWS SigV4 implementation (list + read; one PUT per day
for the daily digest, see digest.py).
Rules (minors, CLAUDE.md):
- Secrets come from the environment only. They are never printed, logged or written; errors print a status code
  and the call name only (never a URL with a key, never a response body).
- The student id (uid) is used only to compute the anonymous id (HMAC-SHA256(BRAIN_ID_KEY, uid), first 32 hex, the
  same as the kl-brain Worker) and to address the Supabase write. Both stay in memory; nothing is printed.
"""

from __future__ import annotations

import concurrent.futures
import hashlib
import hmac
import json
import re
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import date, datetime, timedelta, timezone

from . import digest as dg
from . import models as md

EMPTY_SHA256 = hashlib.sha256(b"").hexdigest()
ANON_RE = re.compile(r"^[0-9a-f]{32}$")
EVENTS_PREFIX = "brain/events/"
MAX_OBJECT_BYTES = 300_000          # the Worker stores at most 256 KB per object
WRITE_BATCH = 500                   # Supabase: one RPC call per 500 items
STUDENT_PAGE = 100                  # students per read page (card memory can be large)
CDN_BASE = "https://files.kampus-link.com"


class IoError(Exception):
    """Safe to print: holds only a call name and a status, never a secret or an id."""


def anon_id(key: str, uid: str) -> str:
    return hmac.new(key.strip().encode("utf-8"), str(uid).encode("utf-8"), hashlib.sha256).hexdigest()[:32]


# ---------------------------------------------------------------------------
# AWS SigV4 (S3 / R2): GET (list + read) and PUT (daily digest only)
# ---------------------------------------------------------------------------

def _q(s: str, safe="-_.~") -> str:
    return urllib.parse.quote(s, safe=safe)


def sigv4_headers(method, host, path, query, access_key, secret, now, region="auto", service="s3",
                  payload_hash=EMPTY_SHA256, extra=None):
    amz_date = now.strftime("%Y%m%dT%H%M%SZ")
    stamp = now.strftime("%Y%m%d")
    headers = {"host": host, "x-amz-content-sha256": payload_hash, "x-amz-date": amz_date}
    for k, v in (extra or {}).items():
        headers[k.lower()] = v
    signed = ";".join(sorted(headers))
    canon_headers = "".join(f"{k}:{' '.join(str(headers[k]).split())}\n" for k in sorted(headers))
    canon_query = "&".join(f"{_q(k)}={_q(v)}" for k, v in sorted(query.items()))
    creq = "\n".join([method, _q(path, safe="/-_.~"), canon_query, canon_headers, signed, payload_hash])
    scope = f"{stamp}/{region}/{service}/aws4_request"
    sts = "\n".join(["AWS4-HMAC-SHA256", amz_date, scope, hashlib.sha256(creq.encode()).hexdigest()])
    k = hmac.new(("AWS4" + secret).encode(), stamp.encode(), hashlib.sha256).digest()
    for part in (region, service, "aws4_request"):
        k = hmac.new(k, part.encode(), hashlib.sha256).digest()
    sig = hmac.new(k, sts.encode(), hashlib.sha256).hexdigest()
    out = {k2: v for k2, v in headers.items() if k2 != "host"}
    out["authorization"] = f"AWS4-HMAC-SHA256 Credential={access_key}/{scope}, SignedHeaders={signed}, Signature={sig}"
    return out


class R2Reader:
    """Read-only S3 client for one R2 bucket (path style: https://<account>.r2.cloudflarestorage.com/<bucket>)."""

    def __init__(self, account_id, access_key, secret, bucket, timeout=30):
        self.host = f"{account_id.strip()}.r2.cloudflarestorage.com"
        self.access_key, self.secret = access_key.strip(), secret.strip()
        self.bucket, self.timeout = bucket, timeout

    def _get(self, path, query, what):
        hdr = sigv4_headers("GET", self.host, path, query, self.access_key, self.secret, datetime.now(timezone.utc))
        url = f"https://{self.host}{_q(path, safe='/-_.~')}"
        if query:
            url += "?" + "&".join(f"{_q(k)}={_q(v)}" for k, v in sorted(query.items()))
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=hdr), timeout=self.timeout) as r:
                return r.read(MAX_OBJECT_BYTES + 1)
        except urllib.error.HTTPError as e:
            raise IoError(f"R2 {what}: HTTP {e.code}") from None
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            raise IoError(f"R2 {what}: {type(e).__name__}") from None

    def list(self, prefix):
        keys, token = [], None
        while True:
            q = {"list-type": "2", "prefix": prefix, "max-keys": "1000"}
            if token:
                q["continuation-token"] = token
            root = ET.fromstring(self._get(f"/{self.bucket}", q, "list"))
            ns = root.tag.split("}")[0] + "}" if root.tag.startswith("{") else ""
            keys += [c.findtext(f"{ns}Key") for c in root.findall(f"{ns}Contents")]
            if (root.findtext(f"{ns}IsTruncated") or "").lower() != "true":
                return [k for k in keys if k]
            token = root.findtext(f"{ns}NextContinuationToken")
            if not token:
                return [k for k in keys if k]

    def get(self, key):
        return self._get(f"/{self.bucket}/{key}", {}, "get")

    def get_opt(self, key):
        """The object, or None when it does not exist (404)."""
        try:
            return self.get(key)
        except IoError as e:
            if "HTTP 404" in str(e):
                return None
            raise

    def put(self, key, data: bytes, content_type="application/gzip"):
        path = f"/{self.bucket}/{key}"
        hdr = sigv4_headers("PUT", self.host, path, {}, self.access_key, self.secret, datetime.now(timezone.utc),
                            payload_hash=hashlib.sha256(data).hexdigest(), extra={"content-type": content_type})
        req = urllib.request.Request(f"https://{self.host}{_q(path, safe='/-_.~')}", data=data, headers=hdr,
                                     method="PUT")
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                r.read(1024)
        except urllib.error.HTTPError as e:
            raise IoError(f"R2 put: HTTP {e.code}") from None
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            raise IoError(f"R2 put: {type(e).__name__}") from None


def _read_raw_day(r2, day_iso, threads):
    """Every raw upload file of one UTC day -> (raw events with 'anon', files, lines, skipped)."""
    keys = r2.list(f"{EVENTS_PREFIX}{day_iso}/")
    files = lines = skipped = 0
    events = []

    def one(key):
        parts = key.split("/")
        if len(parts) != 5 or not ANON_RE.match(parts[3]):
            return None, 0          # the digest (4 parts) and anything odd are not raw files
        data = r2.get(key)
        if len(data) > MAX_OBJECT_BYTES:
            return None, 1
        out, bad = [], 0
        for line in data.decode("utf-8", "replace").splitlines():
            if not line.strip():
                continue
            try:
                ev = json.loads(line)
            except ValueError:
                bad += 1
                continue
            if isinstance(ev, dict):
                ev = {k: v for k, v in ev.items() if k != "anon"}
                ev["anon"] = parts[3]
                out.append(ev)
            else:
                bad += 1
        return out, bad

    with concurrent.futures.ThreadPoolExecutor(max_workers=threads) as ex:
        for got, bad in ex.map(one, keys):
            skipped += bad
            if got is None:
                continue
            files += 1
            lines += len(got)
            events.extend(got)
    return events, files, lines, skipped


def read_events(r2, night: str, window_days: int, threads=8, write_digests=False):
    """The events of the `window_days` UTC upload days before `night`. Returns (events, counts).
    A day with a digest (brain/events/<day>/digest.json.gz) costs ONE read; a day without one is read from its raw
    files, normalised, and (real runs only) its digest is written for the next nights. Raw keys:
    brain/events/<day>/<anon>/<file>.ndjson (bad keys / lines skipped). Digest events come back normalised ("_n")."""
    end = date.fromisoformat(night)
    counts = {"files": 0, "lines": 0, "skipped": 0, "digests_read": 0, "digests_built": 0, "digest_write_errors": 0}
    events = []
    for k in range(1, window_days + 1):
        day_iso = (end - timedelta(days=k)).isoformat()
        key = f"{EVENTS_PREFIX}{day_iso}/{dg.DIGEST_NAME}"
        got = r2.get_opt(key)
        dec = dg.decode(got, day_iso) if got is not None else None
        if dec is not None:
            evs, nfiles = dec
            counts["digests_read"] += 1
            counts["files"] += nfiles
            counts["lines"] += len(evs)
            events.extend(evs)
            continue
        raw, nfiles, nlines, bad = _read_raw_day(r2, day_iso, threads)
        counts["files"] += nfiles
        counts["lines"] += nlines
        counts["skipped"] += bad
        norm = [e for e in (md.normalise(x) for x in raw) if e is not None]
        for e in norm:
            e["_n"] = 1
        events.extend(norm)
        if write_digests and nfiles:
            try:
                r2.put(key, dg.encode(day_iso, norm, nfiles))
                counts["digests_built"] += 1
            except IoError:
                counts["digest_write_errors"] += 1   # read-only key: the job still works, it just reads raw files
    return events, counts


# ---------------------------------------------------------------------------
# Supabase (PostgREST RPC, service role) + public CDN
# ---------------------------------------------------------------------------

class Supa:
    def __init__(self, url, key, timeout=60):
        self.base = url.strip().rstrip("/")
        key = key.strip()
        self.headers = {"apikey": key, "content-type": "application/json"}
        if key.startswith("eyJ"):  # a legacy service_role JWT also goes as Bearer (same as kl-push sb_key.js)
            self.headers["authorization"] = f"Bearer {key}"
        self.timeout = timeout

    def rpc(self, fn, body):
        req = urllib.request.Request(f"{self.base}/rest/v1/rpc/{fn}", data=json.dumps(body).encode("utf-8"),
                                     headers=self.headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=self.timeout) as r:
                return json.loads(r.read().decode("utf-8") or "null")
        except urllib.error.HTTPError as e:
            raise IoError(f"Supabase {fn}: HTTP {e.code}") from None
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as e:
            raise IoError(f"Supabase {fn}: {type(e).__name__}") from None


def cdn_json(path, base=CDN_BASE, timeout=20):
    try:
        with urllib.request.urlopen(f"{base}/{path}", timeout=timeout) as r:
            return json.loads(r.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return None


class LiveIO:
    """Real I/O. Every method returns plain data; ids never leave this object except as write targets."""

    def __init__(self, env):
        self.sb = Supa(env["SUPABASE_URL"], env["SUPABASE_SECRET_KEY"])
        self.r2 = R2Reader(env["CLOUDFLARE_ACCOUNT_ID"], env["BRAIN_R2_ACCESS_KEY_ID"], env["BRAIN_R2_SECRET"],
                           env.get("BRAIN_R2_BUCKET") or "kl-brain-private")
        self.id_key = env["BRAIN_ID_KEY"]
        self.cdn = env.get("BRAIN_CDN_BASE") or CDN_BASE
        self._uid = {}
        self.counts = {}
        self.dry = False

    def config(self):
        cfg = self.sb.rpc("brain_nightly_config", {})
        if not isinstance(cfg, dict) or not cfg.get("ok"):
            raise IoError("Supabase brain_nightly_config: not ok")
        return cfg

    def notif(self, cfg):
        """Push totals for the bandit: (rows, source). SQL 175 brain_nightly_notif() reads the live send log
        (kl_notif_sends, last 60 days, per day x kind x form x variant, counts only). Before 175 runs (or on any
        error) the old brain_nightly_config 'notif' (kl_notif_daily_stats: only rows older than 90 days, so empty
        in practice) is used."""
        try:
            r = self.sb.rpc("brain_nightly_notif", {"p_days": 60})
            if isinstance(r, dict) and r.get("ok") and isinstance(r.get("rows"), list):
                return [x for x in r["rows"] if isinstance(x, dict)], "brain_nightly_notif"
        except IoError:
            pass
        return list(cfg.get("notif") or []), "brain_nightly_config"

    def load(self, night, window_days, cfg):
        students, after = [], None
        while True:
            page = self.sb.rpc("brain_nightly_students_page", {"p_after": after, "p_limit": STUDENT_PAGE})
            rows = (page or {}).get("rows") or []
            for r in rows:
                a = anon_id(self.id_key, r["u"])
                self._uid[a] = r["u"]
                students.append({"anon": a, "params": r.get("p"), "cards": r.get("c") or []})
            after = (page or {}).get("next_after")
            if not after or not rows:
                break
        events, ev_counts = read_events(self.r2, night, window_days,
                                        write_digests=not getattr(self, "dry", False))
        prev = cfg.get("last_run")
        calib_prev = {}
        if isinstance(prev, dict) and ((prev.get("models") or {}).get("calibration") or {}).get("state") == "live":
            for m in prev.get("calib_modules") or []:
                f = cdn_json(f"v2/brain/calib/{int(m)}.json", self.cdn)
                if isinstance(f, dict):
                    calib_prev[int(m)] = f
        notif, src = self.notif(cfg)
        self.counts = dict(ev_counts, students=len(students), calib_files_read=len(calib_prev), notif_rows=len(notif),
                           notif_source=src)
        return {"night": night, "events": events, "students": students, "notif": notif,
                "switches": cfg.get("stage4_models"), "prev": prev, "calib_prev": calib_prev}

    def write(self, out):
        items = [{"u": self._uid[a], "k": "params", "d": p} for a, p in sorted(out["params"].items()) if a in self._uid]
        items += [{"u": self._uid[a], "k": "hint", "d": h} for a, h in sorted(out["hints"].items()) if a in self._uid]
        written = skipped = 0
        for i in range(0, len(items), WRITE_BATCH):
            r = self.sb.rpc("brain_nightly_write", {"p_items": items[i:i + WRITE_BATCH]})
            if not isinstance(r, dict) or not r.get("ok"):
                raise IoError("Supabase brain_nightly_write: not ok")
            written += int(r.get("written", 0))
            skipped += int(r.get("skipped", 0))
        r = self.sb.rpc("brain_nightly_log", {"p_run": out["summary"]})
        if not isinstance(r, dict) or not r.get("ok"):
            raise IoError("Supabase brain_nightly_log: not ok")
        return {"written": written, "skipped": skipped, "calls": (len(items) + WRITE_BATCH - 1) // WRITE_BATCH + 1}
