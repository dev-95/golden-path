"""Tests for push-image.sh with a fake docker that fails a set number of times."""

import os
import subprocess
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parent / "push-image.sh"


def push(tmp_path, failures):
    log = tmp_path / "docker.log"
    docker = tmp_path / "docker"
    docker.write_text(
        f'#!/bin/sh\necho "$*" >> "{log}"\n'
        f'[ "$(wc -l < "{log}")" -gt {failures} ] || {{ echo "unknown blob" >&2; exit 1; }}\n'
    )
    docker.chmod(0o755)
    env = {"PATH": f"{tmp_path}:{os.environ['PATH']}", "PUSH_RETRY_DELAY": "0"}
    result = subprocess.run([SCRIPT, "ghcr.io/x/demo:1"], env=env, capture_output=True, text=True)
    return result, log.read_text().splitlines()


@pytest.mark.parametrize(("failures", "pushes"), [(0, 1), (1, 2), (3, 4)])
def test_retries_until_the_push_works(tmp_path, failures, pushes):
    result, calls = push(tmp_path, failures)
    assert result.returncode == 0
    assert calls == ["push ghcr.io/x/demo:1"] * pushes


def test_gives_up_so_dev_is_not_pointed_at_a_missing_image(tmp_path):
    result, calls = push(tmp_path, failures=99)
    assert result.returncode == 1
    assert len(calls) == 4
    assert "unknown blob" in result.stderr
