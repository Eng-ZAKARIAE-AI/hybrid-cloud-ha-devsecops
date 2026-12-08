# Run Make recipes with Bash so the scripts use the expected shell features.
SHELL := /bin/bash
# Use the help target when the caller does not specify a target.
.DEFAULT_GOAL := help

# Print targets whose descriptions follow the ## convention.
help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

# Bootstrap the two local sites, application, database, policies and edge.
up: ## Create both sites, deploy the database, app, policies and edge
	./scripts/up.sh

# Remove the local demo infrastructure.
down: ## Destroy everything
	./scripts/down.sh

# Display cluster and pod status for each configured site.
status: ## Show the state of both sites
	@for s in site-a site-b; do echo "--- $$s"; kubectl --context k3d-$$s -n hybrid-app get cluster,pods 2>/dev/null || echo "unreachable"; done

# Demonstrate ModSecurity blocking SQL injection and XSS.
demo-waf: ## SQLi/XSS blocked by ModSecurity at the edge
	./scripts/demo-waf.sh

# Demonstrate network isolation and admission-policy enforcement.
demo-zero-trust: ## NetworkPolicies + admission policy enforcement
	./scripts/demo-zero-trust.sh

# Demonstrate Trivy accepting the app image and rejecting a vulnerable image.
demo-trivy: ## Vulnerable image rejected by the Trivy gate
	./scripts/demo-trivy.sh

# Demonstrate traffic and database failover from site A to site B.
demo-failover: ## Kill site A, fail over traffic and database to site B
	./scripts/demo-failover.sh

# Run all demos in order; the failover demo is destructive to the current setup.
demo-all: demo-waf demo-zero-trust demo-trivy demo-failover ## Run every scenario

# Run the app's lint, format check and unit tests.
test: ## Unit tests and lint for the app
	cd app && ruff check . && ruff format --check . && pytest -q

# Render and validate both Kustomize overlays and the admission policies.
validate: ## Validate Kubernetes manifests
	for o in site-a site-b; do kubectl kustomize deploy/$$o | kubeconform -strict -summary -ignore-missing-schemas; done
	kubeconform -strict -summary deploy/policies

# Mark command-like targets as phony so same-named files do not suppress them.
.PHONY: help up down status demo-waf demo-zero-trust demo-trivy demo-failover demo-all test validate
