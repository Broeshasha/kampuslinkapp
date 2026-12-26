"""Tiny private Cloudflare R2 client (S3 API, AWS Signature V4, stdlib only). GET and PUT of one object.

Keys come from the environment and are never printed, logged or put in a URL (they only sign the request headers).
Errors carry the HTTP code and the operation only, never the object name (the public Actions log is readable by anyone).
"""
from __future__ import annotations

import datetime as dt
import hashlib
import hmac
import re
import urllib.error
import urllib.parse
import urllib.request

EMPTY_SHA = hashlib.sha256(b'').hexdigest()


class R2Error(Exception):
    pass


class Bucket:
    def __init__(self, account: str, key_id: str, secret: str, bucket: str, opener=urllib.request.urlopen, now=None,
                 read_only: bool = False, prefix: str = ''):
        """read_only: put() always refuses. prefix: only objects under it can be read or written (a shared bucket)."""
        self.read_only, self.prefix = read_only, prefix
        self.account, self.key_id, self.secret, self.bucket = account.strip(), key_id.strip(), secret.strip(), bucket
        self.host = f'{self.account}.r2.cloudflarestorage.com'
        self.opener = opener
        self.now = now or (lambda: dt.datetime.now(dt.timezone.utc))
        self.region = 'auto'  # R2's region name in the signature

    @property
    def ready(self) -> bool:
        return bool(self.account and self.key_id and self.secret and self.bucket)

    def _sign(self, method: str, path: str, payload_hash: str, extra: dict) -> dict:
        t = self.now()
        amz, day = t.strftime('%Y%m%dT%H%M%SZ'), t.strftime('%Y%m%d')
        headers = {'host': self.host, 'x-amz-content-sha256': payload_hash, 'x-amz-date': amz, **extra}
        names = sorted(headers)
        canonical = '\n'.join([method, path, '', ''.join(f'{n}:{str(headers[n]).strip()}\n' for n in names),
                               ';'.join(names), payload_hash])
        scope = f'{day}/{self.region}/s3/aws4_request'
        sig = self._signature(canonical, amz, day, scope)
        headers['authorization'] = (f'AWS4-HMAC-SHA256 Credential={self.key_id}/{scope}, '
                                    f'SignedHeaders={";".join(names)}, Signature={sig}')
        return headers

    def _signature(self, canonical: str, amz: str, day: str, scope: str) -> str:
        to_sign = '\n'.join(['AWS4-HMAC-SHA256', amz, scope, hashlib.sha256(canonical.encode()).hexdigest()])
        k = hmac.new(('AWS4' + self.secret).encode(), day.encode(), hashlib.sha256).digest()
        for part in (self.region, 's3', 'aws4_request'):
            k = hmac.new(k, part.encode(), hashlib.sha256).digest()
        return hmac.new(k, to_sign.encode(), hashlib.sha256).hexdigest()

    def link(self, key: str, seconds: int) -> str:
        """An address that lets anyone who has it read this ONE object, for a short time. Never print it."""
        path, t = self._path(key), self.now()
        amz, day = t.strftime('%Y%m%dT%H%M%SZ'), t.strftime('%Y%m%d')
        scope = f'{day}/{self.region}/s3/aws4_request'
        q = urllib.parse.urlencode(sorted({'X-Amz-Algorithm': 'AWS4-HMAC-SHA256', 'X-Amz-Credential': f'{self.key_id}/{scope}', 'X-Amz-Date': amz,
                                           'X-Amz-Expires': str(int(seconds)), 'X-Amz-SignedHeaders': 'host'}.items()),
                                   quote_via=urllib.parse.quote, safe='-_.~')
        canonical = '\n'.join(['GET', path, q, f'host:{self.host}\n', 'host', 'UNSIGNED-PAYLOAD'])
        return f'https://{self.host}{path}?{q}&X-Amz-Signature={self._signature(canonical, amz, day, scope)}'

    def delete(self, key: str) -> None:
        if self.read_only:
            raise R2Error('R2: this bucket is read only for the assistant')
        path = self._path(key)
        req = urllib.request.Request(f'https://{self.host}{path}', headers=self._sign('DELETE', path, EMPTY_SHA, {}), method='DELETE')
        try:
            with self.opener(req, timeout=60) as r:
                r.read()
        except Exception as e:
            raise R2Error(f'R2 delete failed ({type(e).__name__})') from None

    def _path(self, key: str) -> str:
        if not key.startswith(self.prefix) or '..' in key:
            raise R2Error('R2: object outside the allowed folder')
        return '/' + urllib.parse.quote(self.bucket) + '/' + urllib.parse.quote(key, safe='/-_.~')

    def get(self, key: str) -> bytes | None:
        """The object's bytes, or None if it does not exist."""
        path = self._path(key)
        req = urllib.request.Request(f'https://{self.host}{path}', headers=self._sign('GET', path, EMPTY_SHA, {}))
        try:
            with self.opener(req, timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            raise R2Error(f'R2 read failed (HTTP {e.code})') from None
        except Exception as e:
            raise R2Error(f'R2 read failed ({type(e).__name__})') from None

    def check(self, key: str) -> str:
        """'OK' or why the key is refused. Yes/no facts and Cloudflare's own error code only, never a value."""
        path = self._path(key)
        req = urllib.request.Request(f'https://{self.host}{path}', headers=self._sign('GET', path, EMPTY_SHA, {}))
        try:
            with self.opener(req, timeout=60) as r:
                r.read()
            return 'OK'
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return 'OK (no file yet)'
            m = re.search(rb'<Code>([A-Za-z]{1,40})</Code>', e.read(2000) if e.fp else b'')
            why = f'HTTP {e.code}' + (f' {m.group(1).decode()}' if m else '')
        except Exception as e:
            why = type(e).__name__
        yn = lambda b: 'yes' if b else 'NO'  # noqa: E731
        return (f'REFUSED ({why}); key id has the right shape: {yn(re.fullmatch("[0-9a-f]{32}", self.key_id))}; '
                f'secret has the right shape: {yn(re.fullmatch("[0-9a-f]{64}", self.secret))}; '
                f'key id is really the account id: {"YES" if self.key_id == self.account else "no"}')

    def put(self, key: str, data: bytes, content_type: str = 'application/json') -> None:
        if self.read_only:
            raise R2Error('R2: this bucket is read only for the assistant')
        path = self._path(key)
        h = self._sign('PUT', path, hashlib.sha256(data).hexdigest(), {'content-type': content_type})
        req = urllib.request.Request(f'https://{self.host}{path}', data=data, headers=h, method='PUT')
        try:
            with self.opener(req, timeout=60) as r:
                r.read()
        except urllib.error.HTTPError as e:
            raise R2Error(f'R2 write failed (HTTP {e.code})') from None
        except Exception as e:
            raise R2Error(f'R2 write failed ({type(e).__name__})') from None
