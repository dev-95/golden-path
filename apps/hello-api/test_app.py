import json
import threading
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

import pytest

import app


@pytest.fixture
def url():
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


def test_root_reports_version(url, monkeypatch):
    monkeypatch.setenv("APP_VERSION", "1.2.3")
    assert get(f"{url}/") == (200, {"app": "hello-api", "version": "1.2.3"})


def test_unknown_path_is_404(url):
    with pytest.raises(urllib.error.HTTPError) as error:
        get(f"{url}/nope")
    assert error.value.code == 404
