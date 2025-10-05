# 🚀 n8n Multi-Cloud Automation Platform

[![Terraform](https://img.shields.io/badge/Terraform-1.0+-623CE4?logo=terraform&logoColor=white)](https://terraform.io)
[![AWS](https://img.shields.io/badge/AWS-Free%20Tier-FF9900?logo=amazon-aws&logoColor=white)](https://aws.amazon.com)
[![Azure](https://img.shields.io/badge/Azure-Supported-0078D4?logo=microsoft-azure&logoColor=white)](https://azure.microsoft.com)
[![DigitalOcean](https://img.shields.io/badge/DigitalOcean-Supported-0080FF?logo=digitalocean&logoColor=white)](https://digitalocean.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

A complete Infrastructure-as-Code solution for deploying n8n workflow automation platform across **AWS, Azure, and DigitalOcean** with enterprise-grade monitoring, security, and automated backups.

> **🎯 Deploy production-ready n8n in 5 minutes with automated SSL, monitoring, and backups!**

## ✨ Key Highlights

| Feature | Description | Status |
|---------|-------------|--------|
| 🌍 **Multi-Cloud** | Deploy on AWS, Azure, or DigitalOcean | ✅ Ready |
| 🚀 **One-Click Deploy** | Complete infrastructure in 5-10 minutes | ✅ Ready |
| 💰 **Cost Optimized** | Free Tier eligible (~$5-6/month) | ✅ Ready |
| 🔒 **Enterprise Security** | SSL, encryption, secure networking | ✅ Ready |
| 📊 **Full Monitoring** | CloudWatch dashboards & alerts | ✅ Ready |
| 🔄 **Auto Backups** | Daily/weekly with retention policies | ✅ Ready |

## 🚀 Features

- **🏗️ Infrastructure as Code**: Multi-cloud Terraform configuration (AWS, Azure, DigitalOcean)
- **🚀 Streamlined CI/CD**: GitHub Actions workflows for automated deployment
- **🔒 Security First**: Comprehensive security scanning and compliance
- **💰 Cost Optimized**: Free Tier compliance with cost monitoring
- **🔐 SSL Certificates**: Automatic SSL certificate management with Let's Encrypt
- **🌐 Domain Management**: Route53 integration for custom domain setup
- **🐳 Containerized**: Docker Compose with n8n, Traefik, and monitoring
- **📊 Monitoring**: Health checks, backups, and operational maintenance
- **🔍 Validation**: Automated testing, security scanning, and quality checks

## 📋 Prerequisites

- AWS Account with Free Tier access
- Domain name (can be purchased through Route53)
- GitHub account for CI/CD
- Local development environment with:
  - Terraform >= 1.0
  - Docker and Docker Compose
  - AWS CLI configured

## 🏗️ Architecture

```
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────┐
│   GitHub Repo   │───▶│  GitHub Actions  │───▶│   AWS Cloud     │
│                 │    │                  │    │                 │
│ • Terraform     │    │ • terraform plan │    │ • EC2 Instance  │
│ • Docker Config │    │ • terraform apply│    │ • Route53 DNS   │
│ • Workflows     │    │ • Deploy         │    │ • Security Groups│
└─────────────────┘    └──────────────────┘    └─────────────────┘
                                                         │
                                                         ▼
                                               ┌─────────────────┐
                                               │ Docker Services │
                                               │                 │
                                               │ • n8n Container │
                                               │ • Traefik Proxy│
                                               │ • SSL Certs    │
                                               └─────────────────┘
```

## 🚀 Quick Start

### 1. Clone and Setup

```bash
git clone https://github.com/muhammadzubair220/n8n-multicloud-automation.git
cd n8n-multicloud-automation
cp .env.example .env
```

### 2. Configure Environment

Edit `.env` file with your settings:

```bash
DOMAIN=yourdomain.com
SUBDOMAIN=n8n
AWS_REGION=us-east-1
INSTANCE_TYPE=t2.micro
LETSENCRYPT_EMAIL=your-email@domain.com
```

### 3. Setup GitHub Secrets

Add these secrets to your GitHub repository:

- `AWS_ACCESS_KEY_ID`: Your AWS access key
- `AWS_SECRET_ACCESS_KEY`: Your AWS secret key
- `TF_VAR_domain_name`: Your domain name
- `TF_VAR_letsencrypt_email`: Your email for Let's Encrypt

### 4. Deploy Infrastructure

Push to main branch or manually trigger the deployment workflow:

```bash
git add .
git commit -m "Initial deployment"
git push origin main
```

### 5. Access n8n

After deployment completes, access your n8n instance at:
`https://n8n.yourdomain.com`

## 🌟 Live Demo

Check out the live demo deployment:
- **Demo URL**: `https://n8n.n8m.click` (when deployed)
- **Monitoring Dashboard**: Available via CloudWatch
- **Backup System**: Automated daily backups to S3

## 📁 Project Structure

```
├── terraform/              # Terraform infrastructure code
│   ├── main.tf             # Main configuration
│   ├── variables.tf        # Input variables
│   ├── outputs.tf          # Output values
│   └── modules/            # Terraform modules
├── docker/                 # Docker configuration
│   ├── docker-compose.yml  # Services definition
│   └── traefik/           # Traefik configuration
├── .github/workflows/      # GitHub Actions workflows
├── scripts/               # Utility scripts
├── docs/                  # Documentation
└── .env.example          # Environment template
```

## 🔧 Configuration

### Environment Variables

| Variable | Description | Default | Required |
|----------|-------------|---------|----------|
| `DOMAIN` | Your domain name | - | ✅ |
| `SUBDOMAIN` | Subdomain for n8n | `n8n` | ❌ |
| `AWS_REGION` | AWS region | `us-east-1` | ❌ |
| `INSTANCE_TYPE` | EC2 instance type | `t2.micro` | ❌ |
| `LETSENCRYPT_EMAIL` | Email for SSL certificates | - | ✅ |

### AWS Free Tier Limits

This project is designed to stay within AWS Free Tier limits:

- **EC2**: t2.micro instance (750 hours/month)
- **EBS**: 30GB General Purpose SSD storage
- **Data Transfer**: 15GB outbound per month
- **Route53**: $0.50 per hosted zone per month

## 🛠️ Development

### Local Testing

Test Docker Compose configuration locally:

```bash
docker-compose -f docker/docker-compose.yml up -d
```

### Terraform Planning

Run Terraform plan locally:

```bash
cd terraform
terraform init
terraform plan
```

## 📚 Documentation

- [🚀 Deployment Guide](docs/DEPLOYMENT.md) - Complete setup and deployment instructions
- [🏗️ Architecture Guide](docs/ARCHITECTURE.md) - System design and technical architecture
- [🌐 Multi-Cloud Guide](docs/MULTI-CLOUD.md) - Deploy across AWS, Azure, and DigitalOcean
- [🔒 Security Guide](docs/SECURITY.md) - Security best practices and hardening
- [🔧 Troubleshooting Guide](docs/TROUBLESHOOTING.md) - Common issues and solutions

## 🔒 Security

- **SSH Authentication**: Key-based authentication only (no passwords)
- **Network Security**: Security groups with minimal required access
- **SSL/TLS**: HTTPS-only with automatic Let's Encrypt certificates
- **Encryption**: Encrypted EBS volumes and backup storage
- **Updates**: Regular security updates via latest AMI
- **Monitoring**: CloudWatch alarms for security events

## 💰 Cost Monitoring

**Estimated Monthly Cost**: ~$5-6 USD (with Free Tier)

Monitor your AWS costs:

1. **Billing Alerts**: Set up in AWS Console
2. **Cost Explorer**: Review monthly usage patterns
3. **Free Tier Alerts**: Monitor Free Tier usage limits
4. **Resource Tagging**: All resources tagged for cost tracking

### Cost Breakdown:
- **EC2 t2.micro**: Free Tier eligible (750 hours/month)
- **EBS 30GB**: ~$3/month
- **Elastic IP**: Free when attached
- **Route53**: ~$0.50/month per hosted zone
- **CloudWatch**: Free Tier eligible
- **S3 Backups**: ~$1-2/month

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🆘 Support

- Check [Troubleshooting Guide](docs/TROUBLESHOOTING.md)
- Review [GitHub Issues](../../issues)
- Consult [n8n Documentation](https://docs.n8n.io/)

---

**⚠️ Important**: This setup is designed for development and small-scale production use. For enterprise deployments, consider additional security hardening, monitoring, and backup strategies.