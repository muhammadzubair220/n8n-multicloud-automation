#!/bin/bash

# Docker deployment script for n8n
# This script deploys the Docker Compose stack to the server

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
DOCKER_DIR="$PROJECT_ROOT/docker"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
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

# Check if running on server or local
check_environment() {
    if [ -f "/opt/n8n/.env" ]; then
        ENV_FILE="/opt/n8n/.env"
        DEPLOY_DIR="/opt/n8n"
        log_info "Detected server environment"
    elif [ -f "$DOCKER_DIR/.env" ]; then
        ENV_FILE="$DOCKER_DIR/.env"
        DEPLOY_DIR="$DOCKER_DIR"
        log_info "Detected local environment"
    else
        log_error "No .env file found. Please create one from .env.example"
        exit 1
    fi
}

# Validate environment file
validate_env() {
    log_info "Validating environment configuration..."
    
    # Required variables
    required_vars=("DOMAIN" "SUBDOMAIN" "LETSENCRYPT_EMAIL" "N8N_ENCRYPTION_KEY")
    
    for var in "${required_vars[@]}"; do
        if ! grep -q "^${var}=" "$ENV_FILE" || [ -z "$(grep "^${var}=" "$ENV_FILE" | cut -d'=' -f2)" ]; then
            log_error "Required variable $var is not set in $ENV_FILE"
            exit 1
        fi
    done
    
    log_success "Environment validation passed"
}

# Generate encryption key if not set
generate_encryption_key() {
    if ! grep -q "^N8N_ENCRYPTION_KEY=" "$ENV_FILE" || [ "$(grep "^N8N_ENCRYPTION_KEY=" "$ENV_FILE" | cut -d'=' -f2)" = "your-32-character-encryption-key-here" ]; then
        log_info "Generating n8n encryption key..."
        ENCRYPTION_KEY=$(openssl rand -hex 32)
        
        if [ -f "$ENV_FILE" ]; then
            sed -i "s/N8N_ENCRYPTION_KEY=.*/N8N_ENCRYPTION_KEY=$ENCRYPTION_KEY/" "$ENV_FILE"
        else
            echo "N8N_ENCRYPTION_KEY=$ENCRYPTION_KEY" >> "$ENV_FILE"
        fi
        
        log_success "Generated new encryption key"
    fi
}

# Copy Docker files to deployment directory
copy_docker_files() {
    if [ "$DEPLOY_DIR" != "$DOCKER_DIR" ]; then
        log_info "Copying Docker files to deployment directory..."
        
        # Create directories
        mkdir -p "$DEPLOY_DIR"
        mkdir -p "$DEPLOY_DIR/traefik"
        mkdir -p "$DEPLOY_DIR/letsencrypt"
        mkdir -p "$DEPLOY_DIR/backups"
        
        # Copy files
        cp "$DOCKER_DIR/docker-compose.yml" "$DEPLOY_DIR/"
        cp "$DOCKER_DIR/traefik/traefik.yml" "$DEPLOY_DIR/traefik/"
        cp "$DOCKER_DIR/traefik/dynamic.yml" "$DEPLOY_DIR/traefik/"
        
        # Set permissions
        chmod 600 "$DEPLOY_DIR/letsencrypt" 2>/dev/null || true
        
        log_success "Docker files copied"
    fi
}

# Check Docker installation
check_docker() {
    log_info "Checking Docker installation..."
    
    if ! command -v docker &> /dev/null; then
        log_error "Docker is not installed"
        exit 1
    fi
    
    if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
        log_error "Docker Compose is not installed"
        exit 1
    fi
    
    # Check if Docker daemon is running
    if ! docker info &> /dev/null; then
        log_error "Docker daemon is not running"
        exit 1
    fi
    
    log_success "Docker is ready"
}

# Create necessary directories and files
setup_directories() {
    log_info "Setting up directories and files..."
    
    # Create acme.json with correct permissions
    touch "$DEPLOY_DIR/letsencrypt/acme.json"
    chmod 600 "$DEPLOY_DIR/letsencrypt/acme.json"
    
    # Create backup directory
    mkdir -p "$DEPLOY_DIR/backups"
    
    log_success "Directories setup complete"
}

# Deploy Docker stack
deploy_stack() {
    log_info "Deploying Docker stack..."
    
    cd "$DEPLOY_DIR"
    
    # Pull latest images
    log_info "Pulling latest Docker images..."
    docker-compose pull
    
    # Stop existing containers
    log_info "Stopping existing containers..."
    docker-compose down --remove-orphans
    
    # Start new containers
    log_info "Starting containers..."
    docker-compose up -d
    
    log_success "Docker stack deployed"
}

# Wait for services to be ready
wait_for_services() {
    log_info "Waiting for services to be ready..."
    
    # Wait for Traefik
    log_info "Waiting for Traefik..."
    timeout=60
    while [ $timeout -gt 0 ]; do
        if docker-compose exec -T traefik traefik healthcheck &>/dev/null; then
            log_success "Traefik is ready"
            break
        fi
        sleep 2
        timeout=$((timeout - 2))
    done
    
    if [ $timeout -le 0 ]; then
        log_warning "Traefik health check timeout"
    fi
    
    # Wait for n8n
    log_info "Waiting for n8n..."
    timeout=120
    while [ $timeout -gt 0 ]; do
        if docker-compose exec -T n8n curl -f http://localhost:5678/healthz &>/dev/null; then
            log_success "n8n is ready"
            break
        fi
        sleep 5
        timeout=$((timeout - 5))
    done
    
    if [ $timeout -le 0 ]; then
        log_warning "n8n health check timeout"
    fi
}

# Show deployment status
show_status() {
    log_info "Deployment Status:"
    echo
    
    # Show container status
    docker-compose ps
    echo
    
    # Show URLs
    DOMAIN=$(grep "^DOMAIN=" "$ENV_FILE" | cut -d'=' -f2)
    SUBDOMAIN=$(grep "^SUBDOMAIN=" "$ENV_FILE" | cut -d'=' -f2)
    
    echo "🌐 n8n URL: https://$SUBDOMAIN.$DOMAIN"
    echo "📊 Traefik Dashboard: https://traefik.$DOMAIN (if enabled)"
    echo
    
    # Show logs command
    echo "📋 View logs: docker-compose logs -f"
    echo "🔄 Restart services: docker-compose restart"
    echo "🛑 Stop services: docker-compose down"
}

# Main execution
main() {
    log_info "Starting n8n Docker deployment..."
    echo
    
    check_environment
    validate_env
    generate_encryption_key
    copy_docker_files
    check_docker
    setup_directories
    deploy_stack
    wait_for_services
    show_status
    
    echo
    log_success "Deployment completed successfully!"
}

# Handle script arguments
case "${1:-}" in
    "status")
        check_environment
        cd "$DEPLOY_DIR"
        docker-compose ps
        ;;
    "logs")
        check_environment
        cd "$DEPLOY_DIR"
        docker-compose logs -f "${2:-}"
        ;;
    "restart")
        check_environment
        cd "$DEPLOY_DIR"
        docker-compose restart "${2:-}"
        ;;
    "stop")
        check_environment
        cd "$DEPLOY_DIR"
        docker-compose down
        ;;
    "update")
        check_environment
        cd "$DEPLOY_DIR"
        docker-compose pull
        docker-compose up -d
        ;;
    *)
        main
        ;;
esac