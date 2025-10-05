#!/bin/bash

# Integration Test Suite for n8n Multi-Cloud Deployment
# This script performs end-to-end testing of the deployment

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Test configuration
DOMAIN=""
SUBDOMAIN="n8n"
CLOUD_PROVIDER="aws"
TEST_TIMEOUT=300
CLEANUP_ON_FAILURE=false
SKIP_DESTROY=false

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Test results
TESTS_PASSED=0
TESTS_FAILED=0
TEST_RESULTS=()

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

log_test_start() {
    echo -e "${BLUE}🧪 Testing: $1${NC}"
}

log_test_pass() {
    echo -e "${GREEN}✅ PASS: $1${NC}"
    TESTS_PASSED=$((TESTS_PASSED + 1))
    TEST_RESULTS+=("PASS: $1")
}

log_test_fail() {
    echo -e "${RED}❌ FAIL: $1${NC}"
    TESTS_FAILED=$((TESTS_FAILED + 1))
    TEST_RESULTS+=("FAIL: $1")
}

# Show usage information
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Integration test suite for n8n multi-cloud deployment.

OPTIONS:
    -d, --domain DOMAIN         Domain name for testing (required)
    -s, --subdomain SUB         Subdomain (default: n8n)
    -p, --provider PROVIDER     Cloud provider (aws|azure|digitalocean, default: aws)
    -t, --timeout SECONDS       Test timeout (default: 300)
    --cleanup-on-failure        Destroy infrastructure on test failure
    --skip-destroy              Skip infrastructure destruction at end
    -h, --help                  Show this help message

EXAMPLES:
    $0 -d example.com -p aws
    $0 -d test.com -s n8n-test --cleanup-on-failure
    $0 -d example.com --skip-destroy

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
            -t|--timeout)
                TEST_TIMEOUT="$2"
                shift 2
                ;;
            --cleanup-on-failure)
                CLEANUP_ON_FAILURE=true
                shift
                ;;
            --skip-destroy)
                SKIP_DESTROY=true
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
    
    if [ -z "$DOMAIN" ]; then
        log_error "Domain is required. Use -d or --domain to specify."
        show_usage
        exit 1
    fi
    
    if [[ ! "$CLOUD_PROVIDER" =~ ^(aws|azure|digitalocean)$ ]]; then
        log_error "Invalid cloud provider. Must be: aws, azure, or digitalocean"
        exit 1
    fi
}

# Test prerequisites
test_prerequisites() {
    log_test_start "Prerequisites check"
    
    local missing_tools=()
    
    # Check required tools
    local required_tools=("terraform" "docker" "curl" "dig" "jq")
    for tool in "${required_tools[@]}"; do
        if ! command -v "$tool" &> /dev/null; then
            missing_tools+=("$tool")
        fi
    done
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        log_test_fail "Missing required tools: ${missing_tools[*]}"
        return 1
    fi
    
    # Check cloud provider credentials
    case "$CLOUD_PROVIDER" in
        "aws")
            if ! aws sts get-caller-identity &> /dev/null; then
                log_test_fail "AWS credentials not configured"
                return 1
            fi
            ;;
        "azure")
            if ! az account show &> /dev/null; then
                log_test_fail "Azure credentials not configured"
                return 1
            fi
            ;;
        "digitalocean")
            if [ -z "$DIGITALOCEAN_TOKEN" ]; then
                log_test_fail "DigitalOcean token not set"
                return 1
            fi
            ;;
    esac
    
    log_test_pass "All prerequisites satisfied"
    return 0
}

# Test Terraform configuration
test_terraform_config() {
    log_test_start "Terraform configuration validation"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Create test terraform.tfvars
    cat > terraform.tfvars << EOF
domain_name = "$DOMAIN"
subdomain = "$SUBDOMAIN"
cloud_provider = "$CLOUD_PROVIDER"
letsencrypt_email = "test@$DOMAIN"
environment = "test"
instance_name = "n8n-test"
key_pair_name = "n8n-test-keypair"
EOF
    
    # Generate SSH key for testing
    if [ ! -f "n8n-test-keypair.pem" ]; then
        ssh-keygen -t rsa -b 4096 -f n8n-test-keypair -N "" -C "n8n-test"
        mv n8n-test-keypair n8n-test-keypair.pem
        chmod 600 n8n-test-keypair.pem
    fi
    
    # Initialize Terraform
    if terraform init; then
        log_test_pass "Terraform initialization"
    else
        log_test_fail "Terraform initialization"
        return 1
    fi
    
    # Validate configuration
    if terraform validate; then
        log_test_pass "Terraform validation"
    else
        log_test_fail "Terraform validation"
        return 1
    fi
    
    # Plan deployment
    if terraform plan -out=test.tfplan; then
        log_test_pass "Terraform plan generation"
    else
        log_test_fail "Terraform plan generation"
        return 1
    fi
    
    return 0
}

