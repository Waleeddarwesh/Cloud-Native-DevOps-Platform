# iVolve Platform
#
#   make help          list targets
#   make validate      everything CI checks
#   make bootstrap ENV=dev
#
.DEFAULT_GOAL := help
SHELL := /bin/bash

ENV ?= dev
TF_DIR := infrastructure/terraform/environments/$(ENV)
ANSIBLE_DIR := infrastructure/ansible

.PHONY: help
help: ## List available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-22s\033[0m %s\n", $$1, $$2}'

# ------------------------------------------------------------------ validate
.PHONY: validate
validate: ## Run every check CI runs
	@./scripts/validate-all.sh

.PHONY: fmt
fmt: ## Format Terraform in place
	terraform fmt -recursive infrastructure/terraform

.PHONY: lint
lint: ## Lint Ansible and YAML
	ansible-lint $(ANSIBLE_DIR)
	yamllint kubernetes/ monitoring/ gitops/

# ----------------------------------------------------------------- terraform
.PHONY: tf-init tf-plan tf-apply tf-destroy
tf-init: ## terraform init for $(ENV)
	cd $(TF_DIR) && terraform init

tf-plan: ## terraform plan for $(ENV)
	cd $(TF_DIR) && terraform plan -out=tfplan

tf-apply: ## Apply the saved plan for $(ENV)
	cd $(TF_DIR) && terraform apply tfplan

tf-destroy: ## Destroy $(ENV) — asks first
	@read -p "Destroy the $(ENV) environment? type the name: " c; \
	 [ "$$c" = "$(ENV)" ] || { echo aborted; exit 1; }
	cd $(TF_DIR) && terraform destroy

# ------------------------------------------------------------------- ansible
.PHONY: ansible-check ansible-apply
ansible-check: ## Dry-run the full site playbook
	cd $(ANSIBLE_DIR) && ansible-playbook playbooks/site.yml --check --diff

ansible-apply: ## Run the full site playbook
	cd $(ANSIBLE_DIR) && ansible-playbook playbooks/site.yml --diff

# ---------------------------------------------------------------- kubernetes
.PHONY: k8s-diff k8s-render
k8s-render: ## Render the $(ENV) overlay
	kustomize build kubernetes/overlays/$(ENV)

k8s-diff: ## Diff the $(ENV) overlay against the live cluster
	kustomize build kubernetes/overlays/$(ENV) | kubectl diff -f - || true

# ---------------------------------------------------------------- operations
.PHONY: bootstrap health kubeconfig backup-etcd
bootstrap: ## Build $(ENV) from nothing
	./scripts/bootstrap-platform.sh $(ENV)

health: ## Verify $(ENV) is actually working
	./scripts/health-check.sh $(ENV)

kubeconfig: ## Fetch and merge the $(ENV) kubeconfig
	./scripts/get-kubeconfig.sh $(ENV)

backup-etcd: ## Snapshot etcd to S3 (run on a control plane node)
	./scripts/backup-etcd.sh $(ENV)

# ------------------------------------------------------------------ security
.PHONY: scan
scan: ## Security scan everything
	trivy config infrastructure/terraform --severity HIGH,CRITICAL
	trivy config kubernetes/ --severity HIGH,CRITICAL
	gitleaks detect --no-banner --redact
