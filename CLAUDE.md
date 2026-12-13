# CLAUDE.md: Golden Path (Internal Developer Platform)

> Spec for Claude Code. Read this whole file before every session. Update the **Status** section at the end of every session.

## 1. What we're building

A small but real **Internal Developer Platform**: a self-serve "golden path" for deploying apps to Kubernetes.

An app team adds **one folder with a short `values.yaml`** in a pull request. After that, the platform:

1. deploys the app to **dev** automatically (Argo CD, GitOps),
2. promotes it to **stage** and **prod** only through **reviewed promotion PRs**,
3. **blocks unsafe configs** (Kyverno) before they reach the cluster, in CI and at admission,
4. gives every app the same safe defaults through **one shared Helm chart**.

### The problem it solves

Every team writing its own Kubernetes YAML and pipelines leads to: teams waiting on DevOps tickets, drift between environments (hand edits in prod), risky configs in prod (no limits, `latest` tags, root containers, no probes), and no audit trail of who promoted what. Here, Git is the single source of truth, Argo CD keeps clusters matching Git, Kyverno enforces the rules, and the shared chart gives good defaults.

### Who this is for

A portfolio project that mirrors real platform / DevEx / GitOps work. A hiring manager should be able to read the README in 3 minutes and understand the architecture, the decisions, and one real failure we hit and fixed.

## 2. Hard rules

- **Cost near $0.** Everything runs on a local **k3d** cluster. Optional cloud proof (Milestone 6) runs for a few hours at most and is torn down the same day.
- **Never push `main`.** Work on a branch, push the branch, and open a PR. The human merges. `main` is protected by a ruleset (docs/github-settings.md).
- **Never apply anything to a cloud account** without showing the plan and getting an explicit "approved".
- **No secrets in the repo.** No real credentials, account IDs, emails, phone numbers or personal details anywhere in the repo or its history. Run gitleaks in CI.
- **Pin versions.** Pin every tool, chart and image to a specific version (no `latest`, no floating tags). Before pinning, check the current stable release from the official source; don't guess version numbers from memory.
- **Honest docs.** The README describes only what's built and tested. No invented users, numbers or claims.
- **Plain, human writing** in docs and commit messages. No em dashes. No marketing tone.
- **Small steps.** One milestone at a time. At the end of each milestone: tests/checks pass, Status updated, commit on a branch, open a PR, then stop and summarize.

## 3. Environment

- Developer machine: Windows with **WSL2 Ubuntu**. Work inside WSL2 (repo at `~/golden-path`), using Docker Desktop's WSL integration.
- Tools: `docker`, `k3d`, `kubectl`, `helm`, `argocd` CLI, `kyverno` CLI, `gh` (optional), `make`.
- Milestone 0 adds a `make doctor` target that checks every tool is installed at the expected version and prints how to install anything missing.

## 4. Architecture

```
GitHub repo (single source of truth)
 ├─ platform/          Argo CD root app (app-of-apps), Kyverno, namespaces, ApplicationSets
 ├─ charts/golden-path/  the one shared Helm chart every app uses
 ├─ apps/<app>/        each team's folder: values.yaml (+ optional per-env overrides)
 ├─ envs/{dev,stage,prod}/<app>.yaml   image tag + env overrides per environment
 └─ policies/          Kyverno ValidatingPolicies + test cases

k3d cluster "golden-path"
 ├─ argocd        Argo CD, watching the repo
 ├─ kyverno       admission controller enforcing policies/
 ├─ dev / stage / prod   one namespace per environment (simple on purpose; see ADR)
 └─ monitoring    (Milestone 6, optional) Prometheus + Grafana

Flow
 app code change → GitHub Actions builds image (GHCR), tags with git SHA
   → bot PR / commit bumps envs/dev/<app>.yaml → Argo CD syncs dev
 promotion: `make promote APP=x FROM=dev TO=stage` opens a PR copying the tag
   → needs review → merge → Argo CD syncs stage (same for prod)
 every PR: helm lint + template, kubeconform, kyverno CLI test against rendered manifests
```

Namespaces per environment on one cluster is a deliberate simplification for cost. Document it in an ADR along with what a real setup would do (separate clusters or accounts per env).

## 5. Repo layout

