#!/bin/bash

# Health Check Script for n8n Multi-Cloud Deployment
# This script performs comprehensive health checks on the deployed infrastructure

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default values
DOMAIN=""
SUBDOMAIN="n8n"
TIMEOUT=30
VERBOSE=false
CHECK_SSL=true
CHECK_DOCKER=true
CHECK_SYSTEM=true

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

log_verbose() {
    if [ "$VERBOSE" = true ]; then
        echo -e "${BLUE}🔍 $1${NC}"
    fi
}

# Show usage information
show_usage() {
    cat << EOF
Usage: $0 [OPTIONS]

Health check script for n8n multi-cloud deployment.

OPTIONS:
    -d, --domain DOMAIN     Domain name to check (required)
    -s, --subdomain SUB     Subdomain (default: n8n)
    -t, --timeout SECONDS   Timeout for checks (default: 30)
    -v, --verbose           Enable verbose output
    --no-ssl               Skip SSL certificate checks
    --no-docker            Skip Docker service checks
    --no-system            Skip system resource checks
    -h, --help             Show this help message

EXAMPLES:
    $0 -d example.com
    $0 -d example.com -s n8n-staging -v
    $0 -d example.com --no-docker --timeout 60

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
            -t|--timeout)
                TIMEOUT="$2"
                shift 2
                ;;
            -v|--verbose)
                VERBOSE=true
                shift
                ;;
            --no-ssl)
                CHECK_SSL=false
                shift
                ;;
            --no-docker)
                CHECK_DOCKER=false
                shift
                ;;
            --no-system)
                CHECK_SYSTEM=false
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
}

# Check DNS resolution
check_dns() {
    log_info "Checking DNS resolution..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    
    # Check if domain resolves
    if dig +short "$fqdn" A | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' > /dev/null; then
        local ip=$(dig +short "$fqdn" A | head -1)
        log_success "DNS resolution: $fqdn → $ip"
        echo "$ip" > /tmp/server_ip
        return 0
    else
        log_error "DNS resolution failed for $fqdn"
        return 1
    fi
}

# Check network connectivity
check_connectivity() {
    log_info "Checking network connectivity..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local ip=$(cat /tmp/server_ip 2>/dev/null || echo "")
    
    if [ -z "$ip" ]; then
        log_error "No IP address available for connectivity check"
        return 1
    fi
    
    # Check ping connectivity
    log_verbose "Pinging $ip..."
    if ping -c 3 -W 5 "$ip" > /dev/null 2>&1; then
        log_success "Ping connectivity: OK"
    else
        log_warning "Ping failed (may be blocked by firewall)"
    fi
    
    # Check HTTP port (80)
    log_verbose "Checking HTTP port (80)..."
    if timeout 10 bash -c "echo >/dev/tcp/$ip/80" 2>/dev/null; then
        log_success "HTTP port (80): Open"
    else
        log_error "HTTP port (80): Closed or filtered"
        return 1
    fi
    
    # Check HTTPS port (443)
    log_verbose "Checking HTTPS port (443)..."
    if timeout 10 bash -c "echo >/dev/tcp/$ip/443" 2>/dev/null; then
        log_success "HTTPS port (443): Open"
    else
        log_error "HTTPS port (443): Closed or filtered"
        return 1
    fi
    
    return 0
}

# Check HTTP/HTTPS response
check_http_response() {
    log_info "Checking HTTP/HTTPS response..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local url="https://$fqdn"
    
    # Check HTTPS redirect
    log_verbose "Testing HTTP to HTTPS redirect..."
    local http_response=$(curl -s -o /dev/null -w "%{http_code}" -L "http://$fqdn" --max-time "$TIMEOUT")
    if [ "$http_response" = "200" ]; then
        log_success "HTTP redirect: Working"
    else
        log_warning "HTTP redirect: Unexpected response code $http_response"
    fi
    
    # Check HTTPS response
    log_verbose "Testing HTTPS response..."
    local https_response=$(curl -s -o /dev/null -w "%{http_code}" "$url" --max-time "$TIMEOUT")
    if [ "$https_response" = "200" ]; then
        log_success "HTTPS response: OK (200)"
    else
        log_error "HTTPS response: Failed ($https_response)"
        return 1
    fi
    
    # Check response time
    log_verbose "Measuring response time..."
    local response_time=$(curl -s -o /dev/null -w "%{time_total}" "$url" --max-time "$TIMEOUT")
    if (( $(echo "$response_time < 5.0" | bc -l) )); then
        log_success "Response time: ${response_time}s (Good)"
    elif (( $(echo "$response_time < 10.0" | bc -l) )); then
        log_warning "Response time: ${response_time}s (Slow)"
    else
        log_error "Response time: ${response_time}s (Very slow)"
    fi
    
    return 0
}

