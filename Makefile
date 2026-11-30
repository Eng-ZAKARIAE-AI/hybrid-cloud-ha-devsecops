SHELL := /bin/bash
.DEFAULT_GOAL := help

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

up: ## Create both sites, deploy the database, app, policies and edge
	./scripts/up.sh

down: ## Destroy everything
	./scripts/down.sh

status: ## Show the state of both sites
	@for s in site-a site-b; do echo "--- $$s"; kubectl --context k3d-$$s -n hybrid-app get cluster,pods 2>/dev/null || echo "unreachable"; done

demo-waf: ## SQLi/XSS blocked by ModSecurity at the edge
	./scripts/demo-waf.sh

demo-zero-trust: ## NetworkPolicies + admission policy enforcement
	./scripts/demo-zero-trust.sh

demo-trivy: ## Vulnerable image rejected by the Trivy gate
	./scripts/demo-trivy.sh

demo-failover: ## Kill site A, fail over traffic and database to site B
	./scripts/demo-failover.sh

demo-all: demo-waf demo-zero-trust demo-trivy demo-failover ## Run every scenario

test: ## Unit tests and lint for the app
	cd app && ruff check . && ruff format --check . && pytest -q

validate: ## Validate Kubernetes manifests
	for o in site-a site-b; do kubectl kustomize deploy/$$o | kubeconform -strict -summary -ignore-missing-schemas; done
	kubeconform -strict -summary deploy/policies

.PHONY: help up down status demo-waf demo-zero-trust demo-trivy demo-failover demo-all test validate