```
golden-path/
├─ CLAUDE.md
├─ README.md
├─ Makefile                 doctor, cluster-up, cluster-down, bootstrap, test, promote, onboard
├─ docs/
│  ├─ adr/                  0001-namespaces-per-env.md, 0002-app-of-apps.md, ...
│  ├─ onboarding.md         "add your app in one PR"
│  ├─ promotion.md
│  ├─ policies.md
│  └─ images/               screenshots (Argo CD UI, blocked deploy, etc.)
├─ platform/
│  ├─ root-app.yaml
│  ├─ argocd/               Argo CD install values
│  ├─ kyverno/              Kyverno install values
│  └─ appsets/              ApplicationSet(s) generating one Argo app per app per env
├─ charts/golden-path/      Chart.yaml, values.yaml, values.schema.json, templates/, tests/
├─ apps/
│  ├─ hello-api/            sample app 1 (tiny Python HTTP service + Dockerfile)
│  └─ worker/               sample app 2 (added in Milestone 5)
├─ envs/{dev,stage,prod}/
├─ policies/                ValidatingPolicies, with test cases in policies/tests/
├─ scripts/                 promote.sh, onboard.sh
└─ .github/workflows/       ci.yml, build-image.yml, promote.yml (if used)
```

## 6. The golden-path Helm chart

One chart, safe defaults, a small surface for teams. A team's `values.yaml` should usually be under 15 lines.

Defaults the chart must provide:
- Deployment with `resources.requests` and `limits` (sane defaults, overridable)
- liveness and readiness probes (default path `/healthz`, overridable)
- `securityContext`: runAsNonRoot, readOnlyRootFilesystem, drop ALL capabilities, no privilege escalation
- standard labels: `app.kubernetes.io/name`, `app.kubernetes.io/part-of`, `team`, `env`
- Service, optional Ingress, optional HPA (off by default), PodDisruptionBudget when replicas > 1
- `values.schema.json` so bad values fail at `helm lint` / template time with a clear message
- chart tests: `helm lint`, `helm template` snapshots or unit tests (helm-unittest), kubeconform

## 7. Kyverno policies (start in Audit, then Deny)

Each policy is a `ValidatingPolicy` (`policies.kyverno.io/v1`, CEL). Kyverno 1.20 removed `ClusterPolicy` and `validationFailureAction`. Start with `validationActions: [Audit]`, which only reports, then switch to `[Deny]`, which blocks.

Every policy picks its namespaces with a `namespaceSelector` on `kubernetes.io/metadata.name`. System namespaces (`kube-system`, `kube-public`, `kube-node-lease`, `argocd`, `kyverno`) are excluded, so the platform can never block itself. Add any new platform namespace to the list.

1. Disallow `:latest` or untagged images
2. Require CPU/memory requests and limits
3. Require runAsNonRoot and disallow privileged / privilege escalation
4. Require liveness and readiness probes
5. Require `team` label
6. Restrict image registries to an allow-list (GHCR for this repo)
7. (Prod only) require replicas >= 2

Each policy has a `kyverno test` case with at least one passing and one failing resource. CI runs `kyverno apply` / `kyverno test` against the rendered chart output for every app and env, so a bad config fails the PR, not the deploy.

## 8. Milestones

**M0: Scaffold.** Repo layout, Makefile with `doctor`, `.gitignore`, gitleaks config, empty CI that runs on PRs. README stub. ADR template.

**M1: Cluster + Argo CD app-of-apps.** `make cluster-up` creates the k3d cluster; `make bootstrap` installs Argo CD (pinned Helm chart) and applies the root app; the root app manages namespaces and itself. `make cluster-down` deletes everything. Proof: Argo CD UI shows the root app Healthy/Synced. ADR 0001 (namespaces per env), ADR 0002 (app-of-apps).

**M2: Golden-path chart + first app in dev.** `charts/golden-path` with the defaults in section 6 plus chart tests. `apps/hello-api` (tiny Python service with `/healthz`, Dockerfile, non-root). An ApplicationSet generates `hello-api-dev`. Proof: app reachable in dev through port-forward or ingress.

**M3: GitOps promotion.** GitHub Actions builds and pushes the image to GHCR tagged with the git SHA, then updates `envs/dev/hello-api.yaml`. `make promote APP= FROM= TO=` (scripts/promote.sh) creates a branch and PR that copies the tag forward. Stage and prod Argo apps exist and sync from merged changes only. Rollback = `git revert` of the promotion commit (document and test it). docs/promotion.md.

