# Golden Path

[![ci](https://img.shields.io/github/actions/workflow/status/dev-95/golden-path/ci.yml?branch=main&label=ci)](https://github.com/dev-95/golden-path/actions/workflows/ci.yml) [![build-image](https://img.shields.io/github/actions/workflow/status/dev-95/golden-path/build-image.yml?branch=main&label=build-image)](https://github.com/dev-95/golden-path/actions/workflows/build-image.yml) [![license](https://img.shields.io/github/license/dev-95/golden-path)](LICENSE)

A small internal developer platform. An app team adds one folder and opens one pull request, and gets a running app with safe defaults in dev, a reviewed path to prod, and no Kubernetes YAML to write.

It runs on a laptop, costs nothing, and is built with Argo CD, Helm, Kyverno and GitHub Actions on k3d. This is a portfolio project: everything described here is built and tested, but it has no real users.

**At a glance:** [new app live in dev 12 minutes after `make onboard`](docs/onboarding.md#how-long-it-took-for-worker) (about 6 without a registry glitch) · [0 failed requests during rollouts](docs/promotion.md#requests-during-a-release) (was 1,217) · [7 policies enforced](docs/policies.md) in CI and at admission · [`main` protected](docs/github-settings.md) by a pull request and 2 required checks

![Argo CD showing the platform and app environments synced](docs/images/m5-worker-onboarded.png)

## The problem

When every team writes its own Kubernetes YAML and pipelines:

- teams wait on DevOps tickets to ship,
- environments drift apart through hand edits,
- risky configs reach prod: no resource limits, `latest` tags, root containers, no probes,
- nobody can say who promoted what, or when.

## What this does about it

| Problem | Here |
|---|---|
| Waiting on tickets | `make onboard` plus [one pull request](docs/onboarding.md) deploys a new app to dev |
| Drift | Git is the only source of truth, and Argo CD reverts manual changes |
| Risky configs | [Seven policies](docs/policies.md) run on every pull request and again in the cluster |
| No audit trail | [Every promotion is a pull request](docs/promotion.md), and a rollback is a `git revert` |

An app's shared settings are three lines. The chart supplies the rest: probes, limits, a non-root read-only container, labels, a Service and a clean shutdown.

```yaml
team: platform
image:
  repository: ghcr.io/dev-95/hello-api
```

## How it works

```mermaid
flowchart TB
  subgraph github[GitHub]
    pr[Pull request] --> ci[CI checks]
    ci -->|merge| main[main]
    main -->|app code| build[Build image]
    build -->|new dev tag| main
    build -->|push| ghcr[GHCR]
  end

  subgraph k3d[k3d cluster]
    argo[Argo CD] --> kyverno[Kyverno]
    kyverno --> envs
    subgraph envs[Environments]
      direction LR
      dev[dev] -.->|promote PR| stage[stage] -.->|promote PR| prod[prod]
    end
  end

  main -->|sync| argo
  ghcr -.->|images| envs
```

- **Deploy:** merging app code builds an image tagged with the Git commit. The build commits that tag to `envs/dev`, and Argo CD deploys it.
- **Promote:** `make promote` opens a pull request that copies the tag from dev to stage, then from stage to prod. It changes one line.
- **Guard:** `main` only accepts pull requests with passing checks, apart from the build's tag commit to `envs/dev`, made with a deploy key. Anything that skips CI is still rejected by Kyverno in the cluster.

## Guardrails

| Policy | What it blocks | Why |
|---|---|---|
| `disallow-latest-tag` | Images with `:latest` or no tag | Nobody can say what is running, and a rollback may change nothing |
| `restrict-image-registries` | Images from outside `ghcr.io/dev-95/` | They have not been through our build |
| `require-non-root` | Root or privileged containers, and privilege escalation | Limits what an attacker can do from inside a container |
| `require-requests-limits` | Containers without CPU and memory requests and limits | One app could starve the others |
| `require-probes` | Containers without liveness and readiness probes | Traffic would reach pods that are not ready, and stuck pods would never restart |
| `require-team-label` | Workloads without a `team` label | Everything running needs an owner |
| `require-prod-replicas` | Fewer than 2 replicas in prod | One crash would take the app down |

System namespaces are excluded, so policies don't block the platform's own components. Each policy has passing and failing test cases. More in [policies.md](docs/policies.md).

![make test output: the disallow-latest-tag policy fails hello-api in dev](docs/images/m4-ci-blocked.png)

*In the checks: with `hello-api` set to `:latest`, the policy unit tests pass, then the rendered manifest for dev fails `disallow-latest-tag`.*

```
$ grep image: latest-pod.yaml
      image: ghcr.io/dev-95/hello-api:latest

$ kubectl apply --dry-run=server --context k3d-golden-path -n dev -f latest-pod.yaml
Error from server: error when creating "latest-pod.yaml":
admission webhook "vpol.validate.kyverno.svc-fail-ec8ebbf5" denied the request:
Policy disallow-latest-tag failed: Images must use a fixed tag or a digest,
not :latest or no tag. Set image.tag to a Git SHA.
exit code: 1
```

*In the cluster: Kyverno rejects a `:latest` pod applied with `kubectl`, bypassing CI.*

The way into `main` is guarded too. A direct push and a merge with a failing check were both tried, and GitHub blocked both. Screenshots and settings are in [github-settings.md](docs/github-settings.md#check-that-it-works).

## Quickstart

You need Docker and a few command line tools, on Linux or WSL2 (amd64). `make doctor` lists what is missing and how to install it. Port 8080 must be free.

```
git clone https://github.com/dev-95/golden-path && cd golden-path
make doctor
make cluster-up
make bootstrap
```

`make bootstrap` took 88 seconds, and the whole platform was running 4 minutes 23 seconds after starting `make doctor`. That was measured from a fresh clone on an 8-core laptop that already had the k3s image. A first run also has to download that.

```
kubectl --context k3d-golden-path -n argocd get applications
curl http://hello-api.dev.localhost:8080
```

Then try to break a rule:

```
kubectl --context k3d-golden-path -n dev run bad --image=nginx:latest
```

Kyverno rejects it and says why. `make bootstrap` prints how to open the Argo CD UI, `make test` runs every check that CI runs apart from the secret scan, and `make cluster-down` deletes everything.

The cluster follows `main` of this repo. To deploy your own changes, fork it and replace `dev-95` in `platform/`, `apps/`, `policies/` and `scripts/onboard.sh`, then set up the [GitHub settings](docs/github-settings.md).

## Decisions and tradeoffs

- **[One cluster, one namespace per environment](docs/adr/0001-namespaces-per-env.md).** Free and simple, but the environments share nodes and an API server, so isolation is weak.
- **[Argo CD manages everything, itself included](docs/adr/0002-app-of-apps.md).** One bootstrap command, then only Git. A bad merge reaches the platform just as fast.
- **[Policies in CI and at admission, in Audit before Deny](docs/adr/0003-audit-then-deny.md).** Teams get feedback in the pull request, and `kubectl` cannot go around it. The cost is that Kyverno is in the path of every deploy.
- **One shared chart.** Teams write almost nothing, and a fix reaches every app. A mistake does too: the chart is [not versioned per environment](docs/promotion.md#limits).

## A failure, and the fix

The first release after protecting `main` returned a `Bad Gateway`. CI and Argo CD were green, and it would have been easy to put down to bad luck.

**Cause:** when a pod was replaced, it stopped at once, but the ingress kept sending it requests for a moment.

**Fix:** the shared chart now keeps a stopping pod serving for 5 more seconds, so every app gets it.

**Proof:** steady traffic through 10 rollouts per row, on a separate cluster:

| Chart | Replicas | Requests | Failed |
|---|---|---|---|
| Before | 1 | 8,167 | 522 |
| Before | 2 | 10,766 | 695 |
| After | 1 | 7,776 | **0** |
| After | 2 | 10,927 | **0** |

A second replica did not help, so prod was affected too. Details are in [promotion.md](docs/promotion.md#requests-during-a-release).

Two more are written up: a [policy check that passed without checking anything](docs/adr/0003-audit-then-deny.md#consequences), and an [image push that failed halfway](docs/onboarding.md#how-long-it-took-for-worker).

## Cost

Nothing. The cluster runs locally, and GitHub Actions and GHCR are free for public repositories. No cloud account is used. `make cluster-down` removes the cluster and everything in it.

## What a production version would add

- Separate clusters per environment, with prod in its own cloud account
- Versioned chart releases, promoted the same way as images
- At least one required approval, and code owners for `platform/` and `policies/`
- An Argo CD project per team, so a team can only deploy to its own namespaces, and single sign-on
- Secrets from a secret manager. There is no way to give an app a secret today
- Image scanning and signing, with a policy that only admits signed images
- Metrics, alerts and dashboards
- Several replicas of Kyverno and Argo CD

## Repo map

| Path | What is there |
|---|---|
| `apps/<app>/` | An app's code and settings |
| `envs/<env>/<app>.yaml` | What runs in each environment: image tag, replicas, hostname |
| `charts/golden-path/` | The shared chart, its schema and tests |
| `policies/` | Kyverno policies and their test cases |
| `platform/` | What Argo CD installs: itself, Kyverno, namespaces, apps |
| `docs/` | [Onboarding](docs/onboarding.md), [promotion](docs/promotion.md), [policies](docs/policies.md), [GitHub settings](docs/github-settings.md), [decisions](docs/adr/) |

Built with Claude Code as a pair programmer. I set the design and reviewed every change and its test results. [CLAUDE.md](CLAUDE.md) has the spec and the milestone log.

License: [MIT](LICENSE)
