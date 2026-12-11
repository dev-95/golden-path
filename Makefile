.DEFAULT_GOAL := help
.PHONY: help doctor test cluster-up cluster-down bootstrap promote onboard

help: ## List targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "%-14s %s\n", $$1, $$2}'

doctor: ## Check required tools and versions
	@./scripts/doctor.sh

test: ## Run all local checks (yamllint only for now)
	@command -v yamllint >/dev/null || { echo "yamllint not found, run 'make doctor' for the install command"; exit 1; }
	yamllint --strict .

cluster-up: ## Create the local k3d cluster
	@./scripts/cluster-up.sh

cluster-down: ## Delete the local k3d cluster and everything in it
	k3d cluster delete golden-path

bootstrap: ## Install Argo CD and apply the root app
	@./scripts/bootstrap.sh

promote: ## Open a promotion PR (M3)
onboard: ## Scaffold a new app (M5)
promote onboard:
	@echo "$@: not implemented yet"
