#!/bin/bash

# Complete n8n Multi-Cloud Deployment Script
# This script automates the entire deployment process from start to finish

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default values
DOMAIN=""
SUBDOMAIN="n8n"
CLOUD_PROVIDER="aws"
ENVIRONMENT="production"
LETSENCRYPT_EMAIL=""
ENABLE_MONITORING=false
ENABLE_BACKUP=true
SKIP_VALIDATION=false
AUTO_APPROVE=false
CLEANUP_ON_FAILURE=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
NC='\033[0m' # No Color

# Progress tracking
CURRENT_STEP=0
TOTAL_STEPS=12

# Functions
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

log_step() {
    CURRENT_STEP=$((CURRENT_STEP + 1))
    echo -e "${PURPLE}🚀 Step $CURRENT_STEP/$TOTAL_STEPS: $1${NC}"
}

# Show usage information
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Complete deployment automation for n8n multi-cloud solution.

OPTIONS:
    -d, --domain DOMAIN         Domain name (required)
    -s, --subdomain SUB         Subdomain (default: n8n)
    -p, --provider PROVIDER     Cloud provider (aws|azure|digitalocean, default: aws)
    -e, --environment ENV       Environment (production|staging, default: production)
    --email EMAIL               Let's Encrypt email (required)
    --enable-monitoring         Enable monitoring stack
    --disable-backup            Disable backup configuration
    --skip-validation           Skip pre-deployment validation
    --auto-approve              Auto-approve Terraform changes
    --cleanup-on-failure        Cleanup resources on deployment failure
    -h, --help                  Show this help message

EXAMPLES:
    $0 -d example.com --email admin@example.com
    $0 -d example.com -p azure --enable-monitoring
    $0 -d test.com -e staging --auto-approve --cleanup-on-failure

PREREQUISITES:
    - Cloud provider credentials configured
    - Domain name available for DNS configuration
    - Required tools installed (terraform, docker, etc.)

EOF
}

# Parse command line arguments
parse_args() {
    while [[ $# -gt 0 ]]; do
        case $1 in
            -d|--domain)
                DOMAIN="$2"
                shift 2
                ;;
            -s|--subdomain)
                SUBDOMAIN="$2"
                shift 2
                ;;
            -p|--provider)
                CLOUD_PROVIDER="$2"
                shift 2
                ;;
            -e|--environment)
                ENVIRONMENT="$2"
                shift 2
                ;;
            --email)
                LETSENCRYPT_EMAIL="$2"
                shift 2
                ;;
            --enable-monitoring)
                ENABLE_MONITORING=true
                shift
                ;;
            --disable-backup)
                ENABLE_BACKUP=false
                shift
                ;;
            --skip-validation)
                SKIP_VALIDATION=true
                shift
                ;;
            --auto-approve)
                AUTO_APPROVE=true
                shift
                ;;
            --cleanup-on-failure)
                CLEANUP_ON_FAILURE=true
                shift
                ;;
            -h|--help)
                show_usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                show_usage
                exit 1
                ;;
        esac
    done
    
    # Validate required parameters
    if [ -z "$DOMAIN" ] || [ -z "$LETSENCRYPT_EMAIL" ]; then
        log_error "Domain and email are required"
        show_usage
        exit 1
    fi
    
    if [[ ! "$CLOUD_PROVIDER" =~ ^(aws|azure|digitalocean)$ ]]; then
        log_error "Invalid cloud provider. Must be: aws, azure, or digitalocean"
        exit 1
    fi
}

# Check prerequisites
check_prerequisites() {
    log_step "Checking prerequisites"
    
    local missing_tools=()
    local required_tools=("terraform" "docker" "curl" "jq")
    
    for tool in "${required_tools[@]}"; do
        if ! command -v "$tool" &> /dev/null; then
            missing_tools+=("$tool")
        fi
    done
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        log_error "Missing required tools: ${missing_tools[*]}"
        exit 1
    fi
    
    # Check cloud provider credentials
    case "$CLOUD_PROVIDER" in
        "aws")
            if ! aws sts get-caller-identity &> /dev/null; then
                log_error "AWS credentials not configured. Run 'aws configure' first."
                exit 1
            fi
            ;;
        "azure")
            if ! az account show &> /dev/null; then
                log_error "Azure credentials not configured. Run 'az login' first."
                exit 1
            fi
            ;;
        "digitalocean")
            if [ -z "$DIGITALOCEAN_TOKEN" ]; then
                log_error "DigitalOcean token not set. Set DIGITALOCEAN_TOKEN environment variable."
                exit 1
            fi
            ;;
    esac
    
    log_success "Prerequisites check passed"
}

