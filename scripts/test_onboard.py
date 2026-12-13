"""Tests for onboard.sh, including that a new app passes the real chart, schema and policies."""

import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


@pytest.fixture
def repo(tmp_path):
    (tmp_path / "scripts").mkdir()
    for script in ("onboard.sh", "render.sh", "check-policies.sh", "changed-apps.sh", "image-tag.sh"):
        shutil.copy(ROOT / "scripts" / script, tmp_path / "scripts")
    shutil.copytree(ROOT / "policies", tmp_path / "policies")
    shutil.copytree(ROOT / "charts", tmp_path / "charts")
    for env in ("dev", "stage", "prod"):
        (tmp_path / "envs" / env).mkdir(parents=True)
    (tmp_path / "apps").mkdir()
    return tmp_path


def run(repo, script, *args):
    return subprocess.run([repo / "scripts" / script, *args], capture_output=True, text=True)


def files(repo):
    return {str(p.relative_to(repo)): p.read_text() for d in ("apps", "envs") for p in (repo / d).rglob("*") if p.is_file()}


def test_new_app_passes_the_chart_schema_and_every_policy(repo):
    result = run(repo, "onboard.sh", "demo", "payments")
    assert result.returncode == 0, result.stderr
    assert sorted(files(repo)) == [
        "apps/demo/values.yaml", "envs/dev/demo.yaml", "envs/prod/demo.yaml", "envs/stage/demo.yaml",
    ]
    assert "replicas: 2\n" in files(repo)["envs/prod/demo.yaml"]
    assert "replicas" not in files(repo)["envs/dev/demo.yaml"]

    rendered = run(repo, "render.sh")
    assert rendered.returncode == 0, rendered.stderr
    checked = run(repo, "check-policies.sh")
    assert checked.returncode == 0, checked.stderr
    assert checked.stdout.count("ok ") == 3


def test_new_app_is_built_once_it_has_a_dockerfile(repo):
    run(repo, "onboard.sh", "demo", "payments")
    assert run(repo, "changed-apps.sh").stdout.strip() == "[]"
    (repo / "apps/demo/Dockerfile").write_text("FROM scratch\n")
    assert run(repo, "changed-apps.sh").stdout.strip() == '["demo"]'


@pytest.mark.parametrize("team", ["123", "true", "null"])
def test_team_names_that_look_like_other_yaml_types_still_work(repo, team):
    assert run(repo, "onboard.sh", "demo", team).returncode == 0
    rendered = run(repo, "render.sh")
    assert rendered.returncode == 0, rendered.stderr


@pytest.mark.parametrize(
    ("app", "team", "message"),
    [
        ("", "payments", "Usage"),
        ("demo", "", "Usage"),
        ("Demo", "payments", "Invalid app name"),
        ("my_app", "payments", "Invalid app name"),
        ("1demo", "payments", "Invalid app name"),
        ("demo-", "payments", "Invalid app name"),
        ("../demo", "payments", "Invalid app name"),
        ("demo\nx", "payments", "Invalid app name"),
        ("a" * 41, "payments", "Invalid app name"),
        ("demo", "Pay Ments", "Invalid team name"),
    ],
)
def test_refuses_bad_names(repo, app, team, message):
    result = run(repo, "onboard.sh", app, team)
    assert result.returncode != 0
    assert message in result.stderr
    assert files(repo) == {}


@pytest.mark.parametrize("existing", ["apps/demo/app.py", "envs/prod/demo.yaml"])
def test_refuses_to_overwrite(repo, existing):
    (repo / existing).parent.mkdir(parents=True, exist_ok=True)
    (repo / existing).write_text("mine\n")
    result = run(repo, "onboard.sh", "demo", "payments")
    assert result.returncode != 0
    assert "already exists" in result.stderr
    assert files(repo) == {existing: "mine\n"}
