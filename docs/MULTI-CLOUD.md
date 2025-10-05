# Multi-Cloud Deployment Guide

This guide explains how to deploy n8n on different cloud providers using the same Terraform configuration.

## Supported Cloud Providers

- **AWS** - Amazon Web Services (default)
- **Azure** - Microsoft Azure
- **DigitalOcean** - DigitalOcean Cloud

## Quick Start

### 1. Choose Your Cloud Provider

Set the `cloud_provider` variable in your `terraform.tfvars` file:

```hcl
# For AWS (default)
cloud_provider = "aws"

# For Azure
cloud_provider = "azure"

# For DigitalOcean
cloud_provider = "digitalocean"
```

### 2. Configure Provider-Specific Settings

#### AWS Configuration

```hcl
cloud_provider = "aws"
aws_region = "us-east-1"
instance_type = "t2.micro"
ebs_volume_size = 30
```

**Prerequisites:**
- AWS CLI configured with credentials
- AWS account with appropriate permissions

**Cost:** ~$8-15/month (Free Tier eligible for first 12 months)

#### Azure Configuration

```hcl
cloud_provider = "azure"
azure_region = "East US"
azure_vm_size = "Standard_B1s"
azure_disk_size = 30
```

**Prerequisites:**
- Azure CLI installed and authenticated
- Azure subscription

**Cost:** ~$15-25/month

#### DigitalOcean Configuration

```hcl
cloud_provider = "digitalocean"
do_region = "nyc1"
do_droplet_size = "s-1vcpu-1gb"
do_volume_size = 25
```

**Prerequisites:**
- DigitalOcean account
- `DIGITALOCEAN_TOKEN` environment variable set

**Cost:** ~$6-12/month

## Provider Authentication

### AWS
```bash
# Configure AWS CLI
aws configure

# Or set environment variables
export AWS_ACCESS_KEY_ID="your-access-key"
export AWS_SECRET_ACCESS_KEY="your-secret-key"
export AWS_DEFAULT_REGION="us-east-1"
```

### Azure
```bash
# Login to Azure
az login

# Or use service principal
export ARM_CLIENT_ID="your-client-id"
export ARM_CLIENT_SECRET="your-client-secret"
export ARM_SUBSCRIPTION_ID="your-subscription-id"
export ARM_TENANT_ID="your-tenant-id"
```

### DigitalOcean
```bash
# Set API token
export DIGITALOCEAN_TOKEN="your-api-token"
```

## Instance Sizes and Costs

### AWS
| Instance Type | vCPUs | RAM | Storage | Cost/Month* |
|---------------|-------|-----|---------|-------------|
| t2.micro      | 1     | 1GB | 30GB    | $8.50       |
| t2.small      | 1     | 2GB | 30GB    | $17.00      |
| t3.micro      | 2     | 1GB | 30GB    | $7.50       |

### Azure
| VM Size       | vCPUs | RAM | Storage | Cost/Month* |
|---------------|-------|-----|---------|-------------|
| Standard_B1s  | 1     | 1GB | 30GB    | $15.00      |
| Standard_B1ms | 1     | 2GB | 30GB    | $30.00      |
| Standard_B2s  | 2     | 4GB | 30GB    | $60.00      |

### DigitalOcean
| Droplet Size  | vCPUs | RAM | Storage | Cost/Month* |
|---------------|-------|-----|---------|-------------|
| s-1vcpu-1gb   | 1     | 1GB | 25GB    | $6.00       |
| s-1vcpu-2gb   | 1     | 2GB | 50GB    | $12.00      |
| s-2vcpu-2gb   | 2     | 2GB | 60GB    | $18.00      |

*Costs are approximate and may vary by region

## Regional Availability

### AWS Regions
- `us-east-1` (N. Virginia) - Default, lowest cost
- `us-west-2` (Oregon)
- `eu-west-1` (Ireland)
- `ap-southeast-1` (Singapore)

### Azure Regions
- `East US` - Default
- `West US 2`
- `West Europe`
- `Southeast Asia`

### DigitalOcean Regions
- `nyc1` (New York) - Default
- `sfo3` (San Francisco)
- `ams3` (Amsterdam)
- `sgp1` (Singapore)

## Migration Between Providers

To migrate from one provider to another:

1. **Backup your data:**
   ```bash
   # SSH into current server
   ssh -i n8n-keypair.pem user@current-server-ip
   
   # Create backup
   sudo tar -czf n8n-backup.tar.gz /opt/n8n/data
   ```

2. **Update configuration:**
   ```hcl
   # Change cloud provider in terraform.tfvars
   cloud_provider = "new-provider"
   ```

3. **Deploy new infrastructure:**
   ```bash
   terraform plan
   terraform apply
   ```

4. **Restore data:**
   ```bash
   # Copy backup to new server
   scp n8n-backup.tar.gz user@new-server-ip:/tmp/
   
   # SSH into new server and restore
   ssh -i n8n-keypair.pem user@new-server-ip
   sudo tar -xzf /tmp/n8n-backup.tar.gz -C /
   ```

5. **Update DNS:**
   The Route53 configuration will automatically update to point to the new server.

## Troubleshooting

### Common Issues

1. **Provider Authentication Errors**
   - Verify credentials are correctly configured
   - Check environment variables
   - Ensure proper permissions/subscriptions

2. **Resource Quota Limits**
   - AWS: Check service quotas in AWS Console
   - Azure: Verify subscription limits
   - DigitalOcean: Check account limits

3. **Region Availability**
   - Some instance types may not be available in all regions
   - Try alternative regions if deployment fails

### Provider-Specific Troubleshooting

#### AWS
```bash
# Check AWS credentials
aws sts get-caller-identity

# Verify region availability
aws ec2 describe-availability-zones --region us-east-1
```

#### Azure
```bash
# Check Azure login
az account show

# List available VM sizes
az vm list-sizes --location "East US"
```

#### DigitalOcean
```bash
# Check API token
curl -X GET "https://api.digitalocean.com/v2/account" \
  -H "Authorization: Bearer $DIGITALOCEAN_TOKEN"

# List available sizes
doctl compute size list
```

## Best Practices

1. **Cost Optimization**
   - Use smallest instance size that meets your needs
   - Monitor usage and scale as needed
   - Consider reserved instances for long-term deployments

2. **Security**
   - Restrict SSH access to specific IP ranges
   - Use strong SSH keys
   - Enable cloud provider security features

3. **Backup Strategy**
   - Regular automated backups of n8n data
   - Test restore procedures
   - Consider cross-region backup storage

4. **Monitoring**
   - Set up billing alerts
   - Monitor resource utilization
   - Configure health checks

## Support

For provider-specific issues:
- **AWS**: AWS Support, AWS Documentation
- **Azure**: Azure Support, Microsoft Docs
- **DigitalOcean**: DigitalOcean Support, Community Tutorials