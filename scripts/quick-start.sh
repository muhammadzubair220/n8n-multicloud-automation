#!/bin/bash

# Quick Start Script for n8n Multi-Cloud Deployment
# This script provides an interactive setup experience for new users

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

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
    echo -e "${PURPLE}🚀 $1${NC}"
}

log_highlight() {
    echo -e "${CYAN}💡 $1${NC}"
}

# Show welcome message
show_welcome() {
    clear
    cat << 'EOF'
    ███╗   ██╗ █████╗ ███╗   ██╗    
    ████╗  ██║██╔══██╗████╗  ██║    
    ██╔██╗ ██║╚█████╔╝██╔██╗ ██║    
    ██║╚██╗██║██╔══██╗██║╚██╗██║    
    ██║ ╚████║╚█████╔╝██║ ╚████║    
    ╚═╝  ╚═══╝ ╚════╝ ╚═╝  ╚═══╝    
                                    
    Multi-Cloud Automation Platform
    ================================
EOF
    
    echo -e "${CYAN}"
    echo "Welcome to the n8n Multi-Cloud Quick Start!"
    echo "This interactive setup will guide you through deploying"
    echo "n8n workflow automation on your preferred cloud provider."
    echo -e "${NC}"
    echo
}

# Check prerequisites
check_prerequisites() {
    log_step "Checking Prerequisites"
    echo
    
    local missing_tools=()
    local required_tools=("terraform" "docker" "curl" "jq" "git")
    
    for tool in "${required_tools[@]}"; do
        if command -v "$tool" &> /dev/null; then
            log_success "$tool is installed"
        else
            log_error "$tool is not installed"
            missing_tools+=("$tool")
        fi
    done
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        echo
        log_error "Missing required tools: ${missing_tools[*]}"
        echo
        log_highlight "Please install the missing tools and run this script again."
        echo
        echo "Installation guides:"
        echo "  Terraform: https://learn.hashicorp.com/tutorials/terraform/install-cli"
        echo "  Docker: https://docs.docker.com/get-docker/"
        echo "  jq: https://stedolan.github.io/jq/download/"
        echo
        exit 1
    fi
    
    echo
    log_success "All prerequisites are satisfied!"
    echo
}

# Get user input
get_user_input() {
    log_step "Configuration Setup"
    echo
    
    # Domain name
    while true; do
        echo -n "🌐 Enter your domain name (e.g., example.com): "
        read -r DOMAIN
        if [[ "$DOMAIN" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{1,61}[a-zA-Z0-9]\.[a-zA-Z]{2,}$ ]]; then
            break
        else
            log_error "Invalid domain format. Please enter a valid domain name."
        fi
    done
    
    # Subdomain
    echo -n "📝 Enter subdomain for n8n (default: n8n): "
    read -r SUBDOMAIN
    SUBDOMAIN=${SUBDOMAIN:-n8n}
    
    # Email for Let's Encrypt
    while true; do
        echo -n "📧 Enter email for SSL certificates: "
        read -r EMAIL
        if [[ "$EMAIL" =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]]; then
            break
        else
            log_error "Invalid email format. Please enter a valid email address."
        fi
    done
    
    # Cloud provider selection
    echo
    log_highlight "Select your cloud provider:"
    echo "1) AWS (Amazon Web Services) - Free Tier available"
    echo "2) Azure (Microsoft Azure) - Pay-as-you-go"
    echo "3) DigitalOcean - Simple pricing (~\$6/month)"
    echo
    while true; do
        echo -n "Enter your choice (1-3): "
        read -r choice
        case $choice in
            1) CLOUD_PROVIDER="aws"; break ;;
            2) CLOUD_PROVIDER="azure"; break ;;
            3) CLOUD_PROVIDER="digitalocean"; break ;;
            *) log_error "Invalid choice. Please enter 1, 2, or 3." ;;
        esac
    done
    
    # Environment
    echo
    echo -n "🏷️  Environment name (default: production): "
    read -r ENVIRONMENT
    ENVIRONMENT=${ENVIRONMENT:-production}
    
    # Optional features
    echo
    log_highlight "Optional features:"
    echo -n "📊 Enable monitoring stack? (y/N): "
    read -r enable_monitoring
    ENABLE_MONITORING=false
    [[ "$enable_monitoring" =~ ^[Yy]$ ]] && ENABLE_MONITORING=true
    
    echo -n "🔄 Enable automated backups? (Y/n): "
    read -r enable_backup
    ENABLE_BACKUP=true
    [[ "$enable_backup" =~ ^[Nn]$ ]] && ENABLE_BACKUP=false
    
    echo
}

