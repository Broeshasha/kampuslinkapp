"""The free AI that drafts the pack: Google Gemini API (free tier). The key is the GitHub secret GEMINI_API_KEY
(typed by the founder into GitHub; never printed, never in a URL: it goes in the x-goog-api-key header).
The model name comes from config.json ("model", then "fallback_model"), so a switch is a one-line edit.

Calm on failure (no retry storm): per call at most 2 tries per model. A 429 (quota) waits once (Retry-After, max
ai_wait_seconds_max) then tries the fallback model; if that is out of quota too -> QuotaError (the workflow tries
again later the same day, then tells the founder "pack delayed"). Any other failure -> AIError.

Only the prompt text built by prompts.py is sent: the playbook and public CDN facts. Nothing else.
"""
from __future__ import annotations

import json
import os
import re
import time
import urllib.error
import urllib.request

ENDPOINT = 'https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent'


class AIError(Exception):
    pass


class QuotaError(AIError):
    pass


def parse_json(text: str):
    """The model is asked for JSON; tolerate a ```json fence around it."""
    t = (text or '').strip()
    m = re.search(r'```(?:json)?\s*(.*?)```', t, re.S)
    if m:
        t = m.group(1).strip()
    try:
        return json.loads(t)
    except json.JSONDecodeError as e:
        raise AIError(f'the AI did not answer with JSON ({e.msg})') from e


def _seconds(v) -> int:
    try:
        return max(1, int(float(v)))
    except (TypeError, ValueError):
        return 30


class GeminiAI:
    def __init__(self, config: dict, key: str | None = None, opener=urllib.request.urlopen, sleep=time.sleep):
        self.key = (key if key is not None else os.environ.get('GEMINI_API_KEY', '')).strip()
        if not self.key:
            raise AIError('no GEMINI_API_KEY secret')
        self.models = [m for m in (config.get('model'), config.get('fallback_model')) if m]
        self.temperature = config.get('temperature', 0.7)
        self.wait_max = config.get('ai_wait_seconds_max', 60)
        self.timeout = config.get('ai_timeout_seconds', 90)
        self.opener, self.sleep = opener, sleep
        self.calls = 0
        self.used_model = None

    def _post(self, model: str, system: str, prompt: str) -> dict:
        body = json.dumps({
            'systemInstruction': {'parts': [{'text': system}]},
            'contents': [{'role': 'user', 'parts': [{'text': prompt}]}],
            'generationConfig': {'temperature': self.temperature, 'responseMimeType': 'application/json'},
        }).encode('utf-8')
        req = urllib.request.Request(ENDPOINT.format(model=model), data=body, method='POST', headers={
            'content-type': 'application/json', 'x-goog-api-key': self.key})
        self.calls += 1
        with self.opener(req, timeout=self.timeout) as r:
            return json.loads(r.read().decode('utf-8'))

    def generate(self, system: str, prompt: str):
        quota_hit = False
        last = 'unknown error'
        for model in self.models:
            for attempt in (1, 2):
                try:
                    data = self._post(model, system, prompt)
                except urllib.error.HTTPError as e:
                    if e.code == 429:
                        quota_hit = True
                        wait = min(self.wait_max, _seconds(e.headers.get('retry-after') if e.headers else None))
                        last = f'{model}: quota (429)'
                        if attempt == 1:
                            self.sleep(wait)
                            continue
                        break  # next model
                    if e.code in (500, 502, 503, 504) and attempt == 1:
                        last = f'{model}: HTTP {e.code}'
                        self.sleep(15)
                        continue
                    last = f'{model}: HTTP {e.code}'
                    break
                except Exception as e:  # timeouts, DNS: never print the request (it has the key header)
                    last = f'{model}: {type(e).__name__}'
                    if attempt == 1:
                        self.sleep(15)
                        continue
                    break
                cands = data.get('candidates') or []
                parts = ((cands[0].get('content') or {}).get('parts') or []) if cands else []
                text = ''.join(p.get('text', '') for p in parts)
                if not text:
                    last = f'{model}: empty answer ({(cands[0].get("finishReason") if cands else "no candidate")})'
                    break
                self.used_model = model
                return parse_json(text)
        if quota_hit:
            raise QuotaError(f'free AI quota used up ({last})')
        raise AIError(last)


class FakeAI:
    """Dry runs and tests: answers from a function(system, prompt) -> python object. Never touches the network."""

    def __init__(self, answer):
        self.answer = answer
        self.calls = 0
        self.prompts: list[str] = []
        self.used_model = 'fake'

    def generate(self, system: str, prompt: str):
        self.calls += 1
        self.prompts.append(system + '\n' + prompt)
        out = self.answer(system, prompt)
        if isinstance(out, Exception):
            raise out
        return out
