#!/bin/bash

# n8n Management Script
# This script provides common management operations for deployed n8n instances

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default values
DOMAIN=""
CLOUD_PROVIDER="aws"
ACTION=""
BACKUP_TYPE="full"
FORCE=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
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

log_action() {
    echo -e "${PURPLE}🔧 $1${NC}"
}

# Show usage information
show_usage() {
    cat << EOF
Usage: $0 ACTION [OPTIONS]

Management script for deployed n8n instances.

ACTIONS:
    status              Show deployment status
    logs                View application logs
    restart             Restart services
    update              Update containers
    backup              Create backup
    restore             Restore from backup
    scale               Scale services
    ssl-renew           Renew SSL certificates
    cleanup             Clean up resources
    destroy             Destroy deployment

OPTIONS:
    -d, --domain DOMAIN     Domain name (required for most actions)
    -p, --provider PROVIDER Cloud provider (aws|azure|digitalocean)
    --backup-type TYPE      Backup type (full|data|config, default: full)
    --force                 Force action without confirmation
    -h, --help              Show this help message

EXAMPLES:
    $0 status -d example.com
    $0 logs -d example.com
    $0 backup -d example.com --backup-type data
    $0 restart -d example.com --force
    $0 update -d example.com -p aws

EOF
}

# Parse command line arguments
parse_args() {
    if [ $# -eq 0 ]; then
        show_usage
        exit 1
    fi
    
    ACTION="$1"
    shift
    
    while [[ $# -gt 0 ]]; do
        case $1 in
            -d|--domain)
                DOMAIN="$2"
                shift 2
                ;;
            -p|--provider)
                CLOUD_PROVIDER="$2"
                shift 2
                ;;
            --backup-type)
                BACKUP_TYPE="$2"
                shift 2
                ;;
            --force)
                FORCE=true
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
}

# Get instance information
get_instance_info() {
    cd "$PROJECT_ROOT/terraform"
    
    if [ ! -f "outputs.json" ]; then
        log_info "Refreshing Terraform outputs..."
        terraform output -json > outputs.json 2>/dev/null || {
            log_error "Could not get Terraform outputs. Is the infrastructure deployed?"
            exit 1
        }
    fi
    
    INSTANCE_IP=$(jq -r '.instance_public_ip.value' outputs.json 2>/dev/null || echo "")
    N8N_URL=$(jq -r '.n8n_url.value' outputs.json 2>/dev/null || echo "")
    SSH_COMMAND=$(jq -r '.ssh_command.value' outputs.json 2>/dev/null || echo "")
    
    if [ -z "$INSTANCE_IP" ] || [ "$INSTANCE_IP" = "null" ]; then
        log_error "Could not determine instance IP. Is the infrastructure deployed?"
        exit 1
    fi
}

# Get SSH connection details
get_ssh_details() {
    local ssh_user
    case "$CLOUD_PROVIDER" in
        "aws") ssh_user="ec2-user" ;;
        "azure") ssh_user="azureuser" ;;
        "digitalocean") ssh_user="root" ;;
        *) 
            log_error "Unknown cloud provider: $CLOUD_PROVIDER"
            exit 1
            ;;
    esac
    
    local ssh_key="$PROJECT_ROOT/terraform/n8n-$CLOUD_PROVIDER-keypair.pem"
    if [ ! -f "$ssh_key" ]; then
        log_error "SSH key not found: $ssh_key"
        exit 1
    fi
    
    SSH_USER="$ssh_user"
    SSH_KEY="$ssh_key"
}

# Execute SSH command
ssh_exec() {
    local command="$1"
    ssh -i "$SSH_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=30 \
        "$SSH_USER@$INSTANCE_IP" "$command"
}

# Show deployment status
show_status() {
    log_action "Checking deployment status"
    
    get_instance_info
    get_ssh_details
    
    echo
    echo "📊 Deployment Information"
    echo "========================="
    echo "Domain: $DOMAIN"
    echo "n8n URL: $N8N_URL"
    echo "Instance IP: $INSTANCE_IP"
    echo "Cloud Provider: $CLOUD_PROVIDER"
    echo "SSH Command: $SSH_COMMAND"
    echo
    
    # Check if instance is reachable
    log_info "Checking instance connectivity..."
    if ping -c 1 -W 5 "$INSTANCE_IP" &> /dev/null; then
        log_success "Instance is reachable"
    else
        log_error "Instance is not reachable"
        return 1
    fi
    
    # Check Docker services
    log_info "Checking Docker services..."
    local services_output
    if services_output=$(ssh_exec "cd /opt/n8n && docker-compose ps" 2>/dev/null); then
        echo "$services_output"
        
        # Check if n8n is running
        if echo "$services_output" | grep -q "n8n.*Up"; then
            log_success "n8n container is running"
        else
            log_warning "n8n container is not running"
        fi
        
        # Check if Traefik is running
        if echo "$services_output" | grep -q "traefik.*Up"; then
            log_success "Traefik container is running"
        else
            log_warning "Traefik container is not running"
        fi
    else
        log_error "Could not check Docker services"
        return 1
    fi
    
    # Check n8n accessibility
    log_info "Checking n8n accessibility..."
    local response=$(curl -s -o /dev/null -w "%{http_code}" "$N8N_URL" --max-time 10 || echo "000")
    if [ "$response" = "200" ]; then
        log_success "n8n is accessible at $N8N_URL"
    else
        log_warning "n8n is not accessible (HTTP $response)"
    fi
    
    # Check SSL certificate
    log_info "Checking SSL certificate..."
    if echo | openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -dates &> /dev/null; then
        local expiry=$(echo | openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -enddate | cut -d= -f2)
        log_success "SSL certificate is valid (expires: $expiry)"
    else
        log_warning "SSL certificate check failed"
    fi
}