# Check SSL certificate
check_ssl_certificate() {
    if [ "$CHECK_SSL" = false ]; then
        log_info "Skipping SSL certificate check"
        return 0
    fi
    
    log_info "Checking SSL certificate..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    
    # Check certificate validity
    log_verbose "Checking certificate validity..."
    local cert_info=$(echo | openssl s_client -connect "$fqdn:443" -servername "$fqdn" 2>/dev/null | openssl x509 -noout -dates 2>/dev/null)
    
    if [ $? -eq 0 ]; then
        log_success "SSL certificate: Valid"
        
        # Check certificate expiry
        local expiry_date=$(echo "$cert_info" | grep "notAfter" | cut -d= -f2)
        local expiry_epoch=$(date -d "$expiry_date" +%s 2>/dev/null || echo "0")
        local current_epoch=$(date +%s)
        local days_left=$(( (expiry_epoch - current_epoch) / 86400 ))
        
        if [ "$days_left" -gt 30 ]; then
            log_success "Certificate expiry: $days_left days remaining"
        elif [ "$days_left" -gt 7 ]; then
            log_warning "Certificate expiry: $days_left days remaining (renewal recommended)"
        else
            log_error "Certificate expiry: $days_left days remaining (urgent renewal needed)"
        fi
        
        # Check certificate issuer
        local issuer=$(echo | openssl s_client -connect "$fqdn:443" -servername "$fqdn" 2>/dev/null | openssl x509 -noout -issuer 2>/dev/null | grep -o "Let's Encrypt")
        if [ "$issuer" = "Let's Encrypt" ]; then
            log_success "Certificate issuer: Let's Encrypt"
        else
            log_info "Certificate issuer: Other"
        fi
    else
        log_error "SSL certificate: Invalid or not accessible"
        return 1
    fi
    
    return 0
}

# Check n8n application health
check_n8n_health() {
    log_info "Checking n8n application health..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local health_url="https://$fqdn/healthz"
    
    # Check health endpoint
    log_verbose "Testing n8n health endpoint..."
    local health_response=$(curl -s -o /dev/null -w "%{http_code}" "$health_url" --max-time "$TIMEOUT")
    
    if [ "$health_response" = "200" ]; then
        log_success "n8n health endpoint: OK"
    else
        log_warning "n8n health endpoint: Unavailable (may not be configured)"
    fi
    
    # Check if n8n interface loads
    log_verbose "Testing n8n interface..."
    local interface_response=$(curl -s "https://$fqdn" --max-time "$TIMEOUT" | grep -i "n8n" | wc -l)
    
    if [ "$interface_response" -gt 0 ]; then
        log_success "n8n interface: Loading correctly"
    else
        log_error "n8n interface: Not loading or not accessible"
        return 1
    fi
    
    return 0
}

# Check Docker services (if running on server)
check_docker_services() {
    if [ "$CHECK_DOCKER" = false ]; then
        log_info "Skipping Docker service check"
        return 0
    fi
    
    # Only run if we can SSH to the server
    local ip=$(cat /tmp/server_ip 2>/dev/null || echo "")
    if [ -z "$ip" ]; then
        log_warning "Skipping Docker check - no server IP available"
        return 0
    fi
    
    log_info "Checking Docker services..."
    
    # This would require SSH access - for now, we'll skip the actual check
    # In a real implementation, you'd SSH to the server and run docker commands
    log_warning "Docker service check requires SSH access (not implemented in this demo)"
    
    return 0
}

# Check system resources (if running on server)
check_system_resources() {
    if [ "$CHECK_SYSTEM" = false ]; then
        log_info "Skipping system resource check"
        return 0
    fi
    
    # Only run if we can SSH to the server
    local ip=$(cat /tmp/server_ip 2>/dev/null || echo "")
    if [ -z "$ip" ]; then
        log_warning "Skipping system check - no server IP available"
        return 0
    fi
    
    log_info "Checking system resources..."
    
    # This would require SSH access - for now, we'll skip the actual check
    # In a real implementation, you'd SSH to the server and check resources
    log_warning "System resource check requires SSH access (not implemented in this demo)"
    
    return 0
}

