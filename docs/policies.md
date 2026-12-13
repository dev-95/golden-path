# Policies

Seven Kyverno policies in `policies/` check every workload in dev, stage and prod. They run twice: on every pull request, and again when something is created or changed in the cluster. An app that uses the shared chart with its defaults passes all of them, apart from the prod replica count, which `make onboard` sets.

| Policy | What it requires | Why |
|---|---|---|
| `disallow-latest-tag` | A fixed image tag or a digest | With a moving tag nobody can say what is running, and a rollback may change nothing |
| `restrict-image-registries` | Images from `ghcr.io/dev-95/` | Other images have not been through our build |
| `require-non-root` | `runAsNonRoot: true`, no privileged containers, `allowPrivilegeEscalation: false` | Limits what an attacker can do from inside a container |
| `require-requests-limits` | CPU and memory requests and limits on every container | Pods get scheduled properly, and one app cannot starve the others |
| `require-probes` | Liveness and readiness probes. Jobs are skipped | Without them, traffic reaches pods that are not ready and stuck pods are never restarted |
| `require-team-label` | A `team` label on the workload and its pods | Everything running has an owner |
| `require-prod-replicas` | At least 2 replicas, and at least 2 as an autoscaler's minimum. Prod only | One crash or node drain should not take the app down |

The image and security rules also cover init containers and `kubectl debug` containers.

The policies are `ValidatingPolicy` resources with `validationActions: [Deny]`. Why they started in Audit is in [ADR 0003](adr/0003-audit-then-deny.md).

![Argo CD with the kyverno and policies apps synced](images/m4-argocd-kyverno.png)

## What a blocked change looks like

`make test`, which CI also runs, after setting the dev tag to `latest` ([screenshot](images/m4-ci-blocked.png), taken locally):

```
FAIL .build/dev/hello-api.yaml
policy disallow-latest-tag -> resource dev/Deployment/hello-api failed:
1 - validation Images must use a fixed tag or a digest, not :latest or no tag. Set image.tag to a Git SHA.
```

In the cluster, for a pod that skipped the pull request ([screenshot](images/m4-admission-denied.png)):

```
$ kubectl apply --dry-run=server -n dev -f latest-pod.yaml
Error from server: error when creating "latest-pod.yaml": admission webhook "vpol.validate.kyverno.svc-fail-ec8ebbf5" denied the request: Policy disallow-latest-tag failed: Images must use a fixed tag or a digest, not :latest or no tag. Set image.tag to a Git SHA.
```

## Fixing a violation

The message names the policy and the fix. For an app on the shared chart:

| Policy | Fix |
|---|---|
| `disallow-latest-tag` | Let the build or `make promote` set `image.tag` in `envs/<env>/<app>.yaml` |
| `restrict-image-registries` | Set `image.repository` to `ghcr.io/dev-95/<app>` in `apps/<app>/values.yaml` |
| `require-team-label` | Set `team` in `apps/<app>/values.yaml` |
| `require-prod-replicas` | Set `replicas: 2` or more in `envs/prod/<app>.yaml`, or `autoscaling.minReplicas: 2` or more if autoscaling is on |
| `require-non-root`, `require-requests-limits`, `require-probes` | The chart sets these. If one fails, the workload is not using the chart, or the chart has a bug |

Run `make test-policies` to check before pushing.

## Exceptions

Exceptions are switched off today, because no app needs one. If one did:

1. The platform team turns the feature on in `platform/kyverno/values.yaml`, with `features.policyExceptions.enabled: true` and `namespace: kyverno`, so only exceptions in that namespace count.
2. The app team opens a pull request with a `PolicyException`. It names one policy, matches one app in one environment, and has a reason and an end date.
3. The platform team reviews and merges it, and Argo CD applies it. `scripts/check-policies.sh` would also need to pass the file to `kyverno apply --exception`, or CI would keep failing.

```yaml
apiVersion: policies.kyverno.io/v1
kind: PolicyException
metadata:
  name: hello-api-dev-latest
  namespace: kyverno
spec:
  policyRefs:
    - name: disallow-latest-tag
      kind: ValidatingPolicy
  matchConditions:
    - name: only-hello-api-in-dev
      expression: >-
        object.metadata.namespace == 'dev' &&
        object.metadata.?labels[?'app.kubernetes.io/name'].orValue('') == 'hello-api'
  expiresAt: "2027-01-15T00:00:00Z"
  properties:
    reason: why this is needed
```

This example was tested with the Kyverno CLI, where it exempts dev and still fails stage. It has not been run in a cluster. The CLI ignores `expiresAt`, so an expired exception has to be deleted from Git.

## Changing a policy

Each policy has test cases in `policies/tests/<policy>/`, with resources that must pass, fail or be skipped. Add a case with every change. Start a new policy with `validationActions: [Audit]`, read the reports, then switch it to `[Deny]`:

```
kubectl --context k3d-golden-path get policyreports -A
```

## Autoscaling and the replica policy

Kubernetes fills in `replicas: 1` when a Deployment leaves it out, before Kyverno sees it. So the policy cannot tell "the autoscaler decides" from "one replica". The chart therefore starts an autoscaled Deployment at `minReplicas`, the policy also checks the autoscaler's minimum, and Argo CD ignores replica changes made by the autoscaler. It still reverts a manual `kubectl scale`. This was tested on a throwaway cluster, where an app scaled to 5 stayed at 5 through a new release.

## Limits

- **System namespaces are not checked.** `kube-system`, `kube-public`, `kube-node-lease`, `argocd` and `kyverno` are excluded in each policy, and all but `kyverno` also in `platform/kyverno/values.yaml` (the chart adds that one itself). A new platform namespace has to be added to both.
- **If Kyverno crashes, changes in dev, stage and prod are rejected** until it is back. Running pods and the system namespaces are not affected. If it is shut down cleanly, it removes its webhook first and changes are let in unchecked. Both were seen on a test cluster. Production would run three replicas.
- **CI only blocks a merge if `main` has the ruleset** in [github-settings.md](github-settings.md). Without it, admission still blocks the deploy.
