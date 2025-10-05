# 🚀 Deployment Guide

This comprehensive guide walks you through deploying n8n on your chosen cloud provider using our multi-cloud automation solution.

## 📋 Prerequisites

### Required Accounts
- **GitHub account** with repository access
- **Domain name** (can be purchased through Route53, Namecheap, etc.)
- **Cloud provider account** (choose one):
  - AWS account with billing enabled
  - Azure subscription
  - DigitalOcean account

### Required Tools (for local development)
- **Git** - Version control
- **Terraform** >= 1.0 - Infrastructure as Code
- **Docker** & **Docker Compose** - Containerization
- **SSH client** - Server access

## 🎯 Quick Start (5 Minutes)

### 1. Fork and Clone Repository
```bash
# Fork the repository on GitHub, then clone
git clone https://github.com/YOUR_USERNAME/n8n-multicloud-automation.git
cd n8n-multicloud-automation
```

### 2. Choose Your Cloud Provider
Edit `terraform/terraform.tfvars`:
```hcl
# Required settings
domain_name = "yourdomain.com"
letsencrypt_email = "admin@yourdomain.com"
cloud_provider = "aws"  # or "azure" or "digitalocean"
```

### 3. Configure GitHub Secrets
Go to your GitHub repository → Settings → Secrets and variables → Actions

Add required secrets for your chosen provider:

**AWS:**
```
AWS_ACCESS_KEY_ID=AKIA...
AWS_SECRET_ACCESS_KEY=...
TF_VAR_DOMAIN_NAME=yourdomain.com
TF_VAR_LETSENCRYPT_EMAIL=admin@yourdomain.com
```

**Azure:**
```
AZURE_CREDENTIALS={"clientId":"...","clientSecret":"...","subscriptionId":"...","tenantId":"..."}
TF_VAR_DOMAIN_NAME=yourdomain.com
TF_VAR_LETSENCRYPT_EMAIL=admin@yourdomain.com
```

**DigitalOcean:**
```
DIGITALOCEAN_TOKEN=dop_v1_...
TF_VAR_DOMAIN_NAME=yourdomain.com
TF_VAR_LETSENCRYPT_EMAIL=admin@yourdomain.com
```

### 4. Deploy Infrastructure
```bash
# Push to main branch to trigger deployment
git add .
git commit -m "Initial deployment configuration"
git push origin main
```

### 5. Access Your n8n Instance
After deployment completes (5-10 minutes):
- Visit `https://n8n.yourdomain.com`
- Complete n8n setup wizard
- Start building workflows!

## 🔧 Detailed Setup

### Step 1: Domain Configuration

#### Option A: Use Route53 (Recommended for AWS)
1. The deployment will automatically create a Route53 hosted zone
2. Update your domain's nameservers to use Route53
3. DNS propagation takes 24-48 hours

#### Option B: Use External DNS Provider
1. Create an A record pointing `n8n.yourdomain.com` to your server IP
2. The deployment outputs will show the server IP address
3. Update DNS after deployment completes

### Step 2: Cloud Provider Setup

#### AWS Setup
```bash
# Install AWS CLI
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
sudo ./aws/install

# Configure credentials
aws configure
# Enter your Access Key ID, Secret Access Key, and region
```

**Required AWS Permissions:**
- EC2 (instances, security groups, key pairs)
- Route53 (hosted zones, records)
- S3 (for Terraform state)
- DynamoDB (for state locking)

#### Azure Setup
```bash
# Install Azure CLI
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash

# Login to Azure
az login

# Create service principal for GitHub Actions
az ad sp create-for-rbac --name "n8n-github-actions" --role contributor \
  --scopes /subscriptions/YOUR_SUBSCRIPTION_ID --sdk-auth
```

#### DigitalOcean Setup
1. Go to DigitalOcean Control Panel → API → Tokens
2. Generate a new Personal Access Token
3. Copy the token for GitHub Secrets

### Step 3: Terraform Backend Setup

#### For AWS (Recommended)
```bash
# Run the backend setup script
./scripts/setup-backend.sh
```

This creates:
- S3 bucket for Terraform state
- DynamoDB table for state locking
- Proper encryption and versioning

#### Manual Backend Setup
```bash
# Create S3 bucket
aws s3 mb s3://your-terraform-state-bucket

# Create DynamoDB table
aws dynamodb create-table \
  --table-name terraform-state-lock \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5
```

### Step 4: GitHub Actions Configuration

#### Required Secrets
Add these to GitHub repository settings:

**Common Secrets:**
```
TF_STATE_BUCKET=your-terraform-state-bucket
TF_STATE_DYNAMODB_TABLE=terraform-state-lock
TF_VAR_DOMAIN_NAME=yourdomain.com
TF_VAR_LETSENCRYPT_EMAIL=admin@yourdomain.com
SSH_PRIVATE_KEY=-----BEGIN OPENSSH PRIVATE KEY-----...
```

**Cloud-Specific Secrets:**
See the Quick Start section above for provider-specific secrets.

#### Optional Variables
```
AWS_REGION=us-east-1
AZURE_REGION=East US
DO_REGION=nyc1
SSH_CIDR=0.0.0.0/0
INFRACOST_API_KEY=ico-...  # For cost estimation
```

### Step 5: Environment Configuration

#### Production Environment
```hcl
# terraform/terraform.tfvars
cloud_provider = "aws"
environment = "production"
instance_type = "t2.micro"  # AWS
# azure_vm_size = "Standard_B1s"  # Azure
# do_droplet_size = "s-1vcpu-1gb"  # DigitalOcean
```

