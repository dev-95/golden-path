# Add your app in one PR

You need a name for your app, a name for your team, and code that runs in a container. You do not write any Kubernetes YAML.

## What your app must do

- Listen on port 8080. Use another port by setting `port` in `values.yaml`.
- Answer `/healthz` with a 2xx status when it is healthy.
- Run as a non-root user, and write files only to `/tmp`. The rest of the filesystem is read-only.

`apps/hello-api/` is a small working example, including the Dockerfile and tests.

## Steps

1. Create a branch and scaffold the app:

   ```
   git switch main && git pull
   git switch -c onboard/my-app
   make onboard APP=my-app TEAM=my-team
   ```

   This writes four files and refuses to touch an app that already exists:

   | File | What is in it |
   |---|---|
   | `apps/my-app/values.yaml` | Team and image name. Settings for every environment go here |
   | `envs/dev/my-app.yaml`, `envs/stage/my-app.yaml` | Image tag and hostname |
   | `envs/prod/my-app.yaml` | The same, plus `replicas: 2` |

2. Add your code and a `Dockerfile` to `apps/my-app/`. Tests named `test_*.py` in that folder run in CI.

3. Run `make test`. It checks your app against the chart and the [policies](policies.md), and the messages say what to fix.

4. Open the pull request:

   ```
   git add apps/my-app envs
   git commit -m "onboard my-app"
   git push -u origin onboard/my-app
   gh pr create --fill
   ```

5. Merge it once CI is green and it has been reviewed. The build workflow builds the image and commits its tag to `envs/dev/my-app.yaml`, and Argo CD deploys it to dev. Argo CD checks Git every few minutes.

6. Open `http://my-app.dev.localhost:8080`.

To go further, promote it: `make promote APP=my-app FROM=dev TO=stage`, then `FROM=stage TO=prod`. See [promotion.md](promotion.md).

## The `not-built` tag

The scaffold sets every image tag to `not-built`, because there is no image yet. Argo CD skips an environment while it has that tag, so a new app does not show up as broken pods in stage and prod. Leave the tags alone: the build sets dev, and `make promote` sets the other two.

## Common settings

These go in `apps/my-app/values.yaml` for every environment, or in `envs/<env>/my-app.yaml` for one. Every option is in [the chart's values.yaml](../charts/golden-path/values.yaml).

```yaml
envVars:
  LOG_LEVEL: info
resources:
  requests: {cpu: 100m, memory: 128Mi}
  limits: {cpu: 500m, memory: 256Mi}
autoscaling:
  enabled: true
  minReplicas: 2
  maxReplicas: 5
```

With autoscaling on, `replicas` is ignored and `minReplicas` must be at least 2.