# View application logs
view_logs() {
    log_action "Viewing application logs"
    
    get_instance_info
    get_ssh_details
    
    echo "📋 Recent logs from n8n deployment:"
    echo "===================================="
    
    # Show recent logs
    ssh_exec "cd /opt/n8n && docker-compose logs --tail=50"
    
    echo
    log_info "To follow logs in real-time, use:"
    echo "  $SSH_COMMAND"
    echo "  cd /opt/n8n && docker-compose logs -f"
}

# Restart services
restart_services() {
    log_action "Restarting services"
    
    if [ "$FORCE" = false ]; then
        log_warning "This will restart all n8n services. Continue? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            log_info "Restart cancelled"
            return 0
        fi
    fi
    
    get_instance_info
    get_ssh_details
    
    log_info "Restarting Docker services..."
    if ssh_exec "cd /opt/n8n && docker-compose restart"; then
        log_success "Services restarted successfully"
        
        # Wait for services to be ready
        log_info "Waiting for services to be ready..."
        sleep 30
        
        local response=$(curl -s -o /dev/null -w "%{http_code}" "$N8N_URL" --max-time 30 || echo "000")
        if [ "$response" = "200" ]; then
            log_success "n8n is accessible after restart"
        else
            log_warning "n8n may still be starting up (HTTP $response)"
        fi
    else
        log_error "Failed to restart services"
        return 1
    fi
}

# Update containers
update_containers() {
    log_action "Updating containers"
    
    if [ "$FORCE" = false ]; then
        log_warning "This will update all container images. Continue? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            log_info "Update cancelled"
            return 0
        fi
    fi
    
    get_instance_info
    get_ssh_details
    
    log_info "Pulling latest container images..."
    if ssh_exec "cd /opt/n8n && docker-compose pull"; then
        log_success "Container images updated"
        
        log_info "Restarting services with new images..."
        if ssh_exec "cd /opt/n8n && docker-compose up -d"; then
            log_success "Services updated and restarted"
            
            # Clean up old images
            log_info "Cleaning up old images..."
            ssh_exec "docker image prune -f" || true
        else
            log_error "Failed to restart services with new images"
            return 1
        fi
    else
        log_error "Failed to pull container images"
        return 1
    fi
}

# Create backup
create_backup() {
    log_action "Creating backup (type: $BACKUP_TYPE)"
    
    get_instance_info
    get_ssh_details
    
    local timestamp=$(date +%Y%m%d_%H%M%S)
    local backup_name="n8n_backup_${timestamp}_${BACKUP_TYPE}"
    
    log_info "Creating $BACKUP_TYPE backup: $backup_name"
    
    local backup_command
    case "$BACKUP_TYPE" in
        "full")
            backup_command="sudo tar -czf /opt/n8n/backups/${backup_name}.tar.gz -C /opt/n8n --exclude=backups --exclude=letsencrypt/acme.json ."
            ;;
        "data")
            backup_command="sudo tar -czf /opt/n8n/backups/${backup_name}.tar.gz -C /opt/n8n data/"
            ;;
        "config")
            backup_command="sudo tar -czf /opt/n8n/backups/${backup_name}.tar.gz -C /opt/n8n docker-compose.yml traefik/ .env"
            ;;
        *)
            log_error "Invalid backup type: $BACKUP_TYPE"
            return 1
            ;;
    esac
    
    if ssh_exec "mkdir -p /opt/n8n/backups && $backup_command"; then
        log_success "Backup created: ${backup_name}.tar.gz"
        
        # Show backup size
        local backup_size=$(ssh_exec "du -h /opt/n8n/backups/${backup_name}.tar.gz | cut -f1")
        log_info "Backup size: $backup_size"
        
        # List recent backups
        log_info "Recent backups:"
        ssh_exec "ls -lht /opt/n8n/backups/ | head -5"
    else
        log_error "Backup creation failed"
        return 1
    fi
}