# Verify cloud credentials
verify_credentials() {
    log_step "Verifying Cloud Provider Credentials"
    echo
    
    case "$CLOUD_PROVIDER" in
        "aws")
            log_info "Checking AWS credentials..."
            if aws sts get-caller-identity &> /dev/null; then
                local account_id=$(aws sts get-caller-identity --query Account --output text)
                local region=$(aws configure get region || echo "us-east-1")
                log_success "AWS credentials verified (Account: $account_id, Region: $region)"
            else
                log_error "AWS credentials not configured"
                echo
                log_highlight "Please configure AWS credentials:"
                echo "  1. Run: aws configure"
                echo "  2. Enter your AWS Access Key ID and Secret Access Key"
                echo "  3. Set default region (e.g., us-east-1)"
                echo
                exit 1
            fi
            ;;
        "azure")
            log_info "Checking Azure credentials..."
            if az account show &> /dev/null; then
                local subscription=$(az account show --query name --output tsv)
                log_success "Azure credentials verified (Subscription: $subscription)"
            else
                log_error "Azure credentials not configured"
                echo
                log_highlight "Please configure Azure credentials:"
                echo "  1. Run: az login"
                echo "  2. Follow the browser authentication process"
                echo
                exit 1
            fi
            ;;
        "digitalocean")
            log_info "Checking DigitalOcean credentials..."
            if [ -n "$DIGITALOCEAN_TOKEN" ]; then
                if curl -s -H "Authorization: Bearer $DIGITALOCEAN_TOKEN" \
                   "https://api.digitalocean.com/v2/account" | jq -e '.account' &> /dev/null; then
                    local email=$(curl -s -H "Authorization: Bearer $DIGITALOCEAN_TOKEN" \
                                 "https://api.digitalocean.com/v2/account" | jq -r '.account.email')
                    log_success "DigitalOcean credentials verified (Account: $email)"
                else
                    log_error "Invalid DigitalOcean token"
                    exit 1
                fi
            else
                log_error "DigitalOcean token not set"
                echo
                log_highlight "Please set your DigitalOcean API token:"
                echo "  1. Go to: https://cloud.digitalocean.com/account/api/tokens"
                echo "  2. Generate a new token"
                echo "  3. Export it: export DIGITALOCEAN_TOKEN=your_token_here"
                echo
                exit 1
            fi
            ;;
    esac
    
    echo
}

# Show configuration summary
show_summary() {
    log_step "Configuration Summary"
    echo
    
    cat << EOF
📋 Deployment Configuration:
   Domain: $SUBDOMAIN.$DOMAIN
   Cloud Provider: $CLOUD_PROVIDER
   Environment: $ENVIRONMENT
   SSL Email: $EMAIL
   Monitoring: $([ "$ENABLE_MONITORING" = true ] && echo "Enabled" || echo "Disabled")
   Backups: $([ "$ENABLE_BACKUP" = true ] && echo "Enabled" || echo "Disabled")

🌐 After deployment, n8n will be available at:
   https://$SUBDOMAIN.$DOMAIN

💰 Estimated monthly cost:
EOF

    case "$CLOUD_PROVIDER" in
        "aws")
            echo "   AWS: ~\$8-15/month (Free Tier eligible for 12 months)"
            ;;
        "azure")
            echo "   Azure: ~\$15-25/month"
            ;;
        "digitalocean")
            echo "   DigitalOcean: ~\$6-12/month"
            ;;
    esac
    
    echo
    log_warning "This will create real cloud resources that may incur costs."
    echo -n "Do you want to proceed with the deployment? (y/N): "
    read -r confirm
    
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        log_info "Deployment cancelled by user"
        exit 0
    fi
    
    echo
}

# Run deployment
run_deployment() {
    log_step "Starting Deployment"
    echo
    
    local deploy_args=(
        "-d" "$DOMAIN"
        "-s" "$SUBDOMAIN"
        "-p" "$CLOUD_PROVIDER"
        "-e" "$ENVIRONMENT"
        "--email" "$EMAIL"
        "--auto-approve"
    )
    
    if [ "$ENABLE_MONITORING" = true ]; then
        deploy_args+=("--enable-monitoring")
    fi
    
    if [ "$ENABLE_BACKUP" = false ]; then
        deploy_args+=("--disable-backup")
    fi
    
    log_info "Running deployment with the following command:"
    echo "./scripts/deploy-n8n.sh ${deploy_args[*]}"
    echo
    
    if [ -x "$SCRIPT_DIR/deploy-n8n.sh" ]; then
        "$SCRIPT_DIR/deploy-n8n.sh" "${deploy_args[@]}"
    else
        log_error "Deployment script not found or not executable"
        exit 1
    fi
}

# Show next steps
show_next_steps() {
    echo
    log_step "🎉 Deployment Complete!"
    echo
    
    cat << EOF
🚀 Your n8n instance is now ready!

📱 Quick Actions:
   • Visit: https://$SUBDOMAIN.$DOMAIN
   • Complete the n8n setup wizard
   • Create your first workflow

🛠️  Management Commands:
   • Check status: ./scripts/manage-n8n.sh status -d $DOMAIN
   • View logs: ./scripts/manage-n8n.sh logs -d $DOMAIN
   • Create backup: ./scripts/manage-n8n.sh backup -d $DOMAIN
   • Health check: ./scripts/health-check.sh -d $DOMAIN

📚 Documentation:
   • Deployment Guide: docs/DEPLOYMENT.md
   • Troubleshooting: docs/TROUBLESHOOTING.md
   • Security Guide: docs/SECURITY.md

$([ "$ENABLE_MONITORING" = true ] && cat << 'MONITORING_EOF'
📊 Monitoring (enabled):
   • Grafana: https://grafana.$DOMAIN
   • Prometheus: https://prometheus.$DOMAIN
   • Alerts: https://alerts.$DOMAIN
MONITORING_EOF
)

🆘 Need Help?
   • Check the troubleshooting guide
   • Run health checks for diagnostics
   • Review the deployment report

Happy automating with n8n! 🤖
EOF
    
    echo
}

# Handle errors
handle_error() {
    echo
    log_error "Deployment failed!"
    echo
    log_highlight "Troubleshooting steps:"
    echo "1. Check the error messages above"
    echo "2. Verify your cloud provider credentials"
    echo "3. Ensure your domain is properly configured"
    echo "4. Check the troubleshooting guide: docs/TROUBLESHOOTING.md"
    echo "5. Run validation: ./scripts/validate-terraform.sh"
    echo
    echo "For detailed logs, check the deployment output above."
    exit 1
}

# Main execution
main() {
    # Set up error handling
    trap handle_error ERR
    
    show_welcome
    
    echo "Press Enter to start the interactive setup..."
    read -r
    
    check_prerequisites
    get_user_input
    verify_credentials
    show_summary
    run_deployment
    show_next_steps
}

# Run main function
main