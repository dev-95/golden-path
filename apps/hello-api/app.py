"""A tiny HTTP service with no dependencies, used to exercise the platform."""

import json
import os
import signal
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/healthz":
            self.reply(200, {"status": "ok"})
        elif path == "/":
            self.reply(200, {"app": "hello-api", "version": os.environ.get("APP_VERSION", "unknown")})
        else:
            self.reply(404, {"error": "not found"})

    def reply(self, status, body):
        payload = json.dumps(body).encode() + b"\n"
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main():
    # Python as PID 1 ignores SIGTERM unless it is handled, which would make
    # every pod shutdown wait for the full grace period.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    port = int(os.environ.get("PORT", "8080"))
    version = os.environ.get("APP_VERSION", "unknown")
    print(f"hello-api {version} listening on {port}", flush=True)
    ThreadingHTTPServer(("", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
