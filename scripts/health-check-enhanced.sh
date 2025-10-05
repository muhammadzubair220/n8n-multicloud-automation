#!/bin/bash

# Enhanced Health Check Script for n8n Multi-Cloud Deployment
# This script performs comprehensive health checks on the deployed n8n instance

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

# Default values (can be overridden by environment variables)
N8N_URL="${N8N_URL:-https://n8n.n8m.click}"
TIMEOUT="${TIMEOUT:-30}"
RETRY_COUNT="${RETRY_COUNT:-3}"
RETRY_DELAY="${RETRY_DELAY:-10}"
VERBOSE="${VERBOSE:-false}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Global variables for tracking
TOTAL_CHECKS=0
PASSED_CHECKS=0
FAILED_CHECKS=0
WARNING_CHECKS=0

# Functions
log_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

log_success() {
    echo -e "${GREEN}✅ $1${NC}"
    ((PASSED_CHECKS++))
}

log_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
    ((WARNING_CHECKS++))
}

log_error() {
    echo -e "${RED}❌ $1${NC}"
    ((FAILED_CHECKS++))
}

log_debug() {
    if [[ "$VERBOSE" == "true" ]]; then
        echo -e "${CYAN}🔍 $1${NC}"
    fi
}

increment_check() {
    ((TOTAL_CHECKS++))
}

# Function to perform HTTP health check with detailed response analysis
check_http_health() {
    local url="$1"
    local expected_status="${2:-200}"
    local timeout="${3:-$TIMEOUT}"
    local description="${4:-HTTP check}"
    
    increment_check
    log_info "Checking $description for: $url"
    
    local response_file="/tmp/health_check_response_$$"
    local headers_file="/tmp/health_check_headers_$$"
    
    # Perform the request with detailed output
    local http_code
    http_code=$(curl -s -w "%{http_code}" \
        --max-time "$timeout" \
        --connect-timeout 10 \
        --retry 2 \
        --retry-delay 1 \
        --user-agent "n8n-health-check/2.0" \
        --output "$response_file" \
        --dump-header "$headers_file" \
        "$url" 2>/dev/null || echo "000")
    
    log_debug "HTTP response code: $http_code"
    
    if [[ "$http_code" == "$expected_status" ]]; then
        # Additional checks for successful responses
        if [[ "$http_code" == "200" ]]; then
            local content_length
            content_length=$(grep -i "content-length:" "$headers_file" 2>/dev/null | awk '{print $2}' | tr -d '\r' || echo "0")
            
            if [[ "$content_length" -gt 0 ]]; then
                log_success "$description passed (Status: $http_code, Content-Length: $content_length)"
            else
                log_warning "$description returned empty response (Status: $http_code)"
            fi
        else
            log_success "$description passed (Status: $http_code)"
        fi
        
        # Clean up temp files
        rm -f "$response_file" "$headers_file"
        return 0
    else
        log_error "$description failed (Status: $http_code, Expected: $expected_status)"
        
        # Log response details for debugging
        if [[ "$VERBOSE" == "true" && -f "$response_file" ]]; then
            log_debug "Response body: $(head -c 200 "$response_file")"
        fi
        
        # Clean up temp files
        rm -f "$response_file" "$headers_file"
        return 1
    fi
}

# Function to check SSL certificate with detailed analysis
check_ssl_certificate() {
    local domain="$1"
    local port="${2:-443}"
    
    increment_check
    log_info "Checking SSL certificate for: $domain:$port"
    
    # Check if we can connect to the SSL port
    if ! timeout 10 bash -c "</dev/tcp/$domain/$port" 2>/dev/null; then
        log_error "Cannot connect to SSL port $port on $domain"
        return 1
    fi
    
    local cert_info
    cert_info=$(echo | timeout 15 openssl s_client -servername "$domain" -connect "$domain:$port" 2>/dev/null | openssl x509 -noout -dates -subject -issuer 2>/dev/null)
    
    if [[ $? -eq 0 && -n "$cert_info" ]]; then
        local not_after
        not_after=$(echo "$cert_info" | grep "notAfter" | cut -d= -f2)
        
        local subject
        subject=$(echo "$cert_info" | grep "subject" | cut -d= -f2-)
        
        local issuer
        issuer=$(echo "$cert_info" | grep "issuer" | cut -d= -f2-)
        
        log_debug "Certificate subject: $subject"
        log_debug "Certificate issuer: $issuer"
        
        # Calculate expiry
        local expiry_date
        expiry_date=$(date -d "$not_after" +%s 2>/dev/null || date -j -f "%b %d %H:%M:%S %Y %Z" "$not_after" +%s 2>/dev/null)
        
        local current_date
        current_date=$(date +%s)
        
        local days_until_expiry
        days_until_expiry=$(( (expiry_date - current_date) / 86400 ))
        
        if [[ $days_until_expiry -gt 30 ]]; then
            log_success "SSL certificate is valid (expires in $days_until_expiry days)"
            return 0
        elif [[ $days_until_expiry -gt 7 ]]; then
            log_warning "SSL certificate expires soon (in $days_until_expiry days)"
            return 0
        elif [[ $days_until_expiry -gt 0 ]]; then
            log_error "SSL certificate expires very soon (in $days_until_expiry days)"
            return 1
        else
            log_error "SSL certificate has expired ($days_until_expiry days ago)"
            return 1
        fi
    else
        log_error "Failed to retrieve SSL certificate information"
        return 1
    fi
}

