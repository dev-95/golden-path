# Golden Path

When every team writes its own Kubernetes YAML and pipelines, they end up waiting on DevOps tickets, environments drift apart through hand edits, risky configs reach prod (no resource limits, `latest` tags, root containers, no probes), and nobody can say who promoted what. Golden Path is a small internal developer platform meant to fix that: a team adds one folder with a short `values.yaml`, Git is the source of truth, Argo CD keeps the cluster matching Git, Kyverno blocks unsafe configs, and one shared Helm chart supplies safe defaults.

**Status: work in progress.** Built so far: a local k3d cluster, Argo CD managing itself from this repo, the shared [golden-path chart](charts/golden-path/values.yaml), one sample app, `hello-api`, in dev, stage and prod, [promotion by pull request](docs/promotion.md), and [Kyverno policies](docs/policies.md) that block unsafe configs in CI and at admission. See [CLAUDE.md](CLAUDE.md) for the spec and milestones.
