"""Opens the weekly Pull Request on kampus-site with the GitHub REST API (stdlib only).
Token: the GitHub secret KAMPUS_SITE_TOKEN = a fine-grained token limited to Broeshasha/kampus-site with
Contents: read and write + Pull requests: read and write. Never printed; sent only to api.github.com.
It NEVER merges, never force-pushes, never touches main: it creates a new branch pack/<date> and a PR.
"""
from __future__ import annotations

import base64
import json
import os
import urllib.error
import urllib.request

API = 'https://api.github.com'


class GitHubError(Exception):
    pass


class SiteRepo:
    def __init__(self, repo: str, token: str | None = None, opener=urllib.request.urlopen):
        self.repo = repo
        self.token = (token if token is not None else os.environ.get('KAMPUS_SITE_TOKEN', '')).strip()
        if not self.token:
            raise GitHubError('no KAMPUS_SITE_TOKEN secret')
        self.opener = opener

    def _call(self, method: str, path: str, body=None, ok404=False):
        req = urllib.request.Request(API + path, method=method,
                                     data=json.dumps(body).encode() if body is not None else None,
                                     headers={'authorization': f'Bearer {self.token}',
                                              'accept': 'application/vnd.github+json',
                                              'x-github-api-version': '2022-11-28', 'user-agent': 'fhemt-marketing',
                                              'content-type': 'application/json'})
        try:
            with self.opener(req, timeout=30) as r:
                raw = r.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            if ok404 and e.code == 404:
                return None
            raise GitHubError(f'GitHub {method} {path.split("?")[0]}: HTTP {e.code}') from None
        except Exception as e:
            raise GitHubError(f'GitHub {method}: {type(e).__name__}') from None

    def read_text(self, path: str, ref: str = 'main') -> str | None:
        d = self._call('GET', f'/repos/{self.repo}/contents/{path}?ref={ref}', ok404=True)
        if not d:
            return None
        return base64.b64decode(d['content']).decode('utf-8')

    def branch_exists(self, name: str) -> bool:
        return self._call('GET', f'/repos/{self.repo}/git/ref/heads/{name}', ok404=True) is not None

    def open_pack_prs(self) -> list[dict]:
        prs = self._call('GET', f'/repos/{self.repo}/pulls?state=open&per_page=50') or []
        return [p for p in prs if (p.get('head') or {}).get('ref', '').startswith('pack/')]

    def close_pr(self, number: int, comment: str):
        self._call('POST', f'/repos/{self.repo}/issues/{number}/comments', {'body': comment})
        self._call('PATCH', f'/repos/{self.repo}/pulls/{number}', {'state': 'closed'})

    def open_pr(self, branch: str, files: dict, title: str, body: str, message: str) -> dict:
        """files = {path: bytes}. One commit on a NEW branch from main, then the PR. Returns {number, html_url}."""
        if self.branch_exists(branch):
            raise GitHubError(f'branch {branch} already exists')
        main = self._call('GET', f'/repos/{self.repo}/git/ref/heads/main')['object']['sha']
        base_tree = self._call('GET', f'/repos/{self.repo}/git/commits/{main}')['tree']['sha']
        tree = []
        for path, data in sorted(files.items()):
            blob = self._call('POST', f'/repos/{self.repo}/git/blobs',
                              {'content': base64.b64encode(data).decode(), 'encoding': 'base64'})
            tree.append({'path': path, 'mode': '100644', 'type': 'blob', 'sha': blob['sha']})
        t = self._call('POST', f'/repos/{self.repo}/git/trees', {'base_tree': base_tree, 'tree': tree})
        c = self._call('POST', f'/repos/{self.repo}/git/commits', {'message': message, 'tree': t['sha'], 'parents': [main]})
        self._call('POST', f'/repos/{self.repo}/git/refs', {'ref': f'refs/heads/{branch}', 'sha': c['sha']})
        try:
            pr = self._call('POST', f'/repos/{self.repo}/pulls',
                            {'title': title, 'head': branch, 'base': 'main', 'body': body})
        except GitHubError:
            # no half-done week: remove the branch we just made, so the next try starts clean
            try:
                self._call('DELETE', f'/repos/{self.repo}/git/refs/heads/{branch}')
            except GitHubError:
                pass
            raise
        return {'number': pr['number'], 'html_url': pr['html_url']}
