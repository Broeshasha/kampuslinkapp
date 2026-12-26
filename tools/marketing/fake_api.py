"""A small fake platform for the tests: a real web server on this machine only. No real account, key or upload."""
import json
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer


class Fake:
    """script(request) -> (code, headers, body) or 'cut' (the connection breaks without an answer)."""

    def __init__(self, script):
        self.script, self.seen = script, []
        fake = self

        class H(BaseHTTPRequestHandler):
            def handle_any(self):
                body = self.rfile.read(int(self.headers.get('content-length') or 0))
                r = {'method': self.command, 'path': self.path, 'headers': {k.lower(): v for k, v in self.headers.items()}, 'body': body}
                fake.seen.append(r)
                a = fake.script(r)
                if a == 'cut':
                    self.close_connection = True
                    self.connection.close()
                    return
                code, headers, out = a
                out = out if isinstance(out, bytes) else json.dumps(out).encode()
                self.send_response(code)
                for k, v in headers.items():
                    self.send_header(k, v)
                self.send_header('content-length', str(len(out)))
                self.end_headers()
                self.wfile.write(out)
            do_GET = do_POST = do_PUT = handle_any

            def log_message(self, *a):
                pass

            def finish(self):
                try:
                    super().finish()
                except (OSError, ValueError):
                    pass

        class Quiet(HTTPServer):
            def handle_error(self, *a):
                pass
        self.server = Quiet(('127.0.0.1', 0), H)
        self.url = f'http://127.0.0.1:{self.server.server_port}'
        threading.Thread(target=self.server.serve_forever, kwargs={'poll_interval': .01}, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()
