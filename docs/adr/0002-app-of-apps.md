# 0002: Bootstrap the platform with an Argo CD app-of-apps

- **Status:** accepted
- **Date:** 2026-12-11

## Context

Something has to install Argo CD before Argo CD can install anything else. After that first step, platform components should come from Git, not from commands someone ran by hand.

## Decision

`make bootstrap` installs Argo CD with Helm and applies one root Application, `platform/root-app.yaml`. The root app syncs every manifest under `platform/`: the namespaces, itself, and an Application for Argo CD. New components, such as Kyverno in M4, are added by committing a file there.

Argo CD manages its own install. The chart version lives only in `platform/argocd/application.yaml`, and the bootstrap script reads it from there, so the first install and the later syncs use the same version and the same `values.yaml`.

## Alternatives considered

- **Install each component from the bootstrap script:** simple, but changes made later by hand would never be noticed or reverted.
- **An ApplicationSet for platform components:** useful for many similar apps. The platform has a few different ones, so plain Applications are easier to read. ApplicationSets will generate the team apps in M2.
- **Flux:** also does GitOps well. Argo CD was picked for its UI, which makes sync state easy to show.

## Consequences

- A new cluster needs two commands, `make cluster-up` and `make bootstrap`. Everything else comes from Git.
- Argo CD must be able to read the repo. Until it can, the root app exists but cannot sync.
- Prune and self-heal are on, so a bad merge to `main` reaches the platform quickly, and a bad Argo CD values change can break Argo CD itself. Recovery is to fix `main` and run `make bootstrap` again.
- The environment namespaces are marked `Prune=false`, so deleting one from Git does not delete everything running in it.
- Everything uses the `default` AppProject, which allows any source and destination. A production setup would restrict the platform and each team to their own projects, and require review for changes under `platform/`.
