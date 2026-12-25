"""Host side of the "Clips on a 2 GB phone" test (GitHub Actions only).

  clips_host.py files <folder>          30 sample clips: the public ones if they are published, else made with ffmpeg
  clips_host.py run <folder> <apk>      installs the test app, answers it (files, memory, Home button, touch), writes the summary

The test app (integration_test/clips_phone.dart) does the work and holds the limits. Nothing secret is used.
"""
import hashlib, json, os, re, subprocess, sys, threading, time, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

PKG = "com.kampuslink.kampuslink"
CDN = "https://files.kampus-link.com/"
COUNT = 30


def fetch(path):
    req = urllib.request.Request(CDN + path, headers={"User-Agent": "clips-phone-test"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def save(folder, path, data):
    f = folder / "files" / path
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_bytes(data)


def real(folder):
    j = json.loads(fetch("lesson-clips/placements.json"))
    out = {}
    for cid, c in j["clips"].items():
        if not re.fullmatch(r"[A-Z0-9]{2,8}-[A-Z0-9]{1,8}", cid):
            continue
        for k in ("video", "poster"):
            if not re.fullmatch(r"lesson-clips/[A-Za-z0-9_./-]+", c[k]) or ".." in c[k]:
                raise ValueError("strange path")
            save(folder, c[k], fetch(f"{c[k]}?v={c['hash']}"))
        out[cid] = c
        if len(out) == COUNT:
            return out
    raise ValueError(f"only {len(out)} clips published")


def made(folder):
    out = {}
    for i in range(1, COUNT + 1):
        cid = f"SVT-C{i:02d}"
        v, p = f"lesson-clips/svt/{cid}.mp4", f"lesson-clips/svt/{cid}.jpg"
        fv, fp = folder / "files" / v, folder / "files" / p
        fv.parent.mkdir(parents=True, exist_ok=True)
        src = f"testsrc2=size=1280x720:rate=30:duration=14,hue=h={i * 11}"
        base = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "lavfi", "-i", src]
        subprocess.run(base + ["-an", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-profile:v", "main", "-b:v", "350k",
                               "-maxrate", "500k", "-bufsize", "700k", "-movflags", "+faststart", str(fv)], check=True)
        subprocess.run(base + ["-frames:v", "1", "-q:v", "6", str(fp)], check=True)
        out[cid] = {"video": v, "poster": p, "bytes": fv.stat().st_size, "duration_s": 14,
                    "hash": hashlib.sha256(fv.read_bytes()).hexdigest()[:8], "labels_ar": ["مثال"]}
    return out


def files(folder):
    folder.mkdir(parents=True, exist_ok=True)
    try:
        clips, source = real(folder), "the published clips (files.kampus-link.com)"
    except Exception as e:  # not published yet
        clips, source = made(folder), f"made with ffmpeg, 1280x720, 14 s (published clips not usable: {type(e).__name__} {e})"
    (folder / "clips.json").write_text(json.dumps(clips, ensure_ascii=False), encoding="utf-8")
    sizes = [(folder / "files" / c["video"]).stat().st_size for c in clips.values()]
    posters = [(folder / "files" / c["poster"]).stat().st_size for c in clips.values()]
    source += f"; clip {sum(sizes) // len(sizes) // 1024} KB, poster {sum(posters) // len(posters) // 1024} KB on average"
    (folder / "source.txt").write_text(source, encoding="utf-8")
    print(source)


def adb(*a, check=False, timeout=60):
    r = subprocess.run(["adb", *a], capture_output=True, text=True, errors="replace", timeout=timeout)
    if check and r.returncode:
        raise RuntimeError(f"adb {a[0]}: {r.stdout}{r.stderr}")
    return r.stdout.strip()


def memory():
    t = adb("shell", "dumpsys", "meminfo", PKG)
    m = re.search(r"^\s*TOTAL(?: PSS)?:?\s+(\d+)", t, re.M)
    if not m:
        raise RuntimeError("no memory numbers: " + t[:300])
    out = {"total_mb": round(int(m[1]) / 1024, 1)}
    for name in ("Java Heap", "Native Heap", "Code", "Stack", "Graphics", "Private Other", "System"):
        x = re.search(rf"^\s*{name}:\s+(\d+)", t, re.M)
        if x:
            out[name] = round(int(x[1]) / 1024, 1)
    return out


def java_gc():
    pid = adb("shell", "pidof", PKG).split()
    if not pid:
        return False
    # SIGUSR1 = "collect garbage now" for ART; needs root, which emulator images give
    return subprocess.run(["adb", "shell", "su", "0", "kill", "-10", pid[0]], capture_output=True).returncode == 0


def background():
    time.sleep(1)
    adb("shell", "input", "keyevent", "KEYCODE_HOME")
    time.sleep(8)
    adb("shell", "am", "start", "-n", f"{PKG}/.MainActivity")


def command(name, q):
    if name == "mem":
        return memory()
    if name == "javagc":
        return {"ok": java_gc()}
    if name == "background":
        threading.Thread(target=background, daemon=True).start()
        return {}
    if name == "tap":
        adb("shell", "input", "tap", str(int(q["x"][0])), str(int(q["y"][0])))
        return {}
    if name == "phone":
        total = re.search(r"MemTotal:\s+(\d+)", adb("shell", "cat", "/proc/meminfo"))
        return {"android": adb("shell", "getprop", "ro.build.version.release"), "api": adb("shell", "getprop", "ro.build.version.sdk"),
                "ram_mb": int(total[1]) // 1024 if total else None, "cores": adb("shell", "nproc"),
                "abi": adb("shell", "getprop", "ro.product.cpu.abi")}
    raise KeyError(name)


def run(folder, apk):
    done = threading.Event()
    result = {}

    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def answer(self, code, data):
            self.send_response(code)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            u = urlparse(self.path)
            p = u.path.lstrip("/")
            try:
                if p.startswith("cmd/"):
                    self.answer(200, json.dumps(command(p[4:], parse_qs(u.query))).encode())
                elif ".." in p:
                    self.answer(404, b"")
                else:
                    self.answer(200, (folder / p).read_bytes())
            except Exception as e:
                print("host:", p, type(e).__name__, e, flush=True)
                self.answer(500, str(e).encode())

        def do_POST(self):
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            if self.path in ("/done", "/partial"):
                result.update(body)
                if self.path == "/done":
                    done.set()
            else:
                print("phone:", body, flush=True)
            self.answer(200, b"")

    server = ThreadingHTTPServer(("0.0.0.0", 8099), H)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    adb("install", "-r", str(apk), check=True, timeout=300)
    adb("logcat", "-G", "16M")
    adb("logcat", "-c")
    adb("shell", "am", "start", "-W", "-n", f"{PKG}/.MainActivity", check=True)
    end = time.time() + 55 * 60
    lost = 0
    while not done.wait(10) and time.time() < end:
        lost = 0 if adb("shell", "pidof", PKG) else lost + 1
        if lost >= 3:
            print("the test app is gone", flush=True)
            break
    log = adb("logcat", "-d", "-v", "epoch", timeout=120)
    Path("clips_logcat.txt").write_text(log, encoding="utf-8")
    text, ok = summary(result, (folder / "source.txt").read_text(encoding="utf-8"))
    text += trace(result.get("report", {}).get("trace"), log)
    if not done.is_set():
        ok = False
        text += "\n**The test app did not finish** (crash or time-out). Last lines:\n```\n" + \
            "\n".join([l for l in log.splitlines() if re.search(r"AndroidRuntime|flutter|FATAL|lowmemory|am_kill", l)][-40:]) + "\n```\n"
    print(text)
    print("RESULT " + json.dumps(result, ensure_ascii=False))
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(text)
    return ok


def trace(t, log):
    """The slow frames, with what the app and Android's own video parts did at that moment."""
    if not t:
        return ""
    o = ["", "## Where the time goes (one lesson, never stopping, one more part of a clip at a time)", "",
         "| | frames | raster avg / p90 / p99 / max | over 100 ms | players |", "|---|---|---|---|---|"]
    for k, s in t["runs"].items():
        o.append(f"| {k} | {s['frames']} | {' / '.join(str(s['raster'][q]) for q in ('avg', 'p90', 'p99', 'max'))} | {s['over100']} % | {s['players']} |")
    o += [""] + [f"- {k}: `{json.dumps(s['steps_ms'])}`" for k, s in t["runs"].items() if s["steps_ms"]]
    lines = []
    for l in log.splitlines():
        m = re.match(r"\s*(\d+\.\d+)\s+\d+\s+\d+ \w (.*)", l)
        if m and re.search(r"ExoPlayer|MediaCodec|CCodec|Codec2|SurfaceUtils|BufferQueue|ImageReader|OMX|SoftVideo", m[2]):
            lines.append((float(m[1]) * 1e6, m[2]))
    o += ["", "Slowest frames (ms from the start of the frame's drawing):", "```"]
    for f in t["slow"]:
        a, b = f["from_us"], f["to_us"]
        o.append(f"[{f['run']}] raster {f['raster_ms']} ms: " + ("; ".join(f["steps"]) or "no step of the app"))
        o += [f"    {round((at - a) / 1000):>5}  {x[:130]}" for at, x in lines if a - 60000 <= at <= b][:14]
    return "\n".join(o + ["```"]) + "\n"


def summary(result, source):
    r, checks = result.get("report", {}), result.get("checks", [])
    ok = bool(checks) and all(c["ok"] for c in checks)
    o = ["# Lesson clips on a 2 GB phone (emulator)", "", f"Clips used: {source}", "", f"Phone: `{json.dumps(r.get('phone'))}`, "
         f"seen as low-end by the app: {r.get('low_end_detected')}", "", "| Check | Result | Measured | Limit (set before the run) |", "|---|---|---|---|"]
    o += [f"| {c['name']} | {'pass' if c['ok'] else '**FAIL**'} | {c['got'].replace('|', '/')} | {c['limit']} |" for c in checks]
    for key, title in (("frames", "One lesson with 3 clips, never stopping"), ("stop_and_go", "3 clips, stopping at each"), ("long", "20 clips, stopping at each")):
        f = r.get(key)
        if not f:
            continue
        o += ["", f"## {title} (ms per frame, only while the list moves)", "",
              "| | frames | build avg / p90 / p99 / max | raster avg / p90 / p99 / max | over 100 ms |", "|---|---|---|---|---|"]
        for k in ("without", "with"):
            s = f[k]
            t = [" / ".join(str(s[p][q]) for q in ("avg", "p90", "p99", "max")) for p in ("build", "raster")]
            o.append(f"| {k} clips | {s['frames']} | {t[0]} | {t[1]} | {s['over100']} % |")
    if r.get("frames"):
        o += ["", "The emulator draws with the processor (no real graphics chip): only the difference counts."]
    m = r.get("memory")
    if m:
        o += ["", "## Memory (dumpsys meminfo, total PSS in MB)", "", "| | as is | after GC | native | graphics | Java | pictures cached | players |", "|---|---|---|---|---|---|---|---|"]
        rows = [("", m["before"])] + [("with clips, ", x) for x in m["with"]] + [("then without clips, ", x) for x in m["then_without"]]
        rows += [("20 clips, ", x) for x in r.get("long", {}).get("memory", [])]
        for k, x in rows:
            g = x["after_gc"]
            o.append(f"| {k}{x['label']} | {x['pss_mb']} | **{x['after_gc_mb']}** | {g.get('Native Heap')} | {g.get('Graphics')} | {g.get('Java Heap')} "
                     f"| {x['image_cache_mb']} | {x['players']} |")
    for k in ("cache", "mobile_data", "dart_gc_error"):
        if k in r:
            o += ["", f"{k}: `{json.dumps(r[k])}`"]
    return "\n".join(o) + "\n", ok


if __name__ == "__main__":
    if sys.argv[1] == "files":
        files(Path(sys.argv[2]))
    else:
        sys.exit(0 if run(Path(sys.argv[2]), Path(sys.argv[3])) else 1)
