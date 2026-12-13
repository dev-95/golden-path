# GitHub settings

These settings live on GitHub, not in this repo, so they are set by hand.

The goal: nothing reaches `main` without a pull request and passing checks, except the commit that the build workflow makes to `envs/dev`. That job pushes with a deploy key, and deploy keys are the only thing allowed past the rules.

Do the steps in this order. Without the key, `deploy-dev` cannot push. With the ruleset but without the bypass, its push is rejected.

## 1. Environment

**Settings > Environments > New environment**

- Name: `deploy-dev`
- Deployment branches and tags: **Selected branches and tags**, then add a branch rule for `main`
- Leave required reviewers and the wait timer off, or dev deploys stop being automatic

Workflows on other branches cannot read this environment's secrets.

## 2. Deploy key

Run this in a terminal. It needs `gh auth login`.

```
dir=$(mktemp -d)
ssh-keygen -q -t ed25519 -N "" -C "golden-path deploy-dev" -f "$dir/key"
gh repo deploy-key add "$dir/key.pub" --repo dev-95/golden-path --allow-write --title deploy-dev
gh secret set DEPLOY_KEY --repo dev-95/golden-path --env deploy-dev < "$dir/key"
rm -r "$dir"
```

Afterwards the private key exists only as a secret in the `deploy-dev` environment. To replace it, run the commands again and delete the old key under **Settings > Deploy keys**.

## 3. Ruleset

**Settings > Rules > Rulesets > New ruleset > New branch ruleset**

| Setting | Value |
|---|---|
| Ruleset name | `main` |
| Enforcement status | Active |
| Bypass list | **Deploy keys**, set to **Always allow**. Nothing else, not even the admin role |
| Target branches | Include default branch |
| Restrict deletions | On |
| Require a pull request before merging | On, with **0** required approvals and the options under it off |
| Require status checks to pass | On, with `test` and `gitleaks`, both from GitHub Actions |
| Require branches to be up to date before merging | Off, or every dev deploy makes open pull requests out of date |
| Block force pushes | On |
| Everything else | Off |

The bypass covers every deploy key in the repo. GitHub does not let you pick one, so keep `deploy-dev` as the only deploy key.

## Check that it works

- A pull request cannot be merged until `test` and `gitleaks` are green.

  ![The merge button is disabled because the required test check failed](images/m5-merge-blocked.png)
- A direct push to `main` is rejected. Use a real push to test this: `git push --dry-run` reports success, because GitHub only applies the rules to a real one. This pushes an empty commit, so nothing changes if the rules are off:

  ```
  git fetch -q
  git push origin "$(git commit-tree 'origin/main^{tree}' -p origin/main -m 'ruleset test')":refs/heads/main
  ```

  ![A direct push to main rejected by the ruleset](images/m5-push-rejected.png)
- A change under `apps/` still ends with a `deploy(dev)` commit on `main`. The `deploy-dev` log says `Bypassed rule violations for refs/heads/main`.

All three were confirmed on 2026-12-13: the blocked merge with [PR 9](https://github.com/dev-95/golden-path/pull/9), which had a deliberate error and was closed without merging, and the deploy with [PR 6](https://github.com/dev-95/golden-path/pull/6).