# Function to check DNS resolution with multiple record types
check_dns_resolution() {
    local domain="$1"
    
    increment_check
    log_info "Checking DNS resolution for: $domain"
    
    # Check A record
    local ip_addresses
    ip_addresses=$(dig +short A "$domain" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$')
    
    if [[ -n "$ip_addresses" ]]; then
        log_success "DNS A record resolution successful"
        log_debug "IP addresses: $(echo "$ip_addresses" | tr '\n' ' ')"
        
        # Check if IPs are reachable
        local reachable_ips=0
        local total_ips=0
        
        while IFS= read -r ip; do
            if [[ -n "$ip" ]]; then
                ((total_ips++))
                if ping -c 1 -W 3 "$ip" &>/dev/null; then
                    ((reachable_ips++))
                    log_debug "IP $ip is reachable"
                else
                    log_debug "IP $ip is not reachable"
                fi
            fi
        done <<< "$ip_addresses"
        
        if [[ $reachable_ips -gt 0 ]]; then
            log_success "DNS resolution successful ($reachable_ips/$total_ips IPs reachable)"
        else
            log_warning "DNS resolved but no IPs are reachable"
        fi
        
        return 0
    else
        log_error "DNS A record resolution failed for $domain"
        return 1
    fi
}

# Function to check n8n specific endpoints with detailed analysis
check_n8n_endpoints() {
    local base_url="$1"
    
    log_info "Checking n8n specific endpoints..."
    
    local endpoint_status=0
    
    # Check main application
    if check_http_health "$base_url" "200" "$TIMEOUT" "n8n main application"; then
        # Additional checks for n8n specific content
        local response
        response=$(curl -s --max-time 10 "$base_url" 2>/dev/null || echo "")
        
        if echo "$response" | grep -q "n8n"; then
            log_success "n8n application content verified"
        else
            log_warning "n8n application accessible but content verification failed"
        fi
    else
        endpoint_status=1
    fi
    
    # Check health endpoint (if available)
    if check_http_health "$base_url/healthz" "200" 10 "n8n health endpoint"; then
        log_success "n8n health endpoint is responding"
    else
        # Try alternative health endpoints
        if check_http_health "$base_url/health" "200" 10 "n8n alternative health endpoint"; then
            log_success "n8n alternative health endpoint is responding"
        else
            log_warning "n8n health endpoints are not available (this may be normal)"
        fi
    fi
    
    # Check API endpoint
    if check_http_health "$base_url/api/v1/workflows" "401" 10 "n8n API endpoint"; then
        log_success "n8n API endpoint is accessible (authentication required as expected)"
    else
        log_warning "n8n API endpoint check inconclusive"
    fi
    
    # Check webhook endpoint
    if check_http_health "$base_url/webhook/test" "404" 10 "n8n webhook endpoint"; then
        log_success "n8n webhook endpoint is accessible"
    else
        log_warning "n8n webhook endpoint check inconclusive"
    fi
    
    return $endpoint_status
}

# Function to check Docker containers with detailed status
check_docker_containers() {
    increment_check
    log_info "Checking Docker containers status..."
    
    if ! command -v docker &> /dev/null; then
        log_warning "Docker not available for container health check"
        return 0
    fi
    
    # Check if Docker daemon is running
    if ! docker info &>/dev/null; then
        log_warning "Docker daemon is not accessible"
        return 0
    fi
    
    local containers
    containers=$(docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}" 2>/dev/null | grep -E "(n8n|traefik)" || true)
    
    if [[ -n "$containers" ]]; then
        log_success "Docker containers found:"
        echo "$containers"
        
        # Check container health status
        local unhealthy_containers
        unhealthy_containers=$(docker ps --filter "health=unhealthy" --format "{{.Names}}" 2>/dev/null | grep -E "(n8n|traefik)" || true)
        
        if [[ -n "$unhealthy_containers" ]]; then
            log_error "Unhealthy containers detected: $unhealthy_containers"
            
            # Show logs for unhealthy containers
            if [[ "$VERBOSE" == "true" ]]; then
                echo "$unhealthy_containers" | while read -r container; do
                    log_debug "Recent logs for $container:"
                    docker logs --tail 10 "$container" 2>/dev/null || true
                done
            fi
            
            return 1
        else
            # Check resource usage
            local high_cpu_containers
            high_cpu_containers=$(docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}" 2>/dev/null | grep -E "(n8n|traefik)" | awk '$2 > 80 {print $1}' || true)
            
            if [[ -n "$high_cpu_containers" ]]; then
                log_warning "High CPU usage detected in containers: $high_cpu_containers"
            else
                log_success "All containers are healthy with normal resource usage"
            fi
        fi
    else
        log_warning "No n8n or Traefik containers found (may be running on remote host)"
    fi
    
    return 0
}

# Function to check system resources with detailed metrics
check_system_resources() {
    increment_check
    log_info "Checking system resources..."
    
    local resource_status=0
    
    # Check disk space for multiple mount points
    log_debug "Checking disk usage..."
    while IFS= read -r line; do
        local mount_point usage
        mount_point=$(echo "$line" | awk '{print $6}')
        usage=$(echo "$line" | awk '{print $5}' | sed 's/%//')
        
        if [[ "$mount_point" == "/" || "$mount_point" == "/opt" || "$mount_point" == "/var" ]]; then
            if [[ $usage -lt 80 ]]; then
                log_success "Disk usage for $mount_point is acceptable ($usage%)"
            elif [[ $usage -lt 90 ]]; then
                log_warning "Disk usage for $mount_point is high ($usage%)"
            else
                log_error "Disk usage for $mount_point is critical ($usage%)"
                resource_status=1
            fi
        fi
    done < <(df -h 2>/dev/null | grep -E '^/dev/' || true)
    
    # Check memory usage with detailed breakdown
    if command -v free &> /dev/null; then
        log_debug "Checking memory usage..."
        local memory_info
        memory_info=$(free -m)
        
        local total_mem used_mem available_mem
        total_mem=$(echo "$memory_info" | awk 'NR==2{print $2}')
        used_mem=$(echo "$memory_info" | awk 'NR==2{print $3}')
        available_mem=$(echo "$memory_info" | awk 'NR==2{print $7}')
        
        local memory_usage
        memory_usage=$(( (used_mem * 100) / total_mem ))
        
        log_debug "Memory: ${used_mem}MB used / ${total_mem}MB total (${available_mem}MB available)"
        
        if [[ $memory_usage -lt 80 ]]; then
            log_success "Memory usage is acceptable ($memory_usage%)"
        elif [[ $memory_usage -lt 90 ]]; then
            log_warning "Memory usage is high ($memory_usage%)"
        else
            log_error "Memory usage is critical ($memory_usage%)"
            resource_status=1
        fi
    fi
    
    # Check load average
    if command -v uptime &> /dev/null; then
        log_debug "Checking system load..."
        local load_avg
        load_avg=$(uptime | awk -F'load average:' '{print $2}' | awk '{print $1}' | sed 's/,//')
        
        local cpu_cores
        cpu_cores=$(nproc 2>/dev/null || echo "1")
        
        local load_percentage
        load_percentage=$(echo "scale=0; ($load_avg * 100) / $cpu_cores" | bc -l 2>/dev/null || echo "0")
        
        if [[ $load_percentage -lt 70 ]]; then
            log_success "System load is acceptable ($load_avg on $cpu_cores cores)"
        elif [[ $load_percentage -lt 90 ]]; then
            log_warning "System load is high ($load_avg on $cpu_cores cores)"
        else
            log_error "System load is critical ($load_avg on $cpu_cores cores)"
            resource_status=1
        fi
    fi
    
    return $resource_status
}

# Function to check network connectivity
check_network_connectivity() {
    increment_check
    log_info "Checking network connectivity..."
    
    local network_status=0
    
    # Check internet connectivity
    if ping -c 3 -W 5 8.8.8.8 &>/dev/null; then
        log_success "Internet connectivity is working"
    else
        log_error "Internet connectivity test failed"
        network_status=1
    fi
    
    # Check DNS resolution to common services
    local test_domains=("google.com" "github.com" "docker.io")
    local resolved_domains=0
    
    for domain in "${test_domains[@]}"; do
        if dig +short "$domain" &>/dev/null; then
            ((resolved_domains++))
            log_debug "DNS resolution for $domain: OK"
        else
            log_debug "DNS resolution for $domain: FAILED"
        fi
    done
    
    if [[ $resolved_domains -eq ${#test_domains[@]} ]]; then
        log_success "DNS resolution is working properly"
    elif [[ $resolved_domains -gt 0 ]]; then
        log_warning "DNS resolution is partially working ($resolved_domains/${#test_domains[@]} domains)"
    else
        log_error "DNS resolution is not working"
        network_status=1
    fi
    
    return $network_status
}

# Function to perform comprehensive health check
perform_health_check() {
    local url="$1"
    local domain
    domain=$(echo "$url" | sed -e 's|^[^/]*//||' -e 's|/.*||')
    
    log_info "Starting comprehensive health check for: $url"
    echo "======================================================"
    
    local overall_status=0
    
    # Reset counters
    TOTAL_CHECKS=0
    PASSED_CHECKS=0
    FAILED_CHECKS=0
    WARNING_CHECKS=0
    
    # Network Connectivity Check
    if ! check_network_connectivity; then
        overall_status=1
    fi
    echo
    
    # DNS Resolution Check
    if ! check_dns_resolution "$domain"; then
        overall_status=1
    fi
    echo
    
    # SSL Certificate Check
    if [[ "$url" == https://* ]]; then
        if ! check_ssl_certificate "$domain"; then
            overall_status=1
        fi
    else
        log_warning "Skipping SSL check for non-HTTPS URL"
    fi
    echo
    
    # HTTP Health Checks
    if ! check_n8n_endpoints "$url"; then
        overall_status=1
    fi
    echo
    
    # Docker Container Checks
    if ! check_docker_containers; then
        overall_status=1
    fi
    echo
    
    # System Resource Checks
    if ! check_system_resources; then
        overall_status=1
    fi
    
    echo
    echo "======================================================"
    echo -e "${PURPLE}📊 Health Check Summary${NC}"
    echo "Total Checks: $TOTAL_CHECKS"
    echo -e "Passed: ${GREEN}$PASSED_CHECKS${NC}"
    echo -e "Warnings: ${YELLOW}$WARNING_CHECKS${NC}"
    echo -e "Failed: ${RED}$FAILED_CHECKS${NC}"
    echo "======================================================"
    
    if [[ $overall_status -eq 0 ]]; then
        log_success "All critical health checks passed successfully!"
    else
        log_error "Some critical health checks failed. Please review the issues above."
    fi
    
    return $overall_status
}

# Function to retry health check with exponential backoff
retry_health_check() {
    local url="$1"
    local max_retries="$RETRY_COUNT"
    local delay="$RETRY_DELAY"
    
    for ((i=1; i<=max_retries; i++)); do
        log_info "Health check attempt $i of $max_retries"
        
        if perform_health_check "$url"; then
            return 0
        fi
        
        if [[ $i -lt $max_retries ]]; then
            log_warning "Health check failed, retrying in $delay seconds..."
            sleep "$delay"
            delay=$((delay * 2))  # Exponential backoff
        fi
    done
    
    log_error "Health check failed after $max_retries attempts"
    return 1
}

# Function to generate comprehensive health report
generate_health_report() {
    local url="$1"
    local status="$2"
    local timestamp
    timestamp=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
    
    local domain
    domain=$(echo "$url" | sed -e 's|^[^/]*//||' -e 's|/.*||')
    
    # Collect system information
    local system_info
    system_info=$(cat << EOF
{
  "hostname": "$(hostname 2>/dev/null || echo 'unknown')",
  "uptime": "$(uptime 2>/dev/null || echo 'unknown')",
  "kernel": "$(uname -r 2>/dev/null || echo 'unknown')",
  "architecture": "$(uname -m 2>/dev/null || echo 'unknown')"
}
EOF
)
    
    cat > health-report.json << EOF
{
  "timestamp": "$timestamp",
  "url": "$url",
  "domain": "$domain",
  "status": "$status",
  "summary": {
    "total_checks": $TOTAL_CHECKS,
    "passed_checks": $PASSED_CHECKS,
    "warning_checks": $WARNING_CHECKS,
    "failed_checks": $FAILED_CHECKS,
    "success_rate": "$(echo "scale=2; ($PASSED_CHECKS * 100) / $TOTAL_CHECKS" | bc -l 2>/dev/null || echo "0")%"
  },
  "system_info": $system_info,
  "recommendations": [
    $(if [[ $FAILED_CHECKS -gt 0 ]]; then echo '"Address failed health checks immediately",'; fi)
    $(if [[ $WARNING_CHECKS -gt 0 ]]; then echo '"Review warning conditions",'; fi)
    "Monitor system resources regularly",
    "Keep SSL certificates up to date",
    "Maintain Docker container health",
    "Ensure network connectivity is stable"
  ]
}
EOF
    
    log_info "Comprehensive health report generated: health-report.json"
    
    # Generate human-readable report
    cat > health-report.txt << EOF
n8n Enhanced Health Check Report
===============================

Timestamp: $timestamp
URL: $url
Status: $status

Summary:
- Total Checks: $TOTAL_CHECKS
- Passed: $PASSED_CHECKS
- Warnings: $WARNING_CHECKS  
- Failed: $FAILED_CHECKS
- Success Rate: $(echo "scale=2; ($PASSED_CHECKS * 100) / $TOTAL_CHECKS" | bc -l 2>/dev/null || echo "0")%

System Information:
- Hostname: $(hostname 2>/dev/null || echo 'unknown')
- Uptime: $(uptime 2>/dev/null || echo 'unknown')
- Kernel: $(uname -r 2>/dev/null || echo 'unknown')
- Architecture: $(uname -m 2>/dev/null || echo 'unknown')

Recommendations:
$(if [[ $FAILED_CHECKS -gt 0 ]]; then echo "- Address failed health checks immediately"; fi)
$(if [[ $WARNING_CHECKS -gt 0 ]]; then echo "- Review warning conditions"; fi)
- Monitor system resources regularly
- Keep SSL certificates up to date
- Maintain Docker container health
- Ensure network connectivity is stable

For detailed results, see health-report.json
EOF
    
    log_info "Human-readable health report generated: health-report.txt"
}

# Main function
main() {
    echo "🏥 Enhanced n8n Health Check Script v2.0"
    echo "========================================"
    echo "URL: $N8N_URL"
    echo "Timeout: ${TIMEOUT}s"
    echo "Retry Count: $RETRY_COUNT"
    echo "Retry Delay: ${RETRY_DELAY}s"
    echo "Verbose: $VERBOSE"
    echo
    
    local exit_code=0
    
    if retry_health_check "$N8N_URL"; then
        generate_health_report "$N8N_URL" "healthy"
        log_success "n8n deployment is healthy!"
    else
        generate_health_report "$N8N_URL" "unhealthy"
        log_error "n8n deployment has health issues!"
        exit_code=1
    fi
    
    echo
    echo "📋 Next steps:"
    echo "1. Review the health reports: health-report.json, health-report.txt"
    echo "2. Check application logs if issues were found"
    echo "3. Verify infrastructure status in cloud console"
    echo "4. Run with --verbose for detailed debugging information"
    echo "5. Contact support if issues persist"
    
    exit $exit_code
}

# Handle command line arguments
case "${1:-}" in
    "--url")
        N8N_URL="$2"
        shift 2
        main "$@"
        ;;
    "--quick")
        RETRY_COUNT=1
        shift
        main "$@"
        ;;
    "--verbose")
        VERBOSE=true
        shift
        main "$@"
        ;;
    "--timeout")
        TIMEOUT="$2"
        shift 2
        main "$@"
        ;;
    "--help")
        echo "Usage: $0 [OPTIONS]"
        echo ""
        echo "Options:"
        echo "  --url URL        Specify the n8n URL to check (default: $N8N_URL)"
        echo "  --quick          Perform quick check with no retries"
        echo "  --verbose        Enable verbose output with debugging information"
        echo "  --timeout SEC    Set timeout for HTTP requests (default: $TIMEOUT)"
        echo "  --help           Show this help message"
        echo ""
        echo "Environment Variables:"
        echo "  N8N_URL          n8n URL to check"
        echo "  TIMEOUT          HTTP request timeout in seconds"
        echo "  RETRY_COUNT      Number of retry attempts"
        echo "  RETRY_DELAY      Delay between retries in seconds"
        echo "  VERBOSE          Enable verbose output (true/false)"
        ;;
    *)
        main "$@"
        ;;
esac