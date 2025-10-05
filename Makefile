# Makefile for n8n Multi-Cloud Automation
# Provides convenient commands for common operations

.PHONY: help install validate deploy status logs backup restore update clean destroy test

# Default target
help: ## Show this help message
	@echo "n8n Multi-Cloud Automation"
	@echo "=========================="
	@echo ""
	@echo "Available commands:"
	@echo ""
	@awk 'BEGIN {FS = ":.*?## "} /^[a-zA-Z_-]+:.*?## / {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)
	@echo ""
	@echo "Examples:"
	@echo "  make quick-start                    # Interactive setup"
	@echo "  make deploy DOMAIN=example.com      # Deploy to example.com"
	@echo "  make status DOMAIN=example.com      # Check deployment status"
	@echo "  make backup DOMAIN=example.com      # Create backup"
	@echo ""

# Variables
DOMAIN ?= 
CLOUD_PROVIDER ?= aws
ENVIRONMENT ?= production
SUBDOMAIN ?= n8n
EMAIL ?= 

# Validation
check-domain:
	@if [ -z "$(DOMAIN)" ]; then \
		echo "❌ Error: DOMAIN is required"; \
		echo "Usage: make <command> DOMAIN=yourdomain.com"; \
		exit 1; \
	fi

# Installation and setup
install: ## Install required dependencies
	@echo "🔧 Installing dependencies..."
	@if command -v brew >/dev/null 2>&1; then \
		echo "Installing via Homebrew..."; \
		brew install terraform docker jq curl; \
	elif command -v apt-get >/dev/null 2>&1; then \
		echo "Installing via apt..."; \
		sudo apt-get update && sudo apt-get install -y terraform docker.io jq curl; \
	elif command -v yum >/dev/null 2>&1; then \
		echo "Installing via yum..."; \
		sudo yum install -y terraform docker jq curl; \
	else \
		echo "Please install manually: terraform, docker, jq, curl"; \
	fi

quick-start: ## Interactive quick start setup
	@echo "🚀 Starting interactive setup..."
	@./scripts/quick-start.sh

# Validation and testing
validate: ## Validate Terraform configuration
	@echo "🔍 Validating configuration..."
	@./scripts/validate-terraform.sh

test: check-domain ## Run integration tests
	@echo "🧪 Running integration tests..."
	@./scripts/test-deployment.sh -d $(DOMAIN) -p $(CLOUD_PROVIDER)

health-check: check-domain ## Run health checks
	@echo "🏥 Running health checks..."
	@./scripts/health-check.sh -d $(DOMAIN) -s $(SUBDOMAIN)

# Deployment operations
deploy: check-domain ## Deploy n8n infrastructure
	@if [ -z "$(EMAIL)" ]; then \
		echo "❌ Error: EMAIL is required for SSL certificates"; \
		echo "Usage: make deploy DOMAIN=yourdomain.com EMAIL=admin@yourdomain.com"; \
		exit 1; \
	fi
	@echo "🚀 Deploying n8n to $(DOMAIN)..."
	@./scripts/deploy-n8n.sh -d $(DOMAIN) -s $(SUBDOMAIN) -p $(CLOUD_PROVIDER) -e $(ENVIRONMENT) --email $(EMAIL) --auto-approve

deploy-with-monitoring: check-domain ## Deploy with monitoring enabled
	@if [ -z "$(EMAIL)" ]; then \
		echo "❌ Error: EMAIL is required for SSL certificates"; \
		exit 1; \
	fi
	@echo "🚀 Deploying n8n with monitoring to $(DOMAIN)..."
	@./scripts/deploy-n8n.sh -d $(DOMAIN) -s $(SUBDOMAIN) -p $(CLOUD_PROVIDER) -e $(ENVIRONMENT) --email $(EMAIL) --enable-monitoring --auto-approve

# Management operations
status: check-domain ## Show deployment status
	@echo "📊 Checking status for $(DOMAIN)..."
	@./scripts/manage-n8n.sh status -d $(DOMAIN) -p $(CLOUD_PROVIDER)

logs: check-domain ## View application logs
	@echo "📋 Viewing logs for $(DOMAIN)..."
	@./scripts/manage-n8n.sh logs -d $(DOMAIN) -p $(CLOUD_PROVIDER)

restart: check-domain ## Restart services
	@echo "🔄 Restarting services for $(DOMAIN)..."
	@./scripts/manage-n8n.sh restart -d $(DOMAIN) -p $(CLOUD_PROVIDER) --force

update: check-domain ## Update containers
	@echo "⬆️  Updating containers for $(DOMAIN)..."
	@./scripts/manage-n8n.sh update -d $(DOMAIN) -p $(CLOUD_PROVIDER) --force

# Backup operations
backup: check-domain ## Create full backup
	@echo "💾 Creating backup for $(DOMAIN)..."
	@./scripts/manage-n8n.sh backup -d $(DOMAIN) -p $(CLOUD_PROVIDER) --backup-type full

backup-data: check-domain ## Create data-only backup
	@echo "💾 Creating data backup for $(DOMAIN)..."
	@./scripts/manage-n8n.sh backup -d $(DOMAIN) -p $(CLOUD_PROVIDER) --backup-type data

backup-config: check-domain ## Create config-only backup
	@echo "💾 Creating config backup for $(DOMAIN)..."
	@./scripts/manage-n8n.sh backup -d $(DOMAIN) -p $(CLOUD_PROVIDER) --backup-type config