#### Staging Environment (Optional)
```hcl
# terraform/terraform-staging.tfvars
cloud_provider = "aws"
environment = "staging"
instance_name = "n8n-staging"
subdomain = "n8n-staging"
```

## 🌐 Multi-Cloud Deployment

### Deploy to Multiple Providers
You can deploy to multiple cloud providers simultaneously:

```yaml
# .github/workflows/multi-deploy.yml
strategy:
  matrix:
    cloud_provider: [aws, azure, digitalocean]
```

### Provider-Specific Configurations

#### AWS Configuration
```hcl
cloud_provider = "aws"
aws_region = "us-east-1"
instance_type = "t2.micro"
ebs_volume_size = 30
```

**Cost:** ~$8-15/month (Free Tier eligible)

#### Azure Configuration
```hcl
cloud_provider = "azure"
azure_region = "East US"
azure_vm_size = "Standard_B1s"
azure_disk_size = 30
```

**Cost:** ~$15-25/month

#### DigitalOcean Configuration
```hcl
cloud_provider = "digitalocean"
do_region = "nyc1"
do_droplet_size = "s-1vcpu-1gb"
do_volume_size = 25
```

**Cost:** ~$6-12/month

## 🔒 Security Configuration

### SSH Access
```hcl
# Restrict SSH to your IP
ssh_cidr = "YOUR_IP/32"

# Or allow from office network
ssh_cidr = "203.0.113.0/24"
```

### SSL Certificates
- Automatic Let's Encrypt certificates
- HTTP to HTTPS redirect
- HSTS headers enabled
- Modern TLS configuration (TLS 1.2+)

### n8n Security
```bash
# Enable basic authentication (optional)
N8N_BASIC_AUTH_ACTIVE=true
N8N_BASIC_AUTH_USER=admin
N8N_BASIC_AUTH_PASSWORD=secure-password
```

## 📊 Monitoring and Maintenance

### Health Monitoring
```bash
# Check service status
curl -f https://n8n.yourdomain.com/healthz

# SSH to server
ssh -i keypair.pem user@server-ip

# Check Docker services
docker-compose ps
docker-compose logs -f
```

### Backup Strategy
- **Automated daily backups** via GitHub Actions
- **Cloud storage integration** (S3, Azure Blob, DO Spaces)
- **30-day retention** by default
- **Manual backup triggers** available

### Updates
- **Weekly Docker updates** via GitHub Actions
- **Security patches** applied automatically
- **Manual update triggers** available
- **Rollback capability** on failures

## 🐛 Troubleshooting

### Common Issues

#### 1. Domain Not Resolving
```bash
# Check DNS propagation
dig n8n.yourdomain.com
nslookup n8n.yourdomain.com

# Check Route53 records (AWS)
aws route53 list-resource-record-sets --hosted-zone-id Z123456789
```

#### 2. SSL Certificate Issues
```bash
# Check certificate status
curl -vI https://n8n.yourdomain.com

# Check Traefik logs
docker-compose logs traefik
```

#### 3. n8n Not Starting
```bash
# Check n8n logs
docker-compose logs n8n

# Check disk space
df -h

# Check memory usage
free -h
```

#### 4. GitHub Actions Failing
```bash
# Check workflow logs in GitHub Actions tab
# Common issues:
# - Invalid credentials
# - Terraform state conflicts
# - Resource quotas exceeded
```

### Debug Commands
```bash
# SSH to instance
ssh -i keypair.pem ec2-user@instance-ip  # AWS
ssh -i keypair.pem azureuser@instance-ip  # Azure
ssh -i keypair.pem root@instance-ip       # DigitalOcean

# Check system status
systemctl status docker
systemctl status n8n-stack

# Check Docker status
docker ps
docker-compose ps
docker system df

# Check logs
journalctl -u docker
docker-compose logs --tail=50
```

## 🔄 Migration and Scaling

### Migrate Between Providers
1. **Create backup** of current deployment
2. **Update terraform.tfvars** with new provider
3. **Deploy to new provider**
4. **Restore data** from backup
5. **Update DNS** to point to new server
6. **Destroy old infrastructure**

### Scaling Options
- **Vertical scaling:** Increase instance size
- **Horizontal scaling:** Deploy multiple instances with load balancer
- **Database scaling:** Move to managed database (RDS, Azure SQL, etc.)

### High Availability Setup
```hcl
# Example HA configuration
instance_count = 2
enable_load_balancer = true
database_type = "postgresql"
database_multi_az = true
```

## 📚 Next Steps

After successful deployment:

1. **Complete n8n setup wizard**
2. **Configure user authentication**
3. **Set up your first workflows**
4. **Configure monitoring and alerts**
5. **Set up regular backups**
6. **Review security settings**

## 🆘 Getting Help

- **GitHub Issues:** Report bugs and feature requests
- **Documentation:** Check all docs in the `/docs` folder
- **n8n Community:** [n8n Community Forum](https://community.n8n.io/)
- **Cloud Provider Support:** Use your cloud provider's support channels

## 📄 Additional Resources

- [Multi-Cloud Guide](MULTI-CLOUD.md)
- [GitHub Actions Guide](GITHUB-ACTIONS.md)
- [Architecture Guide](ARCHITECTURE.md)
- [Security Guide](SECURITY.md)
- [Troubleshooting Guide](TROUBLESHOOTING.md)