# Test infrastructure deployment
test_infrastructure_deployment() {
    log_test_start "Infrastructure deployment"
    
    cd "$PROJECT_ROOT/terraform"
    
    # Apply Terraform configuration
    if timeout "$TEST_TIMEOUT" terraform apply -auto-approve test.tfplan; then
        log_test_pass "Infrastructure deployment"
    else
        log_test_fail "Infrastructure deployment"
        return 1
    fi
    
    # Get outputs
    if terraform output -json > outputs.json; then
        log_test_pass "Terraform outputs retrieval"
    else
        log_test_fail "Terraform outputs retrieval"
        return 1
    fi
    
    # Extract important values
    INSTANCE_IP=$(jq -r '.instance_public_ip.value' outputs.json)
    N8N_URL=$(jq -r '.n8n_url.value' outputs.json)
    SSH_COMMAND=$(jq -r '.ssh_command.value' outputs.json)
    
    if [ "$INSTANCE_IP" != "null" ] && [ -n "$INSTANCE_IP" ]; then
        log_test_pass "Instance IP retrieved: $INSTANCE_IP"
    else
        log_test_fail "Instance IP not available"
        return 1
    fi
    
    return 0
}

# Test instance connectivity
test_instance_connectivity() {
    log_test_start "Instance connectivity"
    
    if [ -z "$INSTANCE_IP" ]; then
        log_test_fail "No instance IP available"
        return 1
    fi
    
    # Wait for instance to be ready
    log_info "Waiting for instance to be ready..."
    local max_attempts=30
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        if ping -c 1 -W 5 "$INSTANCE_IP" &> /dev/null; then
            log_test_pass "Instance ping connectivity"
            break
        fi
        
        attempt=$((attempt + 1))
        sleep 10
    done
    
    if [ $attempt -eq $max_attempts ]; then
        log_test_fail "Instance ping connectivity (timeout)"
        return 1
    fi
    
    # Test SSH connectivity
    log_info "Testing SSH connectivity..."
    cd "$PROJECT_ROOT/terraform"
    
    local ssh_user
    case "$CLOUD_PROVIDER" in
        "aws") ssh_user="ec2-user" ;;
        "azure") ssh_user="azureuser" ;;
        "digitalocean") ssh_user="root" ;;
    esac
    
    if timeout 30 ssh -i n8n-test-keypair.pem -o StrictHostKeyChecking=no -o ConnectTimeout=10 "$ssh_user@$INSTANCE_IP" "echo 'SSH test successful'"; then
        log_test_pass "SSH connectivity"
    else
        log_test_fail "SSH connectivity"
        return 1
    fi
    
    return 0
}