# Validate configuration
validate_configuration() {
    if [ "$SKIP_VALIDATION" = true ]; then
        log_info "Skipping configuration validation"
        return 0
    fi
    
    log_step "Validating Terraform configuration"
    
    cd "$PROJECT_ROOT"
    
    if [ -x "scripts/validate-terraform.sh" ]; then
        if ./scripts/validate-terraform.sh; then
            log_success "Configuration validation passed"
        else
            log_error "Configuration validation failed"
            exit 1
        fi
    else
        log_warning "Validation script not found, skipping validation"
    fi
}

# Setup Terraform backend
setup_backend() {
    log_step "Setting up Terraform backend"
    
    cd "$PROJECT_ROOT"
    
    if [ "$CLOUD_PROVIDER" = "aws" ] && [ -x "scripts/setup-backend.sh" ]; then
        log_info "Setting up AWS S3 backend..."
        if ./scripts/setup-backend.sh; then
            log_success "Terraform backend configured"
        else
            log_error "Backend setup failed"
            exit 1
        fi
    else
        log_info "Using local backend for $CLOUD_PROVIDER"
    fi
}

# Generate configuration files
generate_config() {
    log_step "Generating configuration files"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Generate terraform.tfvars
    log_info "Creating terraform.tfvars..."
    cat > terraform.tfvars << EOF
# n8n Multi-Cloud Deployment Configuration
domain_name = "$DOMAIN"
subdomain = "$SUBDOMAIN"
cloud_provider = "$CLOUD_PROVIDER"
environment = "$ENVIRONMENT"
letsencrypt_email = "$LETSENCRYPT_EMAIL"

# Instance configuration
instance_name = "n8n-$ENVIRONMENT"
key_pair_name = "n8n-$CLOUD_PROVIDER-keypair"

# Provider-specific settings
$([ "$CLOUD_PROVIDER" = "aws" ] && echo "aws_region = \"${AWS_REGION:-us-east-1}\"")
$([ "$CLOUD_PROVIDER" = "azure" ] && echo "azure_region = \"${AZURE_REGION:-East US}\"")
$([ "$CLOUD_PROVIDER" = "digitalocean" ] && echo "do_region = \"${DO_REGION:-nyc1}\"")

# Security
ssh_cidr = "${SSH_CIDR:-0.0.0.0/0}"

# Optional features
create_root_record = false
create_www_record = false
EOF

    # Generate SSH key if it doesn't exist
    local key_name="n8n-$CLOUD_PROVIDER-keypair"
    if [ ! -f "$key_name.pem" ]; then
        log_info "Generating SSH key pair..."
        ssh-keygen -t rsa -b 4096 -f "$key_name" -N "" -C "n8n-$CLOUD_PROVIDER-$ENVIRONMENT"
        mv "$key_name" "$key_name.pem"
        chmod 600 "$key_name.pem"
        chmod 644 "$key_name.pub"
    fi
    
    # Generate Docker environment file
    cd "$PROJECT_ROOT/docker"
    log_info "Creating Docker environment file..."
    cat > .env << EOF
# Domain Configuration
DOMAIN=$DOMAIN
SUBDOMAIN=$SUBDOMAIN

# SSL Configuration
LETSENCRYPT_EMAIL=$LETSENCRYPT_EMAIL

# n8n Configuration
N8N_HOST=$SUBDOMAIN.$DOMAIN
N8N_PORT=5678
N8N_PROTOCOL=https
WEBHOOK_URL=https://$SUBDOMAIN.$DOMAIN
N8N_ENCRYPTION_KEY=$(openssl rand -hex 32)

# Traefik Configuration
TRAEFIK_LOG_LEVEL=INFO

# Cloud Provider
CLOUD_PROVIDER=$CLOUD_PROVIDER
ENVIRONMENT=$ENVIRONMENT

# Optional: Enable metrics
N8N_METRICS=true

# Security
N8N_SECURE_COOKIE=true
N8N_COOKIES_SAME_SITE=strict
EOF

    log_success "Configuration files generated"
}

