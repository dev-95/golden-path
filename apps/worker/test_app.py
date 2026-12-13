import json
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

import app


@pytest.fixture
def worker(monkeypatch):
    worker = app.Worker(interval=1)
    monkeypatch.setattr(app.Handler, "worker", worker)
    return worker


@pytest.fixture
def url(worker):
    server = ThreadingHTTPServer(("127.0.0.1", 0), app.Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{server.server_port}"
    server.shutdown()
    server.server_close()


def get(url):
    with urllib.request.urlopen(url, timeout=5) as response:
        return response.status, json.load(response)


def test_healthz(url):
    assert get(f"{url}/healthz") == (200, {"status": "ok"})


def test_healthz_fails_when_the_worker_is_stuck(url, worker):
    worker.last_run -= 60
    with pytest.raises(urllib.error.HTTPError) as error:
        get(f"{url}/healthz")
    assert error.value.code == 503


def test_root_reports_jobs_done(url, worker, monkeypatch):
    monkeypatch.setenv("APP_VERSION", "1.2.3")
    worker.run_once()
    worker.run_once()
    assert get(f"{url}/") == (200, {"app": "worker", "version": "1.2.3", "jobs_done": 2})
