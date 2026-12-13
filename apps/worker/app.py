"""A tiny background worker: does a small job every few seconds and reports its health over HTTP."""

import hashlib
import json
import os
import signal
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Worker:
    def __init__(self, interval):
        self.interval = interval
        self.jobs_done = 0
        self.last_run = time.monotonic()

    def run_once(self):
        hashlib.sha256(str(self.jobs_done).encode()).hexdigest()  # stand-in for real work
        self.jobs_done += 1
        self.last_run = time.monotonic()

    def run_forever(self):
        while True:
            self.run_once()
            time.sleep(self.interval)

    def healthy(self):
        """False once the loop has missed several runs, so Kubernetes restarts a stuck worker."""
        return time.monotonic() - self.last_run < self.interval * 3 + 5


class Handler(BaseHTTPRequestHandler):
    worker = None

    def do_GET(self):
        path = self.path.split("?", 1)[0]
        if path == "/healthz":
            healthy = self.worker.healthy()
            self.reply(200 if healthy else 503, {"status": "ok" if healthy else "stuck"})
        elif path == "/":
            version = os.environ.get("APP_VERSION", "unknown")
            self.reply(200, {"app": "worker", "version": version, "jobs_done": self.worker.jobs_done})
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
    Handler.worker = Worker(float(os.environ.get("INTERVAL_SECONDS", "5")))
    threading.Thread(target=Handler.worker.run_forever, daemon=True).start()
    port = int(os.environ.get("PORT", "8080"))
    print(f"listening on {port}", flush=True)
    ThreadingHTTPServer(("", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
