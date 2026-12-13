"""Tests for check-policies.sh, using the real policies and the real kyverno CLI."""

import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


@pytest.fixture
def repo(tmp_path):
    (tmp_path / "scripts").mkdir()
    shutil.copy(ROOT / "scripts/check-policies.sh", tmp_path / "scripts")
    shutil.copytree(ROOT / "policies", tmp_path / "policies")
    render(tmp_path, "ghcr.io/dev-95/demo", "1.0.0")
    return tmp_path


def render(repo, image, tag):
    manifest = repo / ".build/dev/demo.yaml"
    manifest.parent.mkdir(parents=True, exist_ok=True)
    # --skip-schema-validation lets :latest through the chart, so only the policy can stop it.
    manifest.write_text(
        subprocess.run(
            ["helm", "template", "demo", ROOT / "charts/golden-path", "--namespace", "dev", "--skip-schema-validation",
             "--set", f"team=platform,env=dev,image.repository={image},image.tag={tag}"],
            check=True, capture_output=True, text=True,
        ).stdout
    )


def check(repo):
    return subprocess.run([repo / "scripts/check-policies.sh"], capture_output=True, text=True)


def test_good_app_passes(repo):
    result = check(repo)
    assert result.returncode == 0, result.stderr
    assert "ok   .build/dev/demo.yaml" in result.stdout


def test_latest_tag_fails_with_the_policy_message(repo):
    render(repo, "ghcr.io/dev-95/demo", "latest")
    result = check(repo)
    assert result.returncode == 1
    assert "Images must use a fixed tag or a digest" in result.stderr


def test_unreadable_policy_fails_instead_of_being_skipped(repo):
    policy = repo / "policies/require-probes.yaml"
    policy.write_text(policy.read_text().replace("kind: ValidatingPolicy", "kind: ClusterPolicy"))
    result = check(repo)
    assert result.returncode == 1
    assert "expected 7 policies to be applied" in result.stderr


def test_nothing_rendered_fails(repo):
    shutil.rmtree(repo / ".build")
    assert check(repo).returncode == 1
