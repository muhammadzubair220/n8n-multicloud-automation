# 🔒 Security Guide

This document outlines the security measures, best practices, and configurations implemented in the n8n multi-cloud automation solution.

## 🛡️ Security Overview

The security architecture follows a defense-in-depth approach with multiple layers of protection:

1. **Network Security** - Firewalls, security groups, network segmentation
2. **Transport Security** - TLS encryption, secure protocols
3. **Application Security** - Authentication, authorization, secure configuration
4. **Data Security** - Encryption at rest and in transit, secure backups
5. **Operational Security** - Secure CI/CD, secret management, monitoring

## 🌐 Network Security

### Firewall Configuration

#### AWS Security Groups
```hcl
resource "aws_security_group" "n8n_sg" {
  # SSH access (restrict to your IP)
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_cidr]  # Default: 0.0.0.0/0 (change this!)
  }
  
  # HTTP (for Let's Encrypt challenges)
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  
  # HTTPS
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  
  # All outbound traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
```

#### Recommended SSH Restrictions
```hcl
# Restrict SSH to your office IP
ssh_cidr = "203.0.113.0/32"

# Or your office network
ssh_cidr = "203.0.113.0/24"

# Multiple IPs (use security group rules)
ssh_allowed_ips = [
  "203.0.113.1/32",
  "198.51.100.1/32"
]
```

### Network Segmentation

#### VPC Configuration (AWS)
```hcl
# Use dedicated VPC for production
resource "aws_vpc" "n8n_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  
  tags = {
    Name = "n8n-vpc"
  }
}

# Private subnet for database (future enhancement)
resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.n8n_vpc.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = data.aws_availability_zones.available.names[0]
  
  tags = {
    Name = "n8n-private-subnet"
  }
}
```

## 🔐 Transport Security

### TLS Configuration

#### Traefik TLS Settings
```yaml
# traefik/traefik.yml
tls:
  options:
    default:
      sslProtocols:
        - "TLSv1.2"
        - "TLSv1.3"
      cipherSuites:
        - "TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384"
        - "TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305"
        - "TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256"
      curvePreferences:
        - "CurveP521"
        - "CurveP384"
      minVersion: "VersionTLS12"
```

#### Security Headers
```yaml
# traefik/dynamic.yml
http:
  middlewares:
    security-headers:
      headers:
        customResponseHeaders:
          X-Frame-Options: "DENY"
          X-Content-Type-Options: "nosniff"
          X-XSS-Protection: "1; mode=block"
          Referrer-Policy: "strict-origin-when-cross-origin"
          Strict-Transport-Security: "max-age=31536000; includeSubDomains; preload"
          Content-Security-Policy: "default-src 'self'; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline';"
```

### Certificate Management

#### Let's Encrypt Configuration
```yaml
certificatesResolvers:
  letsencrypt:
    acme:
      email: ${LETSENCRYPT_EMAIL}
      storage: /letsencrypt/acme.json
      keyType: EC256  # Use ECDSA keys for better performance
      httpChallenge:
        entryPoint: web
```

#### Certificate Monitoring
```bash
# Check certificate expiry
openssl s_client -connect n8n.yourdomain.com:443 -servername n8n.yourdomain.com 2>/dev/null | \
  openssl x509 -noout -dates

# Automated monitoring (add to cron)
#!/bin/bash
DOMAIN="n8n.yourdomain.com"
EXPIRY=$(echo | openssl s_client -connect $DOMAIN:443 -servername $DOMAIN 2>/dev/null | \
         openssl x509 -noout -enddate | cut -d= -f2)
EXPIRY_EPOCH=$(date -d "$EXPIRY" +%s)
CURRENT_EPOCH=$(date +%s)
DAYS_LEFT=$(( ($EXPIRY_EPOCH - $CURRENT_EPOCH) / 86400 ))

if [ $DAYS_LEFT -lt 30 ]; then
  echo "Certificate expires in $DAYS_LEFT days!"
fi
```

## 🔑 Authentication and Authorization

### n8n Authentication

#### Basic Authentication (Optional)
```bash
# Enable basic auth for additional security
N8N_BASIC_AUTH_ACTIVE=true
N8N_BASIC_AUTH_USER=admin
N8N_BASIC_AUTH_PASSWORD=$(openssl rand -base64 32)
```

#### User Management
```bash
# n8n user setup (via web interface)
# 1. Navigate to https://n8n.yourdomain.com
# 2. Complete setup wizard
# 3. Create admin user with strong password
# 4. Configure additional users as needed
```

### SSH Key Management

#### Generate Secure SSH Keys
```bash
# Generate ED25519 key (recommended)
ssh-keygen -t ed25519 -C "n8n-server-$(date +%Y%m%d)"

# Or RSA 4096-bit key
ssh-keygen -t rsa -b 4096 -C "n8n-server-$(date +%Y%m%d)"

# Set proper permissions
chmod 600 ~/.ssh/id_ed25519
chmod 644 ~/.ssh/id_ed25519.pub
```