# Test Docker deployment
test_docker_deployment() {
    log_test_start "Docker services deployment"
    
    cd "$PROJECT_ROOT/terraform"
    
    local ssh_user
    case "$CLOUD_PROVIDER" in
        "aws") ssh_user="ec2-user" ;;
        "azure") ssh_user="azureuser" ;;
        "digitalocean") ssh_user="root" ;;
    esac
    
    # Copy Docker files to instance
    log_info "Copying Docker configuration to instance..."
    
    # Create deployment package
    cd "$PROJECT_ROOT"
    tar -czf deployment-test.tar.gz docker/ scripts/deploy-docker.sh
    
    # Copy to instance
    if scp -i terraform/n8n-test-keypair.pem -o StrictHostKeyChecking=no deployment-test.tar.gz "$ssh_user@$INSTANCE_IP:/tmp/"; then
        log_test_pass "Docker files copied to instance"
    else
        log_test_fail "Docker files copy"
        return 1
    fi
    
    # Deploy Docker stack
    log_info "Deploying Docker stack on instance..."
    
    if ssh -i terraform/n8n-test-keypair.pem -o StrictHostKeyChecking=no "$ssh_user@$INSTANCE_IP" << 'EOF'
        set -e
        cd /tmp
        tar -xzf deployment-test.tar.gz
        sudo cp -r docker/* /opt/n8n/
        sudo cp scripts/deploy-docker.sh /opt/n8n/
        sudo chmod +x /opt/n8n/deploy-docker.sh
        cd /opt/n8n
        sudo ./deploy-docker.sh
EOF
    then
        log_test_pass "Docker stack deployment"
    else
        log_test_fail "Docker stack deployment"
        return 1
    fi
    
    return 0
}

# Test DNS resolution
test_dns_resolution() {
    log_test_start "DNS resolution"
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    
    # Wait for DNS propagation
    log_info "Waiting for DNS propagation..."
    local max_attempts=20
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        if dig +short "$fqdn" A | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' > /dev/null; then
            local resolved_ip=$(dig +short "$fqdn" A | head -1)
            if [ "$resolved_ip" = "$INSTANCE_IP" ]; then
                log_test_pass "DNS resolution: $fqdn → $resolved_ip"
                return 0
            fi
        fi
        
        attempt=$((attempt + 1))
        sleep 30
    done
    
    log_test_fail "DNS resolution (timeout or incorrect IP)"
    return 1
}

# Test SSL certificate
test_ssl_certificate() {
    log_test_start "SSL certificate generation"
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    
    # Wait for SSL certificate generation
    log_info "Waiting for SSL certificate generation..."
    local max_attempts=20
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        if echo | openssl s_client -connect "$fqdn:443" -servername "$fqdn" 2>/dev/null | openssl x509 -noout -dates &> /dev/null; then
            log_test_pass "SSL certificate generation"
            return 0
        fi
        
        attempt=$((attempt + 1))
        sleep 30
    done
    
    log_test_fail "SSL certificate generation (timeout)"
    return 1
}

# Test n8n application
test_n8n_application() {
    log_test_start "n8n application functionality"
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local url="https://$fqdn"
    
    # Wait for n8n to be ready
    log_info "Waiting for n8n application to be ready..."
    local max_attempts=20
    local attempt=0
    
    while [ $attempt -lt $max_attempts ]; do
        local response=$(curl -s -o /dev/null -w "%{http_code}" "$url" --max-time 30)
        if [ "$response" = "200" ]; then
            log_test_pass "n8n application accessibility"
            break
        fi
        
        attempt=$((attempt + 1))
        sleep 30
    done
    
    if [ $attempt -eq $max_attempts ]; then
        log_test_fail "n8n application accessibility (timeout)"
        return 1
    fi
    
    # Test n8n interface content
    local content=$(curl -s "$url" --max-time 30)
    if echo "$content" | grep -i "n8n" > /dev/null; then
        log_test_pass "n8n interface content"
    else
        log_test_fail "n8n interface content"
        return 1
    fi
    
    # Test health endpoint (if available)
    local health_response=$(curl -s -o /dev/null -w "%{http_code}" "$url/healthz" --max-time 30)
    if [ "$health_response" = "200" ]; then
        log_test_pass "n8n health endpoint"
    else
        log_info "n8n health endpoint not available (optional)"
    fi
    
    return 0
}

# Test backup functionality
test_backup_functionality() {
    log_test_start "Backup functionality"
    
    cd "$PROJECT_ROOT/terraform"
    
    local ssh_user
    case "$CLOUD_PROVIDER" in
        "aws") ssh_user="ec2-user" ;;
        "azure") ssh_user="azureuser" ;;
        "digitalocean") ssh_user="root" ;;
    esac
    
    # Test backup creation
    if ssh -i n8n-test-keypair.pem -o StrictHostKeyChecking=no "$ssh_user@$INSTANCE_IP" << 'EOF'
        set -e
        cd /opt/n8n
        
        # Create test backup
        sudo mkdir -p backups
        sudo tar -czf backups/test-backup.tar.gz data/ docker-compose.yml .env 2>/dev/null || true
        
        # Verify backup was created
        if [ -f "backups/test-backup.tar.gz" ]; then
            echo "Backup created successfully"
            ls -lh backups/test-backup.tar.gz
        else
            echo "Backup creation failed"
            exit 1
        fi
EOF
    then
        log_test_pass "Backup creation"
    else
        log_test_fail "Backup creation"
        return 1
    fi
    
    return 0
}

# Test security configuration
test_security_configuration() {
    log_test_start "Security configuration"
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local url="https://$fqdn"
    
    # Test HTTPS redirect
    local http_response=$(curl -s -o /dev/null -w "%{http_code}" -L "http://$fqdn" --max-time 30)
    if [ "$http_response" = "200" ]; then
        log_test_pass "HTTP to HTTPS redirect"
    else
        log_test_fail "HTTP to HTTPS redirect"
        return 1
    fi
    
    # Test security headers
    local headers=$(curl -s -I "$url" --max-time 30)
    local security_headers=("Strict-Transport-Security" "X-Frame-Options" "X-Content-Type-Options")
    local missing_headers=()
    
    for header in "${security_headers[@]}"; do
        if ! echo "$headers" | grep -qi "$header"; then
            missing_headers+=("$header")
        fi
    done
    
    if [ ${#missing_headers[@]} -eq 0 ]; then
        log_test_pass "Security headers configuration"
    else
        log_test_fail "Security headers configuration (missing: ${missing_headers[*]})"
        return 1
    fi
    
    return 0
}

# Cleanup test infrastructure
cleanup_infrastructure() {
    if [ "$SKIP_DESTROY" = true ]; then
        log_info "Skipping infrastructure cleanup (--skip-destroy specified)"
        return 0
    fi
    
    log_info "Cleaning up test infrastructure..."
    
    cd "$PROJECT_ROOT/terraform"
    
    if terraform destroy -auto-approve; then
        log_success "Infrastructure cleanup completed"
    else
        log_error "Infrastructure cleanup failed"
        return 1
    fi
    
    # Clean up test files
    rm -f terraform.tfvars test.tfplan outputs.json n8n-test-keypair.pem n8n-test-keypair.pub
    rm -f "$PROJECT_ROOT/deployment-test.tar.gz"
    
    return 0
}

# Generate test report
generate_test_report() {
    log_info "Generating test report..."
    
    local timestamp=$(date)
    local total_tests=$((TESTS_PASSED + TESTS_FAILED))
    local success_rate=0
    
    if [ $total_tests -gt 0 ]; then
        success_rate=$(( (TESTS_PASSED * 100) / total_tests ))
    fi
    
    cat > test-report.md << EOF
# Integration Test Report

**Domain:** ${SUBDOMAIN}.${DOMAIN}  
**Cloud Provider:** $CLOUD_PROVIDER  
**Timestamp:** $timestamp  
**Test Timeout:** ${TEST_TIMEOUT}s

## Summary

- **Total Tests:** $total_tests
- **Passed:** $TESTS_PASSED
- **Failed:** $TESTS_FAILED
- **Success Rate:** ${success_rate}%

## Test Results

$(printf '%s\n' "${TEST_RESULTS[@]}")

## Infrastructure Details

$([ -n "$INSTANCE_IP" ] && echo "- **Instance IP:** $INSTANCE_IP")
$([ -n "$N8N_URL" ] && echo "- **n8n URL:** $N8N_URL")
$([ -n "$SSH_COMMAND" ] && echo "- **SSH Command:** \`$SSH_COMMAND\`")

## Recommendations

$([ $TESTS_FAILED -gt 0 ] && echo "- Review failed tests and address underlying issues")
$([ $TESTS_FAILED -eq 0 ] && echo "- All tests passed! The deployment is ready for production use")
- Set up monitoring and alerting for production deployments
- Implement regular health checks and backups
- Review security configurations and apply hardening measures

---
*Report generated by test-deployment.sh*
EOF

    log_success "Test report generated: test-report.md"
}

# Main execution
main() {
    echo "🧪 n8n Deployment Integration Tests"
    echo "===================================="
    echo
    echo "Domain: ${SUBDOMAIN}.${DOMAIN}"
    echo "Cloud Provider: $CLOUD_PROVIDER"
    echo "Test Timeout: ${TEST_TIMEOUT}s"
    echo
    
    local overall_status=0
    
    # Run all tests
    test_prerequisites || overall_status=1
    test_terraform_config || overall_status=1
    test_infrastructure_deployment || overall_status=1
    test_instance_connectivity || overall_status=1
    test_docker_deployment || overall_status=1
    test_dns_resolution || overall_status=1
    test_ssl_certificate || overall_status=1
    test_n8n_application || overall_status=1
    test_backup_functionality || overall_status=1
    test_security_configuration || overall_status=1
    
    # Generate report
    generate_test_report
    
    # Cleanup (unless skipped or failed with cleanup-on-failure)
    if [ $overall_status -eq 0 ] || [ "$CLEANUP_ON_FAILURE" = true ]; then
        cleanup_infrastructure
    else
        log_warning "Infrastructure left running due to test failures (use --cleanup-on-failure to force cleanup)"
    fi
    
    echo
    if [ $overall_status -eq 0 ]; then
        log_success "All integration tests passed! 🎉"
        echo "The n8n deployment is ready for production use."
    else
        log_error "Some integration tests failed."
        echo "Please review the test report and address the issues."
    fi
    
    echo
    echo "📋 Test report saved to: test-report.md"
    echo "🔍 For troubleshooting help, see: docs/TROUBLESHOOTING.md"
    
    exit $overall_status
}

# Parse arguments and run main function
parse_args "$@"
main