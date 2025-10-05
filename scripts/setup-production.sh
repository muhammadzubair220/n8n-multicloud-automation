#!/bin/bash

# Production Setup Script for n8n Multi-Cloud Deployment
# This script sets up all production-ready components: backend, secrets, monitoring, and backups

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default values
PROJECT_NAME="${PROJECT_NAME:-n8n-multicloud}"
ENVIRONMENT="${ENVIRONMENT:-production}"
AWS_REGION="${AWS_REGION:-us-east-1}"
ALERT_EMAIL="${ALERT_EMAIL:-admin@example.com}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

log_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

log_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

log_error() {
    echo -e "${RED}❌ $1${NC}"
}

log_section() {
    echo -e "${PURPLE}🚀 $1${NC}"
    echo "=================================================="
}

# Function to check prerequisites
check_prerequisites() {
    log_section "Checking Prerequisites"
    
    local missing_tools=()
    
    # Check AWS CLI
    if ! command -v aws &> /dev/null; then
        missing_tools+=("aws-cli")
    fi
    
    # Check Terraform
    if ! command -v terraform &> /dev/null; then
        missing_tools+=("terraform")
    fi
    
    # Check jq
    if ! command -v jq &> /dev/null; then
        missing_tools+=("jq")
    fi
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        log_error "Missing required tools: ${missing_tools[*]}"
        echo "Please install the missing tools and try again."
        exit 1
    fi
    
    # Check AWS credentials
    if ! aws sts get-caller-identity > /dev/null 2>&1; then
        log_error "AWS CLI is not configured. Please run 'aws configure' first."
        exit 1
    fi
    
    log_success "All prerequisites met"
    echo ""
}

# Function to setup Terraform backend
setup_backend() {
    log_section "Setting up Terraform Remote Backend"
    
    cd "$SCRIPT_DIR"
    chmod +x setup-backend.sh
    
    export PROJECT_NAME="$PROJECT_NAME"
    export ENVIRONMENT="$ENVIRONMENT"
    export AWS_REGION="$AWS_REGION"
    
    ./setup-backend.sh
    
    log_success "Terraform backend setup completed"
    echo ""
}

# Function to setup secrets management
setup_secrets() {
    log_section "Setting up AWS Secrets Manager"
    
    cd "$SCRIPT_DIR"
    chmod +x setup-secrets.sh
    
    export PROJECT_NAME="$PROJECT_NAME"
    export ENVIRONMENT="$ENVIRONMENT"
    export AWS_REGION="$AWS_REGION"
    
    ./setup-secrets.sh
    
    log_success "Secrets management setup completed"
    echo ""
}

# Function to setup monitoring
setup_monitoring() {
    log_section "Setting up Monitoring and Alerting"
    
    cd "$SCRIPT_DIR"
    chmod +x setup-monitoring.sh
    
    export PROJECT_NAME="$PROJECT_NAME"
    export ENVIRONMENT="$ENVIRONMENT"
    export AWS_REGION="$AWS_REGION"
    export ALERT_EMAIL="$ALERT_EMAIL"
    
    ./setup-monitoring.sh
    
    log_success "Monitoring setup completed"
    echo ""
}

# Function to update main Terraform configuration
update_terraform_config() {
    log_section "Updating Main Terraform Configuration"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Add monitoring module to main.tf if not already present
    if ! grep -q "module.*monitoring" main.tf; then
        log_info "Adding monitoring module to main.tf..."
        
        cat >> main.tf << 'EOF'

# Monitoring Module
module "monitoring" {
  source = "./modules/monitoring"
  
  instance_name    = var.instance_name
  instance_id      = local.instance_id
  domain_name      = var.domain_name
  aws_region       = var.aws_region
  sns_topic_name   = "${var.instance_name}-alerts"
  alert_email      = var.letsencrypt_email
  
  tags = local.common_tags
  
  depends_on = [
    module.aws_n8n_server
  ]
}

# Backup Module
module "backup" {
  source = "./modules/backup"
  
  project_name         = "n8n-multicloud"
  environment          = var.environment
  ebs_volume_arn       = length(module.aws_n8n_server) > 0 ? module.aws_n8n_server[0].ebs_volume_arn : ""
  notification_email   = var.letsencrypt_email
  
  tags = local.common_tags
  
  depends_on = [
    module.aws_n8n_server
  ]
}
EOF
        log_success "Added monitoring and backup modules to main.tf"
    else
        log_info "Monitoring module already exists in main.tf"
    fi
    
    # Update outputs.tf to include new module outputs
    if ! grep -q "monitoring_dashboard_url" outputs.tf; then
        log_info "Adding monitoring outputs..."
        
        cat >> outputs.tf << 'EOF'

# Monitoring outputs
output "monitoring_dashboard_url" {
  description = "URL of the CloudWatch dashboard"
  value       = var.cloud_provider == "aws" && length(module.aws_n8n_server) > 0 ? module.monitoring.dashboard_url : null
}

output "backup_vault_name" {
  description = "Name of the AWS Backup vault"
  value       = var.cloud_provider == "aws" && length(module.aws_n8n_server) > 0 ? module.backup.backup_vault_name : null
}

output "backup_bucket_name" {
  description = "Name of the S3 backup bucket"
  value       = var.cloud_provider == "aws" && length(module.aws_n8n_server) > 0 ? module.backup.backup_bucket_name : null
}
EOF
        log_success "Added monitoring and backup outputs"
    else
        log_info "Monitoring outputs already exist"
    fi
    
    echo ""
}