**M4: Kyverno guardrails.** Install Kyverno via Argo CD. Add the policies in section 7 in Audit mode, show policy reports, then switch to Deny. CI runs the kyverno checks. Proof: a deliberately bad deploy (e.g. `:latest` image) is blocked in CI and, if forced, rejected at admission. Capture screenshots. docs/policies.md.

**M5: Self-service onboarding.** `make onboard APP=name TEAM=team` (scripts/onboard.sh) scaffolds `apps/<name>/values.yaml` and `envs/*/<name>.yaml`. Onboard a second sample app (`worker`) using only that command plus one PR, and time it. docs/onboarding.md.

**M6 (optional): Observability + cloud proof.** Prometheus + Grafana via Argo CD with an Argo CD sync/health dashboard. Optional: run the same bootstrap against a short-lived EKS cluster (Terraform), take screenshots, destroy the same day. Show the plan and wait for approval before any apply.

**M7: Ship.** README for hiring managers: the problem, architecture diagram (Mermaid), a 5-minute quickstart, decisions and tradeoffs (link the ADRs), one real failure and how it was fixed, cost and teardown, what a production version would add. Tag `v0.1.0`. The human makes the repo public.

## 9. Definition of done (per milestone)

- `make test` passes locally (lint, chart tests, kubeconform, kyverno tests, Python tests for sample apps)
- CI green on the branch
- Docs for the milestone written
- Status section updated
- Commit on a branch, open a PR with a clear description. **Never push main.**

## 10. Status

_Update at the end of every session: date, milestone, what's done, what's next, open questions, known issues._

- 2026-12-11: Spec written. Nothing built yet. Next: M0.
- 2026-12-11: **M0 done.** Repo layout, Makefile (`doctor` and `test` work, the rest are stubs), pinned versions in `versions.env`, gitleaks config, CI workflow, ADR template, README stub. `make doctor` and `make test` pass locally.
  - Next: M1 (k3d cluster, Argo CD, root app).
  - Decision: Helm is pinned to 4.3.3 because Argo CD 3.6.6 bundles that version.
- 2026-12-11: **M1 done.** `make cluster-up`, `make bootstrap` and `make cluster-down` work. Argo CD 3.6.6 (chart 10.20.9) runs on k3s 1.37.3. ADRs 0001 and 0002 written.
  - Proof: `root` and `argocd` are Synced/Healthy from `main` on GitHub, and dev, stage and prod exist with their `env` labels. CI passed for the M0 and M1 pushes.
  - Decision: the repo is public, so Argo CD reads it without credentials.
  - Scripts always pass the `k3d-golden-path` context, and `cluster-up` does not change the current kubectl context.
  - Screenshot: `docs/images/m1-argocd-apps.png`.
  - Next: M2 (shared Helm chart, hello-api in dev).
- 2026-12-11: **M2 done.** Shared chart with schema and 24 helm-unittest tests, `hello-api` with pytest tests, ApplicationSet generating `<app>-<env>` (dev only for now), and `make test` running yamllint, helm lint, helm-unittest 1.3.0, kubeconform 0.8.0 and pytest 9.2.0. The last three install into `.tools/`.
  - Proof: `hello-api-dev` is Synced/Healthy from `main` on GitHub, and `/healthz` returns 200 through the ingress. CI passed for the M2 push, including the new chart, kubeconform and pytest checks.
  - Dev URL: http://hello-api.dev.localhost:8080
  - Next: M3 (image build to GHCR, stage and prod, promotion PRs).
- 2026-12-11: **M3 done.** `build-image.yml` builds changed apps, pushes `ghcr.io/dev-95/<app>:<git-sha>` and commits the tag to `envs/dev`. Stage and prod exist for `hello-api`. `make promote` opens the promotion PR. `make load-image` is gone. Docs in `docs/promotion.md`.
  - Proof: the first build on GitHub deployed `1fe5d35` to dev, PR 1 promoted it to stage and PR 2 to prod. All three apps are Synced/Healthy on that GHCR image, and the bot commit did not start another build.
  - Rollback by `git revert` was tested in a throwaway cluster and in `make test`, not on the real prod app.
  - Known issue: `0.1.0` was never pushed to GHCR, so reverting PR 1 or PR 2 would fail to pull on a new cluster. Later promotions do not have this problem.
  - Known issue: reviews are not enforced until `main` has a branch protection rule (see Limits in `docs/promotion.md`).
  - Screenshots: `docs/images/m3-argocd-envs.png`, `docs/images/m3-promotion-pr.png`.
  - Next: M4 (Kyverno policies, Audit first, then Enforce).