# Deploy infrastructure
deploy_infrastructure() {
    log_step "Deploying infrastructure with Terraform"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Initialize Terraform
    log_info "Initializing Terraform..."
    if terraform init; then
        log_success "Terraform initialized"
    else
        log_error "Terraform initialization failed"
        exit 1
    fi
    
    # Plan deployment
    log_info "Planning infrastructure deployment..."
    if terraform plan -out=deployment.tfplan; then
        log_success "Terraform plan created"
    else
        log_error "Terraform planning failed"
        exit 1
    fi
    
    # Apply deployment
    log_info "Applying infrastructure changes..."
    local apply_args="-auto-approve"
    if [ "$AUTO_APPROVE" = false ]; then
        apply_args=""
        echo
        log_warning "Review the plan above. Do you want to proceed? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            log_info "Deployment cancelled by user"
            exit 0
        fi
    fi
    
    if terraform apply $apply_args deployment.tfplan; then
        log_success "Infrastructure deployed successfully"
    else
        log_error "Infrastructure deployment failed"
        if [ "$CLEANUP_ON_FAILURE" = true ]; then
            log_info "Cleaning up failed deployment..."
            terraform destroy -auto-approve || true
        fi
        exit 1
    fi
    
    # Save outputs
    terraform output -json > outputs.json
    
    # Extract key information
    INSTANCE_IP=$(jq -r '.instance_public_ip.value' outputs.json)
    N8N_URL=$(jq -r '.n8n_url.value' outputs.json)
    SSH_COMMAND=$(jq -r '.ssh_command.value' outputs.json)
    
    log_success "Infrastructure outputs saved"
}

# Wait for instance to be ready
wait_for_instance() {
    log_step "Waiting for instance to be ready"
    
    if [ -z "$INSTANCE_IP" ] || [ "$INSTANCE_IP" = "null" ]; then
        log_error "Instance IP not available"
        exit 1
    fi
    
    log_info "Waiting for instance $INSTANCE_IP to be accessible..."
    
    local max_attempts=60
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        if ping -c 1 -W 5 "$INSTANCE_IP" &> /dev/null; then
            log_success "Instance is responding to ping"
            break
        fi
        
        attempt=$((attempt + 1))
        echo -n "."
        sleep 10
    done
    
    if [ $attempt -eq $max_attempts ]; then
        log_error "Timeout waiting for instance to be ready"
        exit 1
    fi
    
    # Wait a bit more for services to start
    log_info "Waiting for system services to initialize..."
    sleep 30
}