restore: check-domain ## Restore from backup
	@echo "📥 Restoring backup for $(DOMAIN)..."
	@./scripts/manage-n8n.sh restore -d $(DOMAIN) -p $(CLOUD_PROVIDER)

# Monitoring operations
setup-monitoring: check-domain ## Setup monitoring stack
	@if [ -z "$(EMAIL)" ]; then \
		echo "❌ Error: EMAIL is required for monitoring setup"; \
		exit 1; \
	fi
	@echo "📊 Setting up monitoring for $(DOMAIN)..."
	@./scripts/setup-monitoring.sh -d $(DOMAIN) -g $$(openssl rand -base64 12) -e $(EMAIL)

start-monitoring: ## Start monitoring services
	@echo "📊 Starting monitoring services..."
	@./scripts/start-monitoring.sh

check-monitoring: ## Check monitoring health
	@echo "📊 Checking monitoring health..."
	@./scripts/check-monitoring.sh

# SSL operations
ssl-renew: check-domain ## Renew SSL certificates
	@echo "🔒 Renewing SSL certificates for $(DOMAIN)..."
	@./scripts/manage-n8n.sh ssl-renew -d $(DOMAIN) -p $(CLOUD_PROVIDER)

# Cleanup operations
clean: check-domain ## Clean up resources
	@echo "🧹 Cleaning up resources for $(DOMAIN)..."
	@./scripts/manage-n8n.sh cleanup -d $(DOMAIN) -p $(CLOUD_PROVIDER) --force

destroy: check-domain ## Destroy deployment (DANGEROUS)
	@echo "💥 This will PERMANENTLY DESTROY the deployment for $(DOMAIN)!"
	@echo "All data will be lost unless you have backups."
	@read -p "Type 'DESTROY' to confirm: " confirm; \
	if [ "$$confirm" = "DESTROY" ]; then \
		./scripts/manage-n8n.sh destroy -d $(DOMAIN) -p $(CLOUD_PROVIDER) --force; \
	else \
		echo "Destruction cancelled."; \
	fi

# Development operations
format: ## Format Terraform code
	@echo "🎨 Formatting Terraform code..."
	@terraform fmt -recursive terraform/

lint: ## Lint configuration files
	@echo "🔍 Linting configuration..."
	@terraform fmt -check -recursive terraform/
	@if command -v tflint >/dev/null 2>&1; then \
		cd terraform && tflint; \
	else \
		echo "tflint not installed, skipping..."; \
	fi

security-scan: ## Run security scan
	@echo "🔒 Running security scan..."
	@./scripts/validate-terraform.sh security

cost-estimate: ## Estimate deployment costs
	@echo "💰 Estimating costs..."
	@./scripts/validate-terraform.sh cost

# Documentation
docs: ## Generate documentation
	@echo "📚 Documentation available in docs/ directory"
	@echo "Key documents:"
	@echo "  - docs/DEPLOYMENT.md - Complete deployment guide"
	@echo "  - docs/MULTI-CLOUD.md - Multi-cloud setup"
	@echo "  - docs/TROUBLESHOOTING.md - Common issues"
	@echo "  - docs/SECURITY.md - Security best practices"

# CI/CD helpers
ci-validate: ## Validate for CI/CD
	@echo "🔍 Running CI validation..."
	@terraform fmt -check -recursive terraform/
	@./scripts/validate-terraform.sh

ci-test: ## Run tests for CI/CD
	@echo "🧪 Running CI tests..."
	@if [ -n "$(DOMAIN)" ] && [ -n "$(EMAIL)" ]; then \
		./scripts/test-deployment.sh -d $(DOMAIN) -p $(CLOUD_PROVIDER) --cleanup-on-failure; \
	else \
		echo "Skipping integration tests (DOMAIN and EMAIL required)"; \
	fi

# Information
info: ## Show project information
	@echo "n8n Multi-Cloud Automation"
	@echo "=========================="
	@echo ""
	@echo "Project Structure:"
	@echo "  terraform/     - Infrastructure as Code"
	@echo "  docker/        - Container configurations"
	@echo "  scripts/       - Automation scripts"
	@echo "  docs/          - Documentation"
	@echo "  .github/       - CI/CD workflows"
	@echo ""
	@echo "Supported Cloud Providers:"
	@echo "  - AWS (Free Tier available)"
	@echo "  - Azure (Pay-as-you-go)"
	@echo "  - DigitalOcean (Simple pricing)"
	@echo ""
	@echo "Key Features:"
	@echo "  - Multi-cloud deployment"
	@echo "  - Automatic SSL certificates"
	@echo "  - Monitoring and alerting"
	@echo "  - Automated backups"
	@echo "  - CI/CD integration"
	@echo ""

version: ## Show version information
	@echo "n8n Multi-Cloud Automation v1.0.0"
	@echo ""
	@echo "Component versions:"
	@if command -v terraform >/dev/null 2>&1; then \
		echo "  Terraform: $$(terraform version -json | jq -r '.terraform_version')"; \
	fi
	@if command -v docker >/dev/null 2>&1; then \
		echo "  Docker: $$(docker --version | cut -d' ' -f3 | tr -d ',')"; \
	fi
	@if command -v jq >/dev/null 2>&1; then \
		echo "  jq: $$(jq --version | tr -d 'jq-')"; \
	fi