# Check security headers
check_security_headers() {
    log_info "Checking security headers..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local url="https://$fqdn"
    
    # Get headers
    local headers=$(curl -s -I "$url" --max-time "$TIMEOUT")
    
    # Check for important security headers
    local security_headers=(
        "Strict-Transport-Security"
        "X-Frame-Options"
        "X-Content-Type-Options"
        "X-XSS-Protection"
        "Referrer-Policy"
    )
    
    local missing_headers=()
    
    for header in "${security_headers[@]}"; do
        if echo "$headers" | grep -qi "$header"; then
            log_verbose "Security header present: $header"
        else
            missing_headers+=("$header")
        fi
    done
    
    if [ ${#missing_headers[@]} -eq 0 ]; then
        log_success "Security headers: All important headers present"
    else
        log_warning "Security headers: Missing ${#missing_headers[@]} headers: ${missing_headers[*]}"
    fi
    
    return 0
}

# Generate health report
generate_health_report() {
    log_info "Generating health report..."
    
    local fqdn="${SUBDOMAIN}.${DOMAIN}"
    local timestamp=$(date)
    
    cat > health-report.md << EOF
# Health Check Report

**Domain:** $fqdn  
**Timestamp:** $timestamp  
**Timeout:** ${TIMEOUT}s

## Summary

$([ -f "/tmp/health_dns" ] && echo "✅ DNS Resolution" || echo "❌ DNS Resolution")
$([ -f "/tmp/health_connectivity" ] && echo "✅ Network Connectivity" || echo "❌ Network Connectivity")
$([ -f "/tmp/health_http" ] && echo "✅ HTTP/HTTPS Response" || echo "❌ HTTP/HTTPS Response")
$([ "$CHECK_SSL" = true ] && ([ -f "/tmp/health_ssl" ] && echo "✅ SSL Certificate" || echo "❌ SSL Certificate") || echo "⏭️ SSL Certificate (skipped)")
$([ -f "/tmp/health_n8n" ] && echo "✅ n8n Application" || echo "❌ n8n Application")
$([ -f "/tmp/health_security" ] && echo "✅ Security Headers" || echo "❌ Security Headers")

## Detailed Results

### DNS Resolution
$([ -f "/tmp/health_dns" ] && echo "Domain resolves correctly to $(cat /tmp/server_ip)" || echo "DNS resolution failed")

### Network Connectivity
$([ -f "/tmp/health_connectivity" ] && echo "All required ports (80, 443) are accessible" || echo "Network connectivity issues detected")

### SSL Certificate
$([ "$CHECK_SSL" = true ] && ([ -f "/tmp/health_ssl" ] && echo "SSL certificate is valid and properly configured" || echo "SSL certificate issues detected") || echo "SSL check was skipped")

### Application Health
$([ -f "/tmp/health_n8n" ] && echo "n8n application is responding correctly" || echo "n8n application issues detected")

## Recommendations

$([ ! -f "/tmp/health_dns" ] && echo "- Fix DNS configuration and ensure proper nameserver delegation")
$([ ! -f "/tmp/health_connectivity" ] && echo "- Check firewall rules and security group configurations")
$([ "$CHECK_SSL" = true ] && [ ! -f "/tmp/health_ssl" ] && echo "- Review SSL certificate configuration and Let's Encrypt setup")
$([ ! -f "/tmp/health_n8n" ] && echo "- Check n8n container status and application logs")

## Next Steps

1. Address any failed checks listed above
2. Monitor the application for continued health
3. Set up automated monitoring and alerting
4. Schedule regular health checks

---
*Report generated by health-check.sh*
EOF

    log_success "Health report generated: health-report.md"
}

# Cleanup temporary files
cleanup() {
    rm -f /tmp/server_ip /tmp/health_*
}

# Main execution
main() {
    echo "🏥 n8n Health Check"
    echo "==================="
    echo
    
    local overall_status=0
    
    # DNS Resolution
    if check_dns; then
        touch /tmp/health_dns
    else
        overall_status=1
    fi
    
    # Network Connectivity
    if check_connectivity; then
        touch /tmp/health_connectivity
    else
        overall_status=1
    fi
    
    # HTTP/HTTPS Response
    if check_http_response; then
        touch /tmp/health_http
    else
        overall_status=1
    fi
    
    # SSL Certificate
    if check_ssl_certificate; then
        touch /tmp/health_ssl
    else
        [ "$CHECK_SSL" = true ] && overall_status=1
    fi
    
    # n8n Application Health
    if check_n8n_health; then
        touch /tmp/health_n8n
    else
        overall_status=1
    fi
    
    # Security Headers
    if check_security_headers; then
        touch /tmp/health_security
    else
        overall_status=1
    fi
    
    # Docker Services (if enabled)
    [ "$CHECK_DOCKER" = true ] && check_docker_services
    
    # System Resources (if enabled)
    [ "$CHECK_SYSTEM" = true ] && check_system_resources
    
    # Generate report
    generate_health_report
    
    echo
    if [ $overall_status -eq 0 ]; then
        log_success "All health checks passed! 🎉"
    else
        log_error "Some health checks failed. Please review the issues above."
    fi
    
    echo
    echo "📋 Health report saved to: health-report.md"
    echo "🔍 For detailed troubleshooting, see: docs/TROUBLESHOOTING.md"
    
    # Cleanup
    cleanup
    
    exit $overall_status
}

# Parse arguments and run main function
parse_args "$@"
main