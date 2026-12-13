# 0003: Check policies in CI and at admission, in Audit first and then Deny

- **Status:** accepted
- **Date:** 2026-12-13

## Context

Unsafe configs should never reach the cluster, and a team should find out in the pull request, not from a failed sync. But a blocking policy can also do damage: a wrong rule can stop every deploy, or stop the platform from repairing itself.

## Decision

Run the same policy files in two places. CI renders every app for every environment and checks the result. Kyverno checks again at admission.

Roll policies out in two steps. They started with `validationActions: [Audit]`, which only writes PolicyReports. Once the reports for dev, stage and prod showed no violations, all seven were switched to `[Deny]`. CI fails on a violation in both modes.

Write them as `ValidatingPolicy`. The plan said `ClusterPolicy`, but Kyverno 1.20 no longer runs it.

## Alternatives considered

- **CI only:** gives fast feedback, but anyone with `kubectl` access can go around it.
- **Admission only:** nothing gets around it, but the team finds out after the merge, when Argo CD fails to sync.
- **Deny from the start:** quicker, but the first sign of a wrong rule would be a blocked deploy.
- **`ClusterPolicy` on Kyverno 1.19:** matches the plan, but needs a full rewrite at the next upgrade.
- **Kubernetes ValidatingAdmissionPolicy:** built in and also uses CEL, but without PolicyReports for what is already running or Kyverno's test command.

## Consequences

- One set of rules, so CI and the cluster cannot disagree about a policy.
- Kyverno is now in the path of every change to dev, stage and prod. System namespaces are excluded so the platform can always recover. What happens when Kyverno is down is in [docs/policies.md](../policies.md#limits).
- `kyverno apply policies/` looked like the obvious CI command, but it found our test files in that directory, skipped all the policies and exited 0. `scripts/check-policies.sh` names each file and fails unless every policy was applied.
- The chart's schema also rejects `latest`. The overlap is deliberate, because a workload does not have to use the chart. The policy check renders without the schema so that it is tested on its own.

In production I would keep each new policy in Audit for a few weeks instead of minutes, send the reports to the owning teams, and switch to Deny one policy at a time.
