"""Tiny private Cloudflare R2 client (S3 API, AWS Signature V4, stdlib only). GET and PUT of one object.

Keys come from the environment and are never printed, logged or put in a URL (they only sign the request headers).
Errors carry the HTTP code and the operation only, never the object name (the public Actions log is readable by anyone).
"""
from __future__ import annotations

import datetime as dt
import hashlib
import hmac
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
        to_sign = '\n'.join(['AWS4-HMAC-SHA256', amz, scope, hashlib.sha256(canonical.encode()).hexdigest()])
        k = hmac.new(('AWS4' + self.secret).encode(), day.encode(), hashlib.sha256).digest()
        for part in (self.region, 's3', 'aws4_request'):
            k = hmac.new(k, part.encode(), hashlib.sha256).digest()
        sig = hmac.new(k, to_sign.encode(), hashlib.sha256).hexdigest()
        headers['authorization'] = (f'AWS4-HMAC-SHA256 Credential={self.key_id}/{scope}, '
                                    f'SignedHeaders={";".join(names)}, Signature={sig}')
        return headers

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
