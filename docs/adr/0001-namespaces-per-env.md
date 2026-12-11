# 0001: One namespace per environment on one cluster

- **Status:** accepted
- **Date:** 2026-12-11

## Context

The platform needs dev, stage and prod so that promotion between them means something. The project also has to cost close to nothing and run on one laptop. Three clusters would use more memory than the machine can spare and would not change how promotion through Git works.

## Decision

Run one k3d cluster with three namespaces, `dev`, `stage` and `prod`, each labelled `env=<name>`. Argo CD creates them from `platform/namespaces.yaml`.

## Alternatives considered

- **Three k3d clusters:** closer to production, but three control planes on one laptop, plus cluster registration in Argo CD, for little extra learning.
- **vcluster per environment:** better isolation than namespaces, but one more component to install and explain.
- **A single environment:** cheapest, but then there is no promotion to show.

## Consequences

- Easy to run and free. One Argo CD sees every environment without extra credentials.
- Isolation is weak. All environments share the API server, nodes, CRDs and cluster-wide policies. A broken controller or a noisy dev workload can affect prod, and a Kubernetes upgrade hits every environment at once.
- The `env` label gives policies a way to treat prod differently, for example the prod-only replica rule planned for M4.

In production I would use separate clusters per environment, with prod in its own cloud account. That gives separate IAM boundaries and lets upgrades and policy changes be tried in dev first. The Git layout could stay the same: each generated Argo CD Application would point at a different cluster instead of a different namespace.