- 2026-12-13: **M4 done.** Kyverno 1.20.0 (chart 3.10.0) runs through Argo CD. Seven policies in Deny, 69 policy test cases, and every rendered app is checked by `make test` and CI. Docs in `docs/policies.md`, ADR 0003.
  - Proof: PolicyReports for dev, stage and prod were clean in Audit, with no changes needed to `hello-api`. In Deny, a `:latest` pod was rejected at admission (server-side dry run), and `make test` failed for a `:latest` tag on a throwaway branch. That branch was not pushed, so the failure was not shown on GitHub.
  - Decision: use `ValidatingPolicy`. Kyverno 1.20 no longer runs `ClusterPolicy`, and its CLI rejects it.
  - Decision: policies select namespaces with `namespaceSelector`, not CEL. Tested in the CLI, at admission and in background scans, with a control policy that had no exclusion.
  - Known issue: `kyverno apply policies/` applies nothing and exits 0 because of the test files in that directory. Use `scripts/check-policies.sh`.
  - Screenshots: `docs/images/m4-argocd-kyverno.png`, `docs/images/m4-ci-blocked.png` (local `make test`), `docs/images/m4-admission-denied.png`.
  - Next: M5 (`make onboard`, second sample app).
- 2026-12-13: **M5 done.** `make onboard` scaffolds an app, and `worker` was onboarded with it plus one PR. Autoscaling in prod now agrees with the replica policy. Docs in `docs/onboarding.md`.
  - Proof: PR 3 took `worker` from `make onboard` to healthy in dev in 11:56, including about 6 minutes lost to a failed image push. `worker-dev` is Synced/Healthy and answers at http://worker.dev.localhost:8080. Stage and prod have no `worker` until it is promoted.
  - Failure: GHCR rejected the first push with `unknown blob`. PR 4 added retries (`scripts/push-image.sh`). The next push worked first time, so the retry has only been tested with a fake docker.
  - Decision: the scaffold writes the tag `not-built`, and the ApplicationSet skips it, so a new app does not appear as broken pods in stage and prod.
  - Decision: an autoscaled Deployment starts at `minReplicas`, and Argo CD ignores replica changes made by the autoscaler (`kube-controller-manager`, or `k3s` on this cluster). Tested on a throwaway cluster. No app on the real one uses autoscaling.
  - Screenshot: `docs/images/m5-worker-onboarded.png`.
- 2026-12-13: **`main` is protected, and releases no longer drop requests.** `deploy-dev` pushes with a deploy key, the only thing that can bypass the ruleset. Settings are in `docs/github-settings.md`.
  - Proof: PR 6 went through the whole path. Checks passed, the human merged it, `deploy-dev` committed the tag to `main` with the deploy key, and `hello-api-dev` runs `3c0d16e`. Stage and prod did not change. A direct push to `main` was rejected (`docs/images/m5-push-rejected.png`).
  - Failure: `hello-api` returned `Bad Gateway` during that release, because the old pod stopped while the ingress still sent it requests. The chart now waits 5 seconds before stopping a pod. On a throwaway cluster, 10 rollouts per case went from 1,217 failed requests out of 18,933 to 0 out of 18,703 (`docs/promotion.md`).
  - Known issue: a change to the shared chart reaches dev, stage and prod at the same time (see Limits in `docs/promotion.md`).
- 2026-12-13: **M7: README written**, with a policy table, badges and an MIT license. A merge with a failing check was tried in PR 9 and blocked (`docs/images/m5-merge-blocked.png`).
  - Proof: the quickstart was run from a fresh clone on a throwaway cluster. All 8 Argo CD apps were Synced/Healthy after 4:23, and a bad pod was rejected.
  - M6 (monitoring and cloud proof) was skipped. It is optional.
  - The README was merged in PR 10. A follow-up PR redraws the diagram and corrects some wording.
  - The diagram was checked on GitHub at normal width, in two columns with readable text.
  - Next: the human tags `v0.1.0`.