#### SSH Hardening
```bash
# /etc/ssh/sshd_config (applied via user-data)
Protocol 2
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
AuthorizedKeysFile .ssh/authorized_keys
PermitEmptyPasswords no
ChallengeResponseAuthentication no
UsePAM yes
X11Forwarding no
PrintMotd no
ClientAliveInterval 300
ClientAliveCountMax 2
MaxAuthTries 3
MaxSessions 2
```

## 💾 Data Security

### Encryption at Rest

#### EBS Volume Encryption (AWS)
```hcl
resource "aws_ebs_volume" "n8n_data" {
  availability_zone = aws_instance.n8n_server.availability_zone
  size              = var.ebs_volume_size
  type              = "gp2"
  encrypted         = true  # Always encrypt data volumes
  
  tags = {
    Name = "${var.instance_name}-data"
  }
}
```

#### Database Encryption
```bash
# n8n uses SQLite with file-level encryption
# Ensure the underlying filesystem is encrypted
# EBS encryption provides this automatically
```

### Backup Security

#### Encrypted Backups
```bash
# Backup with encryption
tar -czf - /opt/n8n/data | \
  gpg --symmetric --cipher-algo AES256 --compress-algo 1 --s2k-mode 3 \
      --s2k-digest-algo SHA512 --s2k-count 65536 \
      --output n8n_backup_$(date +%Y%m%d).tar.gz.gpg

# Restore encrypted backup
gpg --decrypt n8n_backup_20231201.tar.gz.gpg | tar -xzf - -C /opt/n8n/data
```

#### S3 Backup Security
```hcl
resource "aws_s3_bucket" "backups" {
  bucket = "n8n-backups-${random_id.bucket_suffix.hex}"
  
  # Enable versioning
  versioning {
    enabled = true
  }
  
  # Server-side encryption
  server_side_encryption_configuration {
    rule {
      apply_server_side_encryption_by_default {
        sse_algorithm = "AES256"
      }
    }
  }
  
  # Block public access
  public_access_block {
    block_public_acls       = true
    block_public_policy     = true
    ignore_public_acls      = true
    restrict_public_buckets = true
  }
}
```

## 🔐 Secret Management

### GitHub Secrets

#### Required Secrets
```bash
# Cloud provider credentials
AWS_ACCESS_KEY_ID=AKIA...
AWS_SECRET_ACCESS_KEY=...
AZURE_CREDENTIALS={"clientId":"..."}
DIGITALOCEAN_TOKEN=dop_v1_...

# Application secrets
TF_VAR_DOMAIN_NAME=yourdomain.com
TF_VAR_LETSENCRYPT_EMAIL=admin@yourdomain.com
SSH_PRIVATE_KEY=-----BEGIN OPENSSH PRIVATE KEY-----

# Optional secrets
INFRACOST_API_KEY=ico-...
BACKUP_ENCRYPTION_KEY=...
```

#### Secret Rotation
```bash
# Rotate secrets regularly (quarterly recommended)
# 1. Generate new credentials in cloud provider
# 2. Update GitHub secrets
# 3. Test deployment
# 4. Revoke old credentials
```

### Environment Variables

#### Secure Environment Configuration
```bash
# .env file security
chmod 600 /opt/n8n/.env
chown root:root /opt/n8n/.env

# Generate secure encryption key
N8N_ENCRYPTION_KEY=$(openssl rand -hex 32)

# Use strong passwords
DB_PASSWORD=$(openssl rand -base64 32)
```

## 🔍 Security Monitoring

### Log Monitoring

#### Security-Relevant Logs
```bash
# SSH access logs
tail -f /var/log/auth.log | grep ssh

# Docker container logs
docker-compose logs -f traefik | grep -E "(error|warn|fail)"

# n8n application logs
docker-compose logs -f n8n | grep -E "(error|unauthorized|failed)"

# System logs
journalctl -f -u docker
```

#### Log Aggregation
```yaml
# docker-compose.yml logging configuration
services:
  n8n:
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"
        
  traefik:
    logging:
      driver: "json-file"
      options:
        max-size: "10m"
        max-file: "3"
```

### Intrusion Detection

#### Basic Monitoring Script
```bash
#!/bin/bash
# /opt/n8n/scripts/security-monitor.sh

# Check for failed SSH attempts
FAILED_SSH=$(grep "Failed password" /var/log/auth.log | wc -l)
if [ $FAILED_SSH -gt 10 ]; then
  echo "WARNING: $FAILED_SSH failed SSH attempts detected"
fi

# Check for unusual network connections
CONNECTIONS=$(netstat -an | grep :22 | grep ESTABLISHED | wc -l)
if [ $CONNECTIONS -gt 5 ]; then
  echo "WARNING: $CONNECTIONS SSH connections active"
fi

# Check disk usage
DISK_USAGE=$(df / | awk 'NR==2 {print $5}' | sed 's/%//')
if [ $DISK_USAGE -gt 90 ]; then
  echo "WARNING: Disk usage at $DISK_USAGE%"
fi
```

