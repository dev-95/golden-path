include versions.env

SHELL := bash
.SHELLFLAGS := -o pipefail -c

KUBECONFORM := .tools/bin/kubeconform -strict -summary -kubernetes-version $(KUBERNETES_SCHEMA_VERSION) \
	-schema-location default \
	-schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/$(CRDS_CATALOG_COMMIT)/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'

.DEFAULT_GOAL := help
.PHONY: help doctor test lint tools test-chart test-policies test-manifests test-apps test-scripts cluster-up cluster-down bootstrap promote onboard

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' Makefile | awk -F ':.*## ' '{printf "%-14s %s\n", $$1, $$2}'

doctor: ## Check required tools and versions
	@./scripts/doctor.sh

test: lint test-chart test-policies test-manifests test-apps test-scripts ## Run all local checks

lint: ## yamllint
	@command -v yamllint >/dev/null || { echo "yamllint not found, run 'make doctor' for the install command"; exit 1; }
	yamllint --strict .

tools:
	@./scripts/install-tools.sh

test-chart: tools ## Lint and unit test the shared chart
	helm lint --strict charts/golden-path --values charts/golden-path/ci/test-values.yaml
	HELM_PLUGINS=$(CURDIR)/.tools/helm-plugins helm unittest --strict charts/golden-path

test-manifests: tools ## Render every app and validate all manifests with kubeconform
	@./scripts/render.sh
	helm template all-features charts/golden-path --namespace dev --values charts/golden-path/ci/test-values.yaml | $(KUBECONFORM) -
	$(KUBECONFORM) .build
	$(KUBECONFORM) -ignore-filename-pattern 'values\.yaml$$' platform

test-policies: ## Test the Kyverno policies, then check every rendered app against them
	@command -v kyverno >/dev/null || { echo "kyverno not found, run 'make doctor' for the install command"; exit 1; }
	kyverno test policies/ --require-tests --fail-only --remove-color
	@# Without the chart's schema, so Kyverno judges the app on its own. test-manifests applies the schema.
	@./scripts/render.sh --skip-schema-validation >/dev/null
	@./scripts/check-policies.sh

test-apps: tools ## Run each app's pytest tests
	@set -e; for tests in apps/*/test_*.py; do \
		echo "pytest $$tests"; \
		(cd "$$(dirname "$$tests")" && "$(CURDIR)/.tools/venv/bin/pytest" -q "$$(basename "$$tests")"); \
	done

test-scripts: tools ## Test the promotion and policy check scripts
	.tools/venv/bin/pytest -q scripts

cluster-up: ## Create the local k3d cluster
	@./scripts/cluster-up.sh

cluster-down: ## Delete the local k3d cluster and everything in it
	k3d cluster delete golden-path

bootstrap: ## Install Argo CD and apply the root app
	@./scripts/bootstrap.sh

promote: ## Open a promotion PR (APP=name FROM=dev TO=stage)
	@./scripts/promote.sh "$(APP)" "$(FROM)" "$(TO)"

onboard: ## Scaffold a new app (M5)
	@echo "$@: not implemented yet"
