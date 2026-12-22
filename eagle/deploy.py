"""EAGLE EYE: build + deploy the standalone founder dashboard to Cloudflare Pages (eagle.kampus-link.com).

No build tools: it copies the plain files into eagle/dist/, writes config.js (public project URL + ANON key, read from
C:\\kampuslink\\.env, never printed) and _headers (the strict security headers), then uploads with wrangler.
The secret / service_role key is never read or written.

Usage (PowerShell, from C:\\kampuslink):
  python eagle\\deploy.py --build-only        # only make eagle\\dist (to look at it)
  python eagle\\deploy.py --create            # FIRST time: creates the Pages project "fhemt-eagle", then deploys
  python eagle\\deploy.py                     # every next time
Needs `wrangler login` once (the founder does it in the browser).
"""
import argparse
import base64
import json
import pathlib
import re
import shutil
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
REPO = HERE.parent
DIST = HERE / 'dist'
PROJECT = 'fhemt-eagle'
FILES = ['index.html', 'app.js', 'logic.js', 'main.js', 'style.css', 'icon.svg', 'robots.txt']


def read_env(path):
    out = {}
    if not path.exists():
        return out
    for line in path.read_text(encoding='utf-8').splitlines():
        m = re.match(r'^\s*([A-Z_]+)\s*=\s*(.*?)\s*$', line)
        if m:
            out[m.group(1)] = m.group(2).strip('"\'')
    return out


def is_public_key(key):
    """True only for a public key: 'sb_publishable_...' or a JWT whose role is 'anon'. Never a secret key."""
    if key.startswith('sb_publishable_'):
        return True
    if key.startswith('sb_secret_'):
        return False
    parts = key.split('.')
    if len(parts) != 3:
        return False
    try:
        pad = parts[1] + '=' * (-len(parts[1]) % 4)
        return json.loads(base64.urlsafe_b64decode(pad)).get('role') == 'anon'
    except Exception:
        return False


def build(env_path):
    env = read_env(env_path)
    url, anon = env.get('SUPABASE_URL', ''), env.get('SUPABASE_ANON_KEY', '')
    if not re.match(r'^https://[a-z0-9]+\.supabase\.co/?$', url) or len(anon) < 20:
        sys.exit(f'STOP: SUPABASE_URL / SUPABASE_ANON_KEY not found in {env_path}. Nothing built.')
    if not is_public_key(anon):
        sys.exit('STOP: that key is not the public anon key. Only the anon key may go into the page. Nothing built.')
    url = url.rstrip('/')
    if DIST.exists():
        shutil.rmtree(DIST)
    DIST.mkdir()
    for f in FILES:
        shutil.copy2(HERE / f, DIST / f)
    (DIST / 'config.js').write_text(
        '// Public values only (anon key = public by design). Made by deploy.py.\n'
        f'window.EAGLE_CONFIG = {{ supabaseUrl: "{url}", anonKey: "{anon}" }};\n', encoding='utf-8')
    host = url.replace('https://', '')
    headers = (HERE / '_headers.template').read_text(encoding='utf-8')
    headers = headers.replace('__SUPABASE__', f'https://{host} wss://{host}')
    headers = '\n'.join(l for l in headers.splitlines() if not l.startswith('#')) + '\n'
    (DIST / '_headers').write_text(headers, encoding='utf-8')
    (DIST / '_worker.js').write_text(worker_js(headers), encoding='utf-8')
    print(f'Built {DIST} ({len(FILES) + 3} files). Supabase project: {host.split(".")[0][:4]}… (key not shown)')


def worker_js(headers_text):
    """The host lock: dist/_worker.js serves the page ONLY on eagle.kampus-link.com (403 on *.pages.dev) and sets
    the security headers itself (the _headers file may not apply to Worker responses)."""
    hdrs = {}
    for line in headers_text.splitlines():
        if line.startswith('  ') and ':' in line:
            k, v = line.strip().split(':', 1)
            hdrs[k.strip()] = v.strip()
    tpl = (HERE / '_worker.template.js').read_text(encoding='utf-8')
    return tpl.replace('__HEADERS_JSON__', json.dumps(hdrs, indent=2))


def default_env():
    """The app's .env: C:\\kampuslink\\.env (this folder may be a separate copy such as C:\\kampuslink-eagle)."""
    for p in (REPO / '.env', pathlib.Path('C:/kampuslink/.env')):
        if p.exists():
            return str(p)
    return str(REPO / '.env')


def wrangler(*args):
    exe = shutil.which('wrangler') or shutil.which('wrangler.cmd')
    cmd = [exe, *args] if exe else ['npx', '--yes', 'wrangler@3', *args]
    print('>', 'wrangler', ' '.join(args))
    return subprocess.call(cmd, shell=sys.platform == 'win32' and not exe)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--build-only', action='store_true')
    ap.add_argument('--create', action='store_true', help='first time: create the Pages project')
    ap.add_argument('--env', default=default_env())
    a = ap.parse_args()
    build(pathlib.Path(a.env))
    if a.build_only:
        return 0
    if a.create:
        rc = wrangler('pages', 'project', 'create', PROJECT, '--production-branch', 'main')
        if rc != 0:
            print('(the project may already exist: going on with the upload)')
    rc = wrangler('pages', 'deploy', str(DIST), '--project-name', PROJECT, '--branch', 'main', '--commit-dirty=true')
    if rc == 0:
        print('DONE. Live ONLY at https://eagle.kampus-link.com (the pages.dev address answers 403 on purpose).')
    else:
        print('Upload failed. If it says "not logged in": run  wrangler login  and try again.')
    return rc


if __name__ == '__main__':
    sys.exit(main())