# Function to update n8n-server module for production features
update_n8n_module() {
    log_section "Updating n8n Server Module for Production"
    
    cd "$PROJECT_ROOT/terraform/modules/n8n-server"
    
    # Add backup tag to EBS volume
    if ! grep -q "BackupEnabled" main.tf; then
        log_info "Adding backup tags to EBS volume..."
        
        # Update EBS volume tags to include BackupEnabled
        sed -i '/tags = merge(var.tags, {/,/})/ {
            /Name = /a\
    BackupEnabled = "true"
        }' main.tf
        
        log_success "Added backup tags to EBS volume"
    fi
    
    # Add CloudWatch agent instance profile to EC2 instance
    if ! grep -q "iam_instance_profile" main.tf; then
        log_info "Adding CloudWatch agent instance profile..."
        
        # This would require more complex sed operations, so we'll note it for manual update
        log_warning "Please manually add iam_instance_profile to EC2 instance configuration"
        log_info "Add this line to the aws_instance resource: iam_instance_profile = var.cloudwatch_instance_profile_name"
    fi
    
    echo ""
}

# Function to initialize Terraform with new backend
initialize_terraform() {
    log_section "Initializing Terraform with Remote Backend"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Read backend configuration
    if [ -f "backend-config.txt" ]; then
        source backend-config.txt
        
        log_info "Initializing Terraform with remote backend..."
        terraform init \
            -backend-config="bucket=$BUCKET_NAME" \
            -backend-config="key=n8n-multicloud/terraform.tfstate" \
            -backend-config="region=$AWS_REGION" \
            -backend-config="dynamodb_table=$DYNAMODB_TABLE"
        
        log_success "Terraform initialized with remote backend"
    else
        log_error "Backend configuration file not found. Please run setup-backend.sh first."
        exit 1
    fi
    
    echo ""
}

# Function to validate configuration
validate_configuration() {
    log_section "Validating Terraform Configuration"
    
    cd "$PROJECT_ROOT/terraform"
    
    log_info "Running terraform validate..."
    if terraform validate; then
        log_success "Terraform configuration is valid"
    else
        log_error "Terraform configuration validation failed"
        exit 1
    fi
    
    log_info "Running terraform plan..."
    if terraform plan -out=production.tfplan; then
        log_success "Terraform plan completed successfully"
    else
        log_error "Terraform plan failed"
        exit 1
    fi
    
    echo ""
}

# Function to display next steps
show_next_steps() {
    log_section "Production Setup Complete!"
    
    echo ""
    log_success "All production components have been configured:"
    echo "  ✅ Terraform remote backend (S3 + DynamoDB)"
    echo "  ✅ AWS Secrets Manager for sensitive data"
    echo "  ✅ CloudWatch monitoring and alerting"
    echo "  ✅ Automated backup system"
    echo ""
    
    echo "📋 Next Steps:"
    echo "1. Review the Terraform plan: terraform/production.tfplan"
    echo "2. Apply the configuration: terraform apply production.tfplan"
    echo "3. Confirm SNS email subscriptions in your inbox"
    echo "4. Test backup and monitoring systems"
    echo ""
    
    echo "📊 Monitoring:"
    echo "- CloudWatch Dashboard: Will be available after terraform apply"
    echo "- Email alerts configured for: $ALERT_EMAIL"
    echo "- Backup notifications: Enabled"
    echo ""
    
    echo "🔐 Security:"
    echo "- Secrets stored in AWS Secrets Manager"
    echo "- Terraform state encrypted in S3"
    echo "- Backup data encrypted with KMS"
    echo ""
    
    log_warning "Important: Confirm SNS email subscriptions to receive alerts!"
    echo ""
}

# Main execution
main() {
    echo "🏭 n8n Multi-Cloud Production Setup"
    echo "===================================="
    echo "Project: $PROJECT_NAME"
    echo "Environment: $ENVIRONMENT"
    echo "AWS Region: $AWS_REGION"
    echo "Alert Email: $ALERT_EMAIL"
    echo ""
    
    # Execute setup steps
    check_prerequisites
    setup_backend
    setup_secrets
    setup_monitoring
    update_terraform_config
    update_n8n_module
    initialize_terraform
    validate_configuration
    show_next_steps
}

# Handle command line arguments
case "${1:-}" in
    "--backend-only")
        check_prerequisites
        setup_backend
        ;;
    "--secrets-only")
        check_prerequisites
        setup_secrets
        ;;
    "--monitoring-only")
        check_prerequisites
        setup_monitoring
        ;;
    "--help")
        echo "Usage: $0 [--backend-only|--secrets-only|--monitoring-only|--help]"
        echo ""
        echo "Options:"
        echo "  --backend-only     Set up only Terraform remote backend"
        echo "  --secrets-only     Set up only AWS Secrets Manager"
        echo "  --monitoring-only  Set up only monitoring and alerting"
        echo "  --help            Show this help message"
        echo ""
        echo "Environment Variables:"
        echo "  PROJECT_NAME      Project name (default: n8n-multicloud)"
        echo "  ENVIRONMENT       Environment name (default: production)"
        echo "  AWS_REGION        AWS region (default: us-east-1)"
        echo "  ALERT_EMAIL       Email for alerts (default: admin@example.com)"
        ;;
    *)
        main
        ;;
esac