# Restore from backup
restore_backup() {
    log_action "Restoring from backup"
    
    get_instance_info
    get_ssh_details
    
    # List available backups
    log_info "Available backups:"
    local backups=$(ssh_exec "ls -lt /opt/n8n/backups/*.tar.gz 2>/dev/null | head -10" || echo "No backups found")
    echo "$backups"
    
    if [ "$backups" = "No backups found" ]; then
        log_error "No backups available for restore"
        return 1
    fi
    
    echo
    log_warning "Enter the backup filename to restore (without path):"
    read -r backup_file
    
    if [ -z "$backup_file" ]; then
        log_info "Restore cancelled"
        return 0
    fi
    
    if [ "$FORCE" = false ]; then
        log_warning "This will overwrite current data with backup: $backup_file. Continue? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            log_info "Restore cancelled"
            return 0
        fi
    fi
    
    log_info "Stopping services..."
    ssh_exec "cd /opt/n8n && docker-compose down"
    
    log_info "Restoring backup: $backup_file"
    if ssh_exec "cd /opt/n8n && sudo tar -xzf backups/$backup_file"; then
        log_success "Backup restored successfully"
        
        log_info "Starting services..."
        if ssh_exec "cd /opt/n8n && docker-compose up -d"; then
            log_success "Services started after restore"
        else
            log_error "Failed to start services after restore"
            return 1
        fi
    else
        log_error "Backup restore failed"
        return 1
    fi
}

# Scale services
scale_services() {
    log_action "Scaling services"
    
    get_instance_info
    get_ssh_details
    
    log_info "Current service status:"
    ssh_exec "cd /opt/n8n && docker-compose ps"
    
    echo
    log_info "Available scaling options:"
    echo "1. Scale n8n replicas (horizontal scaling)"
    echo "2. Update resource limits (vertical scaling)"
    echo "3. Enable/disable optional services"
    
    echo
    log_warning "Enter scaling option (1-3):"
    read -r option
    
    case "$option" in
        "1")
            log_info "Horizontal scaling requires load balancer setup (not implemented in basic deployment)"
            ;;
        "2")
            log_info "To update resource limits, modify docker-compose.yml and restart services"
            ;;
        "3")
            log_info "Optional services can be enabled using Docker Compose profiles"
            ssh_exec "cd /opt/n8n && docker-compose --profile monitoring up -d"
            ;;
        *)
            log_info "Invalid option"
            ;;
    esac
}

# Renew SSL certificates
renew_ssl() {
    log_action "Renewing SSL certificates"
    
    get_instance_info
    get_ssh_details
    
    log_info "Forcing SSL certificate renewal..."
    if ssh_exec "cd /opt/n8n && docker-compose restart traefik"; then
        log_success "Traefik restarted - certificate renewal will be attempted"
        
        # Wait for renewal
        log_info "Waiting for certificate renewal..."
        sleep 60
        
        # Check certificate
        local expiry=$(echo | openssl s_client -connect "${DOMAIN}:443" -servername "$DOMAIN" 2>/dev/null | openssl x509 -noout -enddate | cut -d= -f2 2>/dev/null || echo "Unknown")
        log_info "Certificate expiry: $expiry"
    else
        log_error "Failed to restart Traefik"
        return 1
    fi
}

# Clean up resources
cleanup_resources() {
    log_action "Cleaning up resources"
    
    if [ "$FORCE" = false ]; then
        log_warning "This will clean up unused Docker resources. Continue? (y/N)"
        read -r response
        if [[ ! "$response" =~ ^[Yy]$ ]]; then
            log_info "Cleanup cancelled"
            return 0
        fi
    fi
    
    get_instance_info
    get_ssh_details
    
    log_info "Cleaning up Docker resources..."
    ssh_exec "docker system prune -f"
    
    log_info "Cleaning up old backups (older than 30 days)..."
    ssh_exec "find /opt/n8n/backups -name '*.tar.gz' -mtime +30 -delete" || true
    
    log_success "Cleanup completed"
}

# Destroy deployment
destroy_deployment() {
    log_action "Destroying deployment"
    
    if [ "$FORCE" = false ]; then
        log_error "This will PERMANENTLY DESTROY the entire deployment!"
        log_warning "All data will be lost unless you have backups."
        echo
        log_warning "Type 'DESTROY' to confirm:"
        read -r confirmation
        if [ "$confirmation" != "DESTROY" ]; then
            log_info "Destruction cancelled"
            return 0
        fi
    fi
    
    cd "$PROJECT_ROOT/terraform"
    
    log_info "Destroying infrastructure..."
    if terraform destroy -auto-approve; then
        log_success "Infrastructure destroyed"
        
        # Clean up local files
        log_info "Cleaning up local files..."
        rm -f outputs.json terraform.tfstate terraform.tfstate.backup
        rm -f *.tfplan
        
        log_success "Deployment completely destroyed"
    else
        log_error "Failed to destroy infrastructure"
        return 1
    fi
}

# Main execution
main() {
    case "$ACTION" in
        "status")
            show_status
            ;;
        "logs")
            view_logs
            ;;
        "restart")
            restart_services
            ;;
        "update")
            update_containers
            ;;
        "backup")
            create_backup
            ;;
        "restore")
            restore_backup
            ;;
        "scale")
            scale_services
            ;;
        "ssl-renew")
            renew_ssl
            ;;
        "cleanup")
            cleanup_resources
            ;;
        "destroy")
            destroy_deployment
            ;;
        *)
            log_error "Unknown action: $ACTION"
            show_usage
            exit 1
            ;;
    esac
}

# Parse arguments and run main function
parse_args "$@"
main