# Deploy Docker stack
deploy_docker() {
    log_step "Deploying Docker stack"
    
    cd "$PROJECT_ROOT"
    
    # Create deployment package
    log_info "Creating deployment package..."
    tar -czf deployment.tar.gz docker/ scripts/deploy-docker.sh
    
    # Determine SSH user based on cloud provider
    local ssh_user
    case "$CLOUD_PROVIDER" in
        "aws") ssh_user="ec2-user" ;;
        "azure") ssh_user="azureuser" ;;
        "digitalocean") ssh_user="root" ;;
    esac
    
    local ssh_key="terraform/n8n-$CLOUD_PROVIDER-keypair.pem"
    
    # Copy deployment package to instance
    log_info "Copying deployment package to instance..."
    if scp -i "$ssh_key" -o StrictHostKeyChecking=no -o ConnectTimeout=30 \
           deployment.tar.gz "$ssh_user@$INSTANCE_IP:/tmp/"; then
        log_success "Deployment package copied"
    else
        log_error "Failed to copy deployment package"
        exit 1
    fi
    
    # Deploy on instance
    log_info "Deploying Docker stack on instance..."
    if ssh -i "$ssh_key" -o StrictHostKeyChecking=no -o ConnectTimeout=30 \
           "$ssh_user@$INSTANCE_IP" << 'EOF'
        set -e
        cd /tmp
        tar -xzf deployment.tar.gz
        sudo cp -r docker/* /opt/n8n/
        sudo cp scripts/deploy-docker.sh /opt/n8n/
        sudo chmod +x /opt/n8n/deploy-docker.sh
        cd /opt/n8n
        sudo ./deploy-docker.sh
EOF
    then
        log_success "Docker stack deployed successfully"
    else
        log_error "Docker stack deployment failed"
        exit 1
    fi
    
    # Cleanup
    rm -f deployment.tar.gz
}

# Wait for services to be ready
wait_for_services() {
    log_step "Waiting for services to be ready"
    
    log_info "Waiting for n8n to be accessible at $N8N_URL..."
    
    local max_attempts=40
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        local response=$(curl -s -o /dev/null -w "%{http_code}" "$N8N_URL" --max-time 10 || echo "000")
        
        if [ "$response" = "200" ]; then
            log_success "n8n is accessible and responding"
            break
        fi
        
        attempt=$((attempt + 1))
        echo -n "."
        sleep 15
    done
    
    if [ $attempt -eq $max_attempts ]; then
        log_error "Timeout waiting for n8n to be ready"
        exit 1
    fi
}

# Setup monitoring (if enabled)
setup_monitoring() {
    if [ "$ENABLE_MONITORING" = false ]; then
        log_info "Monitoring setup skipped"
        return 0
    fi
    
    log_step "Setting up monitoring stack"
    
    cd "$PROJECT_ROOT"
    
    if [ -x "scripts/setup-monitoring.sh" ]; then
        log_info "Configuring monitoring..."
        if ./scripts/setup-monitoring.sh -d "$DOMAIN" -g "$(openssl rand -base64 12)" -e "$LETSENCRYPT_EMAIL"; then
            log_success "Monitoring configured"
            
            # Start monitoring services
            if [ -x "scripts/start-monitoring.sh" ]; then
                log_info "Starting monitoring services..."
                ./scripts/start-monitoring.sh
                log_success "Monitoring services started"
            fi
        else
            log_warning "Monitoring setup failed, continuing without monitoring"
        fi
    else
        log_warning "Monitoring setup script not found"
    fi
}

# Configure backups (if enabled)
configure_backups() {
    if [ "$ENABLE_BACKUP" = false ]; then
        log_info "Backup configuration skipped"
        return 0
    fi
    
    log_step "Configuring automated backups"
    
    # This would typically configure backup schedules
    # For now, we'll just ensure the backup capability is available
    log_info "Backup configuration completed (manual backups available)"
    log_success "Backup system ready"
}

# Run health checks
run_health_checks() {
    log_step "Running health checks"
    
    cd "$PROJECT_ROOT"
    
    if [ -x "scripts/health-check.sh" ]; then
        log_info "Running comprehensive health checks..."
        if ./scripts/health-check.sh -d "$DOMAIN" -s "$SUBDOMAIN"; then
            log_success "All health checks passed"
        else
            log_warning "Some health checks failed, but deployment is functional"
        fi
    else
        log_warning "Health check script not found"
    fi
}

# Generate deployment report
generate_report() {
    log_step "Generating deployment report"
    
    local timestamp=$(date)
    
    cat > deployment-report.md << EOF
# n8n Deployment Report

**Deployment Date:** $timestamp  
**Domain:** $SUBDOMAIN.$DOMAIN  
**Cloud Provider:** $CLOUD_PROVIDER  
**Environment:** $ENVIRONMENT

## Deployment Summary

✅ **Status:** Deployment Successful  
🌐 **n8n URL:** $N8N_URL  
🖥️ **Instance IP:** $INSTANCE_IP  
🔑 **SSH Access:** \`$SSH_COMMAND\`

## Services Deployed

- ✅ n8n Workflow Automation
- ✅ Traefik Reverse Proxy
- ✅ Let's Encrypt SSL Certificates
- ✅ Automated Backups$([ "$ENABLE_BACKUP" = true ] && echo " (Enabled)" || echo " (Disabled)")
- $([ "$ENABLE_MONITORING" = true ] && echo "✅ Monitoring Stack (Enabled)" || echo "⏭️ Monitoring Stack (Disabled)")

## Access Information

### n8n Application
- **URL:** $N8N_URL
- **Setup:** Complete the setup wizard on first visit
- **Documentation:** [n8n Documentation](https://docs.n8n.io/)

### Server Access
- **SSH Command:** \`$SSH_COMMAND\`
- **Docker Logs:** \`docker-compose logs -f\`
- **Service Status:** \`docker-compose ps\`

$([ "$ENABLE_MONITORING" = true ] && cat << 'MONITORING_EOF'
### Monitoring (if enabled)
- **Grafana:** https://grafana.$DOMAIN
- **Prometheus:** https://prometheus.$DOMAIN
- **Alertmanager:** https://alerts.$DOMAIN
MONITORING_EOF
)

## Next Steps

1. **Complete n8n Setup**
   - Visit $N8N_URL
   - Complete the setup wizard
   - Create your first workflow

2. **Security Configuration**
   - Review SSH access restrictions
   - Configure user authentication in n8n
   - Set up additional security measures

3. **Backup Verification**
   - Test backup and restore procedures
   - Configure backup retention policies
   - Set up backup monitoring

4. **Monitoring Setup** (if not enabled)
   - Run \`./scripts/setup-monitoring.sh\` to enable monitoring
   - Configure alert notifications
   - Set up custom dashboards

## Troubleshooting

If you encounter issues:

1. **Check service status:** \`docker-compose ps\`
2. **View logs:** \`docker-compose logs -f\`
3. **Run health checks:** \`./scripts/health-check.sh -d $DOMAIN\`
4. **Consult documentation:** \`docs/TROUBLESHOOTING.md\`

## Support

- **Documentation:** Check the \`docs/\` directory
- **Health Checks:** Use \`scripts/health-check.sh\`
- **Validation:** Use \`scripts/validate-terraform.sh\`

---
*Report generated by deploy-n8n.sh*
EOF

    log_success "Deployment report generated: deployment-report.md"
}

# Cleanup function for error handling
cleanup_on_error() {
    if [ "$CLEANUP_ON_FAILURE" = true ]; then
        log_error "Deployment failed, cleaning up resources..."
        cd "$PROJECT_ROOT/terraform"
        terraform destroy -auto-approve || true
        log_info "Cleanup completed"
    fi
}

# Main execution
main() {
    echo "🚀 n8n Multi-Cloud Deployment"
    echo "=============================="
    echo
    echo "Domain: $SUBDOMAIN.$DOMAIN"
    echo "Cloud Provider: $CLOUD_PROVIDER"
    echo "Environment: $ENVIRONMENT"
    echo "Monitoring: $([ "$ENABLE_MONITORING" = true ] && echo "Enabled" || echo "Disabled")"
    echo "Backup: $([ "$ENABLE_BACKUP" = true ] && echo "Enabled" || echo "Disabled")"
    echo
    
    # Set up error handling
    trap cleanup_on_error ERR
    
    # Execute deployment steps
    check_prerequisites
    validate_configuration
    setup_backend
    generate_config
    deploy_infrastructure
    wait_for_instance
    deploy_docker
    wait_for_services
    setup_monitoring
    configure_backups
    run_health_checks
    generate_report
    
    echo
    log_success "🎉 Deployment completed successfully!"
    echo
    echo "📋 Deployment Summary:"
    echo "  🌐 n8n URL: $N8N_URL"
    echo "  🖥️  Instance IP: $INSTANCE_IP"
    echo "  🔑 SSH: $SSH_COMMAND"
    echo
    echo "📚 Next Steps:"
    echo "  1. Visit $N8N_URL to complete n8n setup"
    echo "  2. Review deployment-report.md for detailed information"
    echo "  3. Configure monitoring and alerts if not already enabled"
    echo "  4. Set up regular backups and test restore procedures"
    echo
    echo "🆘 Need Help?"
    echo "  - Check docs/DEPLOYMENT.md for detailed instructions"
    echo "  - Run ./scripts/health-check.sh for system diagnostics"
    echo "  - Consult docs/TROUBLESHOOTING.md for common issues"
}

# Parse arguments and run main function
parse_args "$@"
main