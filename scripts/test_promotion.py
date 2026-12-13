"""Tests for image-tag.sh, changed-apps.sh and promote.sh, using a local Git remote
and a fake gh that records its arguments."""

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest

SCRIPTS = Path(__file__).resolve().parent
PROMOTE_BRANCH = "promote/demo-stage-"


class Repo:
    def __init__(self, tmp_path):
        self.path = tmp_path / "work"
        self.gh_log = tmp_path / "gh.log"
        bin_dir = tmp_path / "bin"
        bin_dir.mkdir()
        gh = bin_dir / "gh"
        gh.write_text(f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{self.gh_log}"\n')
        gh.chmod(0o755)
        self.env = {
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "HOME": str(tmp_path),
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "test",
            "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_NAME": "test",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
        }
        subprocess.run(["git", "init", "-q", "--bare", "-b", "main", tmp_path / "origin.git"], check=True)
        self.path.mkdir()
        self.git("init", "-q", "-b", "main")
        self.git("remote", "add", "origin", str(tmp_path / "origin.git"))
        (self.path / "scripts").mkdir()
        for script in SCRIPTS.glob("*.sh"):
            shutil.copy(script, self.path / "scripts")
        self.write("apps/demo/Dockerfile", "FROM scratch\n")
        for env in ("dev", "stage", "prod"):
            self.write(f"envs/{env}/demo.yaml", 'image:\n  tag: "0.1.0"\n')
        self.commit("start")

    def write(self, name, text):
        file = self.path / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)

    def git(self, *args):
        return subprocess.run(
            ["git", *args], cwd=self.path, env=self.env, check=True, capture_output=True, text=True
        ).stdout.strip()

    def commit(self, message):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message)
        self.git("push", "-q", "origin", "main")
        return self.git("rev-parse", "HEAD")

    def run(self, script, *args):
        return subprocess.run(
            [self.path / "scripts" / script, *args], cwd=self.path, env=self.env, capture_output=True, text=True
        )

    def tag(self, env, ref="origin/main"):
        self.git("fetch", "-q", "origin")
        return self.git("show", f"{ref}:envs/{env}/demo.yaml").split('"')[1]

    def deploy_to_dev(self):
        """What the build workflow does: tag dev with the commit the image was built from."""
        sha = self.git("rev-parse", "HEAD")
        assert self.run("image-tag.sh", "set", "envs/dev/demo.yaml", sha).returncode == 0
        self.commit("deploy")
        return sha


@pytest.fixture
def repo(tmp_path):
    return Repo(tmp_path)


def test_promote_opens_a_pr_and_never_merges(repo):
    sha = repo.deploy_to_dev()
    (repo.path / "unrelated.txt").write_text("local work")

    result = repo.run("promote.sh", "demo", "dev", "stage")

    assert result.returncode == 0, result.stderr
    branch = f"origin/{PROMOTE_BRANCH}{sha[:12]}"
    assert repo.tag("stage", branch) == sha
    assert repo.git("diff", "--name-only", "origin/main", branch) == "envs/stage/demo.yaml"
    assert repo.tag("stage") == "0.1.0", "main must not change until the PR is merged"
    log = repo.gh_log.read_text()
    assert "pr create --base main" in log
    assert "merge" not in [line.split()[1] for line in log.splitlines() if line.startswith("pr ")]
    assert repo.git("branch", "--show-current") == "main"
    assert repo.git("status", "--porcelain") == "?? unrelated.txt"
    assert len(repo.git("worktree", "list").splitlines()) == 1


def test_reverting_the_promotion_commit_restores_the_old_tag(repo):
    sha = repo.deploy_to_dev()
    repo.run("promote.sh", "demo", "dev", "stage")
    repo.git("fetch", "-q", "origin")
    repo.git("merge", "-q", "--no-ff", "-m", "merge PR", f"origin/{PROMOTE_BRANCH}{sha[:12]}")
    repo.git("push", "-q", "origin", "main")
    assert repo.tag("stage") == sha

    commit = repo.git("log", "-1", "--no-merges", "--format=%H", "--", "envs/stage/demo.yaml")
    repo.git("revert", "--no-edit", commit)
    repo.git("push", "-q", "origin", "main")

    assert repo.tag("stage") == "0.1.0"
    assert repo.tag("dev") == sha


@pytest.mark.parametrize(
    ("args", "message"),
    [
        (("demo", "dev", "prod"), "Cannot promote from dev to prod"),
        (("demo", "prod", "stage"), "Cannot promote from prod to stage"),
        (("demo", "dev"), "Usage"),
        (("../demo", "dev", "stage"), "Invalid app name"),
        (("nope", "dev", "stage"), "does not exist"),
        (("demo", "dev", "stage"), "Nothing to promote"),
    ],
)
def test_promote_refuses(repo, args, message):
    result = repo.run("promote.sh", *args)
    assert result.returncode != 0
    assert message in result.stderr
    assert "promote/" not in repo.git("ls-remote", "--heads", "origin")


def test_promote_refuses_an_app_that_was_never_built(repo):
    repo.run("image-tag.sh", "set", "envs/dev/demo.yaml", "not-built")
    repo.commit("onboard")
    result = repo.run("promote.sh", "demo", "dev", "stage")
    assert result.returncode != 0
    assert "no image in dev yet" in result.stderr


def test_promote_refuses_when_the_branch_already_exists(repo):
    repo.deploy_to_dev()
    assert repo.run("promote.sh", "demo", "dev", "stage").returncode == 0
    result = repo.run("promote.sh", "demo", "dev", "stage")
    assert result.returncode != 0
    assert "already exists" in result.stderr


def test_changed_apps(repo):
    def changed():
        return json.loads(repo.run("changed-apps.sh").stdout)

    assert changed() == ["demo"], "a tag that is not a commit always builds"
    repo.deploy_to_dev()
    assert changed() == [], "the bot's own commit must not cause a build"
    repo.write("apps/demo/app.py", "print()\n")
    repo.commit("change app")
    repo.write("README.md", "docs\n")
    repo.commit("unrelated")
    assert changed() == ["demo"], "a missed build is still picked up later"


@pytest.mark.parametrize("tag", ["latest", "", "a b", 'x"y', "a/b"])
def test_image_tag_rejects_bad_tags(repo, tag):
    assert repo.run("image-tag.sh", "set", "envs/dev/demo.yaml", tag).returncode != 0
    assert repo.run("image-tag.sh", "get", "envs/dev/demo.yaml").stdout == "0.1.0\n"
