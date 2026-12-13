# Promotion and rollback

Git decides what runs where. Each environment has one file per app, `envs/<env>/<app>.yaml`, and Argo CD deploys whatever `main` says. Moving a version forward means copying its image tag from one file to the next.

```
merge a change in apps/<app>/  ->  build-image workflow  ->  bot commit to envs/dev
make promote dev -> stage      ->  PR, review, merge     ->  Argo CD syncs stage
make promote stage -> prod     ->  PR, review, merge     ->  Argo CD syncs prod
```

## Dev: automatic

When a change under `apps/` reaches `main`, `.github/workflows/build-image.yml` runs the CI checks, builds each changed app, and pushes `ghcr.io/dev-95/<app>:<git-sha>`. It then commits that tag to `envs/dev/<app>.yaml`. The tag is the full commit SHA, so a running image can always be traced to its source.

The bot commit does not start another build. It only changes `envs/`, which the workflow does not watch. The job pushes it with a deploy key, see [github-settings.md](github-settings.md).

A failed image push is retried, because GHCR sometimes rejects a good image with `unknown blob`. If a build fails or is skipped, the next run picks it up, because it compares the app with the commit dev is running. To retry by hand, run `gh workflow run build-image.yml`.

## Stage and prod: one reviewed PR each

```
make promote APP=hello-api FROM=dev TO=stage
make promote APP=hello-api FROM=stage TO=prod
```

This needs `gh auth login` once. The command reads the tags from `main` on GitHub, pushes a branch that changes one line, and opens a PR. It does not touch your checkout and it never merges. Only dev to stage and stage to prod are allowed, so nothing skips stage.

Before approving, check that the app is Synced and Healthy in the environment it comes from. Argo CD polls Git every few minutes, so the change appears shortly after the merge.

## Rollback

Revert the promotion commit. The previous tag comes back and Argo CD deploys it.

```
git switch main && git pull
git log --oneline --no-merges -- envs/prod/hello-api.yaml    # find the promotion commit
git switch -c rollback/hello-api-prod
git revert <commit>
git push -u origin rollback/hello-api-prod
gh pr create --fill
```

Merge that PR like any other. Use the promotion commit itself, not the merge commit; `--no-merges` hides merge commits for this reason.

Do not roll back with `kubectl` or the Argo CD UI. Self-heal is on, so Argo CD would put the version from Git back.

Reverting an app's first promotion to an environment sets its tag back to `not-built`, and Argo CD then removes the app from that environment. There is no earlier version to go back to.

A rollback only changes one environment. If dev also has the bad version, fix it with a new commit under `apps/`.

## What is tested

`make test-scripts` runs the promotion and rollback steps against a local Git remote with a fake `gh`. The same steps were also run by hand on a throwaway k3d cluster with Argo CD: deploy to dev, promote to stage, promote to prod, then revert. Each step changed only its own environment, and after the revert prod served the old version again.

## Limits

Files in this repo cannot force a pull request or a passing check. That takes a ruleset on `main`, described in [github-settings.md](github-settings.md). It asks for no approvals, because one person maintains this repo and GitHub does not let you approve your own pull request. A team should require at least one.
