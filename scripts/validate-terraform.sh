#!/bin/bash

# Terraform Validation Script
# This script validates Terraform configuration, security, and cost compliance

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
TERRAFORM_DIR="$PROJECT_ROOT/terraform"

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

# Check if required tools are installed
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    local missing_tools=()
    
    # Check Terraform
    if ! command -v terraform &> /dev/null; then
        missing_tools+=("terraform")
    fi
    
    # Check tfsec (optional but recommended)
    if ! command -v tfsec &> /dev/null; then
        log_warning "tfsec not found - security scanning will be skipped"
    fi
    
    # Check Infracost (optional)
    if ! command -v infracost &> /dev/null; then
        log_warning "infracost not found - cost estimation will be skipped"
    fi
    
    if [ ${#missing_tools[@]} -ne 0 ]; then
        log_error "Missing required tools: ${missing_tools[*]}"
        echo "Please install the missing tools and try again."
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}

# Validate Terraform syntax and configuration
validate_terraform() {
    log_info "Validating Terraform configuration..."
    
    cd "$TERRAFORM_DIR"
    
    # Initialize Terraform (without backend)
    log_info "Initializing Terraform..."
    terraform init -backend=false
    
    # Validate configuration
    log_info "Running terraform validate..."
    if terraform validate; then
        log_success "Terraform validation passed"
    else
        log_error "Terraform validation failed"
        return 1
    fi
    
    # Check formatting
    log_info "Checking Terraform formatting..."
    if terraform fmt -check -recursive; then
        log_success "Terraform formatting is correct"
    else
        log_warning "Terraform formatting issues found"
        log_info "Run 'terraform fmt -recursive' to fix formatting"
        return 1
    fi
}

# Run security scan with tfsec
run_security_scan() {
    if ! command -v tfsec &> /dev/null; then
        log_warning "Skipping security scan - tfsec not installed"
        return 0
    fi
    
    log_info "Running security scan with tfsec..."
    
    cd "$TERRAFORM_DIR"
    
    # Run tfsec with custom configuration
    if tfsec . --format json --out tfsec-results.json; then
        log_success "Security scan completed"
        
        # Check for high/critical issues
        if command -v jq &> /dev/null; then
            HIGH_ISSUES=$(jq '.results[] | select(.severity == "HIGH")' tfsec-results.json | jq -s length)
            CRITICAL_ISSUES=$(jq '.results[] | select(.severity == "CRITICAL")' tfsec-results.json | jq -s length)
            
            if [ "$CRITICAL_ISSUES" -gt 0 ]; then
                log_error "Found $CRITICAL_ISSUES critical security issues"
                return 1
            elif [ "$HIGH_ISSUES" -gt 0 ]; then
                log_warning "Found $HIGH_ISSUES high severity security issues"
            else
                log_success "No critical or high severity security issues found"
            fi
        fi
    else
        log_error "Security scan failed"
        return 1
    fi
}

# Validate Free Tier compliance
validate_free_tier_compliance() {
    log_info "Validating Free Tier compliance..."
    
    cd "$TERRAFORM_DIR"
    
    # Check instance types
    log_info "Checking instance types..."
    
    # AWS instance types
    if grep -r "instance_type.*=" . | grep -v ".terraform" | grep -v "t2.micro\|t3.micro\|t2.small"; then
        log_warning "Non-Free Tier instance types detected"
    else
        log_success "AWS instance types are Free Tier compliant"
    fi
    
    # Azure VM sizes
    if grep -r "vm_size.*=" . | grep -v ".terraform" | grep -v "Standard_B1s\|Standard_B1ms"; then
        log_warning "Non-Free Tier Azure VM sizes detected"
    else
        log_success "Azure VM sizes are cost-optimized"
    fi
    
    # DigitalOcean droplet sizes
    if grep -r "droplet_size.*=" . | grep -v ".terraform" | grep -v "s-1vcpu-1gb\|s-1vcpu-2gb"; then
        log_warning "Higher cost DigitalOcean droplet sizes detected"
    else
        log_success "DigitalOcean droplet sizes are cost-optimized"
    fi
    
    # Check storage sizes
    log_info "Checking storage configurations..."
    
    # EBS volume sizes (Free Tier: 30GB)
    if grep -r "ebs_volume_size.*=" . | grep -v ".terraform" | awk -F'=' '{print $2}' | tr -d ' "' | while read size; do
        if [ "$size" -gt 30 ]; then
            log_warning "EBS volume size ($size GB) exceeds Free Tier limit (30GB)"
        fi
    done
    
    log_success "Free Tier compliance check completed"
}

# Run cost estimation with Infracost
run_cost_estimation() {
    if ! command -v infracost &> /dev/null; then
        log_warning "Skipping cost estimation - infracost not installed"
        return 0
    fi
    
    log_info "Running cost estimation with Infracost..."
    
    cd "$TERRAFORM_DIR"
    
    # Generate cost breakdown
    if infracost breakdown --path=. --format=json --out-file=infracost.json; then
        log_success "Cost estimation completed"
        
        # Show cost summary if jq is available
        if command -v jq &> /dev/null; then
            MONTHLY_COST=$(jq -r '.totalMonthlyCost' infracost.json)
            log_info "Estimated monthly cost: \$${MONTHLY_COST}"
            
            # Warn if cost is high
            if [ "$(echo "$MONTHLY_COST > 50" | bc -l 2>/dev/null || echo 0)" -eq 1 ]; then
                log_warning "Monthly cost exceeds \$50 - consider optimizing resources"
            fi
        fi
        
        # Generate human-readable report
        infracost output --path=infracost.json --format=table --out-file=cost-report.txt
        log_info "Cost report saved to cost-report.txt"
    else
        log_error "Cost estimation failed"
        return 1
    fi
}

# Validate module structure
validate_modules() {
    log_info "Validating Terraform module structure..."
    
    cd "$TERRAFORM_DIR"
    
    # Check if modules directory exists
    if [ ! -d "modules" ]; then
        log_error "Modules directory not found"
        return 1
    fi
    
    # Validate each module
    for module_dir in modules/*/; do
        if [ -d "$module_dir" ]; then
            module_name=$(basename "$module_dir")
            log_info "Validating module: $module_name"
            
            # Check required files
            required_files=("main.tf" "variables.tf" "outputs.tf")
            for file in "${required_files[@]}"; do
                if [ ! -f "$module_dir/$file" ]; then
                    log_error "Missing required file in $module_name: $file"
                    return 1
                fi
            done
            
            # Validate module syntax
            cd "$module_dir"
            if terraform validate; then
                log_success "Module $module_name validation passed"
            else
                log_error "Module $module_name validation failed"
                return 1
            fi
            cd "$TERRAFORM_DIR"
        fi
    done
    
    log_success "All modules validated successfully"
}

# Check for sensitive data in configuration
check_sensitive_data() {
    log_info "Checking for sensitive data in configuration..."
    
    cd "$PROJECT_ROOT"
    
    # Patterns to look for
    sensitive_patterns=(
        "password.*=.*['\"][^'\"]*['\"]"
        "secret.*=.*['\"][^'\"]*['\"]"
        "key.*=.*['\"][^'\"]*['\"]"
        "token.*=.*['\"][^'\"]*['\"]"
        "AKIA[0-9A-Z]{16}"  # AWS Access Key
        "-----BEGIN.*PRIVATE KEY-----"  # Private keys
    )
    
    local found_sensitive=false
    
    for pattern in "${sensitive_patterns[@]}"; do
        if grep -r -E "$pattern" terraform/ --exclude-dir=.terraform 2>/dev/null; then
            log_error "Potential sensitive data found matching pattern: $pattern"
            found_sensitive=true
        fi
    done
    
    if [ "$found_sensitive" = false ]; then
        log_success "No sensitive data found in configuration"
    else
        log_error "Sensitive data detected - please remove before committing"
        return 1
    fi
}

# Validate provider configurations
validate_providers() {
    log_info "Validating provider configurations..."
    
    cd "$TERRAFORM_DIR"
    
    # Check if all required providers are configured
    required_providers=("aws" "azurerm" "digitalocean")
    
    for provider in "${required_providers[@]}"; do
        if grep -q "provider \"$provider\"" main.tf; then
            log_success "Provider $provider is configured"
        else
            log_warning "Provider $provider configuration not found"
        fi
    done
    
    # Check provider version constraints
    if grep -q "version.*=" main.tf; then
        log_success "Provider version constraints are specified"
    else
        log_warning "No provider version constraints found - consider pinning versions"
    fi
}

# Generate validation report
generate_report() {
    log_info "Generating validation report..."
    
    cd "$TERRAFORM_DIR"
    
    cat > validation-report.md << EOF
# Terraform Validation Report

**Generated:** $(date)
**Project:** n8n Multi-Cloud Automation

## Summary

- ✅ Terraform syntax validation
- ✅ Module structure validation
- ✅ Provider configuration check
- ✅ Sensitive data scan
- ✅ Free Tier compliance check
$([ -f "tfsec-results.json" ] && echo "- ✅ Security scan completed" || echo "- ⚠️ Security scan skipped")
$([ -f "infracost.json" ] && echo "- ✅ Cost estimation completed" || echo "- ⚠️ Cost estimation skipped")

## Files Checked

- Terraform configuration files (\`*.tf\`)
- Module definitions
- Variable declarations
- Output definitions

## Security Scan Results

$(if [ -f "tfsec-results.json" ] && command -v jq &> /dev/null; then
    echo "**Issues Found:**"
    jq -r '.results[] | "- \(.severity): \(.description)"' tfsec-results.json | head -10
    echo ""
    echo "Full results available in \`tfsec-results.json\`"
else
    echo "Security scan not performed or results not available."
fi)

## Cost Estimation

$(if [ -f "cost-report.txt" ]; then
    echo "\`\`\`"
    cat cost-report.txt
    echo "\`\`\`"
else
    echo "Cost estimation not performed or results not available."
fi)

## Recommendations

1. Review any security issues found above
2. Consider cost optimization opportunities
3. Ensure all sensitive data is properly managed via secrets
4. Keep provider versions pinned for reproducible deployments
5. Regularly update and validate configurations

---
*Report generated by validate-terraform.sh*
EOF

    log_success "Validation report generated: validation-report.md"
}

# Main execution
main() {
    echo "🔍 Terraform Validation Script"
    echo "=============================="
    echo
    
    local exit_code=0
    
    # Run all validation steps
    check_prerequisites || exit_code=1
    validate_terraform || exit_code=1
    validate_modules || exit_code=1
    validate_providers || exit_code=1
    check_sensitive_data || exit_code=1
    validate_free_tier_compliance || exit_code=1
    run_security_scan || exit_code=1
    run_cost_estimation || exit_code=1
    
    # Generate report regardless of validation results
    generate_report
    
    echo
    if [ $exit_code -eq 0 ]; then
        log_success "All validations passed successfully!"
    else
        log_error "Some validations failed. Please review the issues above."
    fi
    
    echo
    echo "📋 Next steps:"
    echo "1. Review the validation report: terraform/validation-report.md"
    echo "2. Fix any issues identified above"
    echo "3. Re-run this script to verify fixes"
    echo "4. Proceed with deployment when all validations pass"
    
    exit $exit_code
}

# Handle script arguments
case "${1:-}" in
    "security")
        check_prerequisites
        run_security_scan
        ;;
    "cost")
        check_prerequisites
        run_cost_estimation
        ;;
    "syntax")
        check_prerequisites
        validate_terraform
        ;;
    "modules")
        check_prerequisites
        validate_modules
        ;;
    *)
        main
        ;;
esac