## 🚨 Incident Response

### Security Incident Checklist

#### Immediate Response
1. **Isolate the system** - Block suspicious traffic
2. **Preserve evidence** - Create system snapshots
3. **Assess impact** - Check for data compromise
4. **Contain the threat** - Stop ongoing attacks
5. **Document everything** - Log all actions taken

#### Investigation Steps
```bash
# Check active connections
netstat -tulpn
ss -tulpn

# Check running processes
ps aux
top

# Check system logs
journalctl --since "1 hour ago"
grep -i error /var/log/syslog

# Check Docker containers
docker ps
docker logs container_name

# Check file integrity
find /opt/n8n -type f -mtime -1  # Files modified in last day
```

#### Recovery Procedures
1. **Stop services** - `docker-compose down`
2. **Restore from backup** - Use latest clean backup
3. **Update credentials** - Rotate all passwords and keys
4. **Apply patches** - Update all software
5. **Monitor closely** - Increased monitoring for 48 hours

## 🔧 Security Hardening

### Operating System Hardening

#### Automatic Security Updates
```bash
# Enable automatic security updates (Ubuntu/Debian)
echo 'Unattended-Upgrade::Automatic-Reboot "false";' >> /etc/apt/apt.conf.d/50unattended-upgrades
systemctl enable unattended-upgrades

# Enable automatic security updates (Amazon Linux)
yum-config-manager --enable amzn2-core
echo "update_cmd = security" >> /etc/yum/yum-cron.conf
systemctl enable yum-cron
```

#### Disable Unnecessary Services
```bash
# Disable unnecessary services
systemctl disable bluetooth
systemctl disable cups
systemctl disable avahi-daemon

# Remove unnecessary packages
apt-get remove --purge telnet ftp rsh-client
```

### Container Security

#### Docker Security Configuration
```yaml
# docker-compose.yml security settings
services:
  n8n:
    security_opt:
      - no-new-privileges:true
    read_only: true
    tmpfs:
      - /tmp
    volumes:
      - n8n_data:/home/node/.n8n:rw
    user: "1000:1000"  # Run as non-root user
    
  traefik:
    security_opt:
      - no-new-privileges:true
    read_only: true
    tmpfs:
      - /tmp
```

#### Image Security
```bash
# Use specific image versions (not latest)
image: n8nio/n8n:1.0.0
image: traefik:v2.10.4

# Scan images for vulnerabilities
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy image n8nio/n8n:1.0.0
```

## 📋 Security Checklist

### Pre-Deployment Security Checklist
- [ ] SSH keys generated and secured
- [ ] SSH access restricted to specific IPs
- [ ] Strong passwords for all accounts
- [ ] TLS 1.2+ enforced
- [ ] Security headers configured
- [ ] Firewall rules properly configured
- [ ] Encryption enabled for all storage
- [ ] Backup encryption configured
- [ ] Monitoring and alerting set up

### Post-Deployment Security Checklist
- [ ] SSL certificate properly installed
- [ ] All services running as non-root
- [ ] Log monitoring configured
- [ ] Backup restoration tested
- [ ] Security updates enabled
- [ ] Incident response plan documented
- [ ] Regular security reviews scheduled

### Monthly Security Tasks
- [ ] Review access logs
- [ ] Update all software packages
- [ ] Rotate SSH keys (quarterly)
- [ ] Test backup restoration
- [ ] Review firewall rules
- [ ] Check SSL certificate expiry
- [ ] Review user accounts and permissions

## 🔗 Security Resources

### Security Tools
- **tfsec** - Terraform security scanner
- **Trivy** - Container vulnerability scanner
- **OWASP ZAP** - Web application security scanner
- **Nmap** - Network security scanner
- **Fail2ban** - Intrusion prevention system

### Security References
- [OWASP Top 10](https://owasp.org/www-project-top-ten/)
- [CIS Benchmarks](https://www.cisecurity.org/cis-benchmarks/)
- [NIST Cybersecurity Framework](https://www.nist.gov/cyberframework)
- [AWS Security Best Practices](https://aws.amazon.com/security/security-resources/)
- [Azure Security Documentation](https://docs.microsoft.com/en-us/azure/security/)
- [DigitalOcean Security](https://docs.digitalocean.com/products/droplets/how-to/secure/)

### Emergency Contacts
- **Cloud Provider Support** - Use your cloud provider's support channels
- **Security Team** - Internal security team contact
- **Incident Response** - External incident response team (if applicable)

## 🚨 Security Incident Reporting

If you discover a security vulnerability:

1. **Do not** create a public GitHub issue
2. **Email** security@yourdomain.com (replace with your security contact)
3. **Include** detailed information about the vulnerability
4. **Wait** for acknowledgment before public disclosure
5. **Follow** responsible disclosure practices

Remember: Security is everyone's responsibility. Stay vigilant and keep your systems updated!