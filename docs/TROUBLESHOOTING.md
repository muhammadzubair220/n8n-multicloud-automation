# 🔧 Troubleshooting Guide

This comprehensive troubleshooting guide helps you diagnose and resolve common issues with your n8n multi-cloud deployment.

## 🚨 Quick Diagnostics

### Health Check Commands
```bash
# Quick system status
curl -f https://n8n.yourdomain.com/healthz

# SSH to server
ssh -i keypair.pem user@server-ip

# Check Docker services
docker-compose ps
docker-compose logs --tail=50

# Check system resources
df -h && free -h && uptime
```

### Common Issue Categories
1. **🌐 DNS and Domain Issues**
2. **🔒 SSL Certificate Problems**
3. **🐳 Docker Container Issues**
4. **🔧 Infrastructure Problems**
5. **⚡ Performance Issues**
6. **🔐 Authentication Problems**

## 🌐 DNS and Domain Issues

### Issue: Domain Not Resolving

#### Symptoms
- `nslookup n8n.yourdomain.com` returns no results
- Browser shows "This site can't be reached"
- DNS propagation taking too long

#### Diagnosis
```bash
# Check DNS resolution
dig n8n.yourdomain.com
nslookup n8n.yourdomain.com

# Check Route53 records (AWS)
aws route53 list-resource-record-sets --hosted-zone-id Z123456789

# Check DNS propagation globally
# Use online tools like whatsmydns.net
```

#### Solutions

**1. DNS Propagation Delay**
```bash
# DNS can take 24-48 hours to propagate
# Check TTL settings
dig n8n.yourdomain.com | grep -E "^n8n.*IN.*A"

# Reduce TTL for faster updates
aws route53 change-resource-record-sets --hosted-zone-id Z123456789 \
  --change-batch file://change-ttl.json
```

**2. Incorrect Nameservers**
```bash
# Check current nameservers
dig NS yourdomain.com

# Update nameservers at your domain registrar
# Use the nameservers from Route53 hosted zone output
```

**3. Missing A Record**
```bash
# Check if A record exists
dig A n8n.yourdomain.com

# Manually create A record if missing
aws route53 change-resource-record-sets --hosted-zone-id Z123456789 \
  --change-batch '{
    "Changes": [{
      "Action": "CREATE",
      "ResourceRecordSet": {
        "Name": "n8n.yourdomain.com",
        "Type": "A",
        "TTL": 300,
        "ResourceRecords": [{"Value": "YOUR_SERVER_IP"}]
      }
    }]
  }'
```

### Issue: Wrong IP Address in DNS

#### Symptoms
- DNS resolves to old/incorrect IP
- Site loads but shows wrong content

#### Solutions
```bash
# Get current server IP
terraform output instance_public_ip

# Update DNS record
aws route53 change-resource-record-sets --hosted-zone-id Z123456789 \
  --change-batch '{
    "Changes": [{
      "Action": "UPSERT",
      "ResourceRecordSet": {
        "Name": "n8n.yourdomain.com",
        "Type": "A",
        "TTL": 300,
        "ResourceRecords": [{"Value": "NEW_SERVER_IP"}]
      }
    }]
  }'

# Clear local DNS cache
sudo systemctl flush-dns  # Linux
sudo dscacheutil -flushcache  # macOS
ipconfig /flushdns  # Windows
```

## 🔒 SSL Certificate Problems

### Issue: SSL Certificate Not Working

#### Symptoms
- Browser shows "Not Secure" or certificate warnings
- `curl` fails with SSL errors
- Let's Encrypt challenges failing

#### Diagnosis
```bash
# Check certificate status
curl -vI https://n8n.yourdomain.com

# Check certificate details
echo | openssl s_client -connect n8n.yourdomain.com:443 -servername n8n.yourdomain.com 2>/dev/null | \
  openssl x509 -noout -text

# Check Traefik logs
docker-compose logs traefik | grep -i acme
```

#### Solutions

**1. Let's Encrypt Rate Limits**
```bash
# Check rate limit status
# Let's Encrypt allows 50 certificates per domain per week

# Use staging environment for testing
# Update traefik.yml:
certificatesResolvers:
  letsencrypt-staging:
    acme:
      caServer: https://acme-staging-v02.api.letsencrypt.org/directory
```

**2. DNS Challenge Issues**
```bash
# Check if HTTP challenge is accessible
curl -I http://n8n.yourdomain.com/.well-known/acme-challenge/test

# Ensure port 80 is accessible
telnet n8n.yourdomain.com 80

# Check firewall rules
# AWS: Security groups must allow port 80
# Azure: Network security groups must allow port 80
# DigitalOcean: Firewall must allow port 80
```

**3. Certificate File Permissions**
```bash
# Check acme.json permissions
ls -la /opt/n8n/letsencrypt/acme.json
# Should be 600 (rw-------)

# Fix permissions if needed
sudo chmod 600 /opt/n8n/letsencrypt/acme.json
sudo chown root:root /opt/n8n/letsencrypt/acme.json
```

**4. Force Certificate Renewal**
```bash
# Remove existing certificate
sudo rm /opt/n8n/letsencrypt/acme.json

# Restart Traefik to trigger new certificate request
docker-compose restart traefik

# Monitor logs
docker-compose logs -f traefik
```

### Issue: Certificate Expired

#### Solutions
```bash
# Check certificate expiry
echo | openssl s_client -connect n8n.yourdomain.com:443 2>/dev/null | \
  openssl x509 -noout -dates

# Traefik should auto-renew, but if it doesn't:
# 1. Check Traefik logs for renewal errors
docker-compose logs traefik | grep -i renew

# 2. Manually trigger renewal
docker-compose exec traefik traefik healthcheck

# 3. Restart Traefik if needed
docker-compose restart traefik
```

## 🐳 Docker Container Issues

### Issue: Containers Not Starting

#### Symptoms
- `docker-compose ps` shows containers as "Exit 1" or "Restarting"
- Services not accessible
- Error messages in logs

#### Diagnosis
```bash
# Check container status
docker-compose ps

# Check logs for all services
docker-compose logs

# Check specific service logs
docker-compose logs n8n
docker-compose logs traefik

# Check system resources
df -h  # Disk space
free -h  # Memory
docker system df  # Docker disk usage
```

#### Solutions

**1. Insufficient Disk Space**
```bash
# Check disk usage
df -h

# Clean up Docker resources
docker system prune -f
docker volume prune -f
docker image prune -f

# Clean up old backups
sudo find /opt/n8n/backups -name "*.tar.gz" -mtime +30 -delete
```

**2. Memory Issues**
```bash
# Check memory usage
free -h
docker stats

# Add swap if needed (temporary solution)
sudo fallocate -l 1G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# Restart services
docker-compose restart
```

**3. Port Conflicts**
```bash
# Check if ports are in use
sudo netstat -tulpn | grep -E ":80|:443"
sudo ss -tulpn | grep -E ":80|:443"

# Kill conflicting processes
sudo lsof -ti:80 | xargs sudo kill -9
sudo lsof -ti:443 | xargs sudo kill -9

# Restart Docker services
docker-compose up -d
```

**4. Configuration Errors**
```bash
# Validate docker-compose.yml
docker-compose config

# Check environment variables
cat /opt/n8n/.env

# Recreate containers with fresh configuration
docker-compose down
docker-compose up -d
```

### Issue: n8n Container Keeps Restarting

#### Diagnosis
```bash
# Check n8n logs
docker-compose logs n8n | tail -50

# Check container exit code
docker-compose ps n8n

# Check n8n health endpoint
docker-compose exec n8n curl -f http://localhost:5678/healthz
```

#### Common Solutions

**1. Database Issues**
```bash
# Check database file permissions
ls -la /opt/n8n/data/database.sqlite

# Fix permissions if needed
sudo chown -R 1000:1000 /opt/n8n/data

# Check database integrity
sqlite3 /opt/n8n/data/database.sqlite "PRAGMA integrity_check;"
```

**2. Encryption Key Issues**
```bash
# Check if encryption key is set
grep N8N_ENCRYPTION_KEY /opt/n8n/.env

# Generate new key if missing
echo "N8N_ENCRYPTION_KEY=$(openssl rand -hex 32)" >> /opt/n8n/.env

# Restart n8n
docker-compose restart n8n
```

**3. Volume Mount Issues**
```bash
# Check volume mounts
docker inspect n8n_n8n_1 | grep -A 10 "Mounts"

# Recreate volume if corrupted
docker-compose down
docker volume rm n8n_n8n_data
docker-compose up -d
```

## 🔧 Infrastructure Problems

### Issue: Terraform Apply Fails

#### Common Terraform Errors

**1. State Lock Issues**
```bash
# Error: "state is locked"
# Force unlock (use with caution)
terraform force-unlock LOCK_ID

# Or wait for lock to expire (usually 15 minutes)
```

**2. Resource Already Exists**
```bash
# Import existing resource
terraform import aws_instance.n8n_server i-1234567890abcdef0

# Or remove from state and let Terraform recreate
terraform state rm aws_instance.n8n_server
```

**3. Insufficient Permissions**
```bash
# Check AWS credentials
aws sts get-caller-identity

# Check required permissions
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::123456789012:user/terraform \
  --action-names ec2:RunInstances \
  --resource-arns "*"
```

**4. Resource Limits Exceeded**
```bash
# Check service quotas (AWS)
aws service-quotas get-service-quota \
  --service-code ec2 \
  --quota-code L-1216C47A  # Running On-Demand instances

# Request quota increase if needed
aws service-quotas request-service-quota-increase \
  --service-code ec2 \
  --quota-code L-1216C47A \
  --desired-value 10
```

### Issue: Instance Not Accessible via SSH

#### Diagnosis
```bash
# Test SSH connectivity
ssh -vvv -i keypair.pem user@server-ip

# Check security group rules
aws ec2 describe-security-groups --group-ids sg-12345678

# Check instance status
aws ec2 describe-instances --instance-ids i-1234567890abcdef0
```

#### Solutions

**1. Security Group Issues**
```bash
# Add SSH rule to security group
aws ec2 authorize-security-group-ingress \
  --group-id sg-12345678 \
  --protocol tcp \
  --port 22 \
  --cidr YOUR_IP/32
```

**2. SSH Key Issues**
```bash
# Check key permissions
ls -la keypair.pem
# Should be 600 (-rw-------)

# Fix permissions
chmod 600 keypair.pem

# Verify key format
ssh-keygen -l -f keypair.pem
```

**3. Instance Not Ready**
```bash
# Wait for instance to pass status checks
aws ec2 describe-instance-status --instance-ids i-1234567890abcdef0

# Check system log
aws ec2 get-console-output --instance-id i-1234567890abcdef0
```

## ⚡ Performance Issues

### Issue: Slow Response Times

#### Diagnosis
```bash
# Test response time
curl -w "@curl-format.txt" -o /dev/null -s https://n8n.yourdomain.com

# curl-format.txt content:
#     time_namelookup:  %{time_namelookup}\n
#        time_connect:  %{time_connect}\n
#     time_appconnect:  %{time_appconnect}\n
#    time_pretransfer:  %{time_pretransfer}\n
#       time_redirect:  %{time_redirect}\n
#  time_starttransfer:  %{time_starttransfer}\n
#                     ----------\n
#          time_total:  %{time_total}\n

# Check system resources
top
htop
iotop  # I/O usage
```

#### Solutions

**1. Resource Constraints**
```bash
# Upgrade instance size
# Update terraform.tfvars:
instance_type = "t3.small"  # AWS
azure_vm_size = "Standard_B2s"  # Azure
do_droplet_size = "s-2vcpu-2gb"  # DigitalOcean

# Apply changes
terraform apply
```

**2. Database Performance**
```bash
# Check database size
ls -lh /opt/n8n/data/database.sqlite

# Optimize SQLite database
sqlite3 /opt/n8n/data/database.sqlite "VACUUM;"
sqlite3 /opt/n8n/data/database.sqlite "REINDEX;"
```

**3. Docker Performance**
```bash
# Check container resource usage
docker stats

# Optimize Docker Compose configuration
# Add resource limits:
services:
  n8n:
    deploy:
      resources:
        limits:
          memory: 512M
        reservations:
          memory: 256M
```

### Issue: High CPU Usage

#### Diagnosis
```bash
# Check CPU usage
top -p $(pgrep -d',' -f n8n)
docker stats n8n

# Check for runaway workflows
docker-compose exec n8n n8n list:workflow --active
```

#### Solutions
```bash
# Restart n8n to clear any stuck processes
docker-compose restart n8n

# Check for infinite loops in workflows
# Review workflow logs in n8n interface

# Scale up if needed
# Increase instance size or add more CPU cores
```

## 🔐 Authentication Problems

### Issue: Cannot Access n8n Interface

#### Symptoms
- Login page not loading
- Authentication errors
- "Unauthorized" messages

#### Solutions

**1. Basic Auth Issues**
```bash
# Check if basic auth is enabled
grep N8N_BASIC_AUTH /opt/n8n/.env

# Disable basic auth temporarily
sed -i 's/N8N_BASIC_AUTH_ACTIVE=true/N8N_BASIC_AUTH_ACTIVE=false/' /opt/n8n/.env
docker-compose restart n8n
```

**2. User Database Issues**
```bash
# Check user table in database
sqlite3 /opt/n8n/data/database.sqlite "SELECT * FROM user;"

# Reset user password (if needed)
# This requires direct database manipulation - use with caution
```

**3. Session Issues**
```bash
# Clear browser cache and cookies
# Try incognito/private browsing mode

# Check n8n session configuration
grep -E "N8N_SECURE_COOKIE|N8N_COOKIES_SAME_SITE" /opt/n8n/.env
```

## 🔍 Advanced Debugging

### Enable Debug Logging

#### n8n Debug Logging
```bash
# Add debug environment variables
echo "N8N_LOG_LEVEL=debug" >> /opt/n8n/.env
echo "N8N_LOG_OUTPUT=console" >> /opt/n8n/.env

# Restart n8n
docker-compose restart n8n

# View debug logs
docker-compose logs -f n8n
```

#### Traefik Debug Logging
```yaml
# traefik/traefik.yml
log:
  level: DEBUG

api:
  debug: true
```

### System Monitoring

#### Real-time Monitoring
```bash
# Monitor system resources
watch -n 1 'df -h && echo && free -h && echo && docker stats --no-stream'

# Monitor network connections
watch -n 5 'netstat -tulpn | grep -E ":80|:443|:22"'

# Monitor Docker events
docker events --filter container=n8n
```

#### Log Analysis
```bash
# Analyze access logs
docker-compose logs traefik | grep -E "GET|POST" | tail -100

# Check for errors
docker-compose logs | grep -i error | tail -50

# Monitor specific patterns
tail -f /var/log/syslog | grep -E "(error|fail|warn)"
```

## 🆘 Emergency Procedures

### Complete System Recovery

#### 1. Stop All Services
```bash
cd /opt/n8n
docker-compose down
```

#### 2. Backup Current State
```bash
sudo tar -czf /tmp/n8n-emergency-backup-$(date +%Y%m%d_%H%M%S).tar.gz \
  -C /opt/n8n \
  --exclude=letsencrypt/acme.json \
  .
```

#### 3. Restore from Known Good Backup
```bash
# Download backup from cloud storage
aws s3 cp s3://your-backup-bucket/n8n_backup_20231201.tar.gz /tmp/

# Extract backup
sudo tar -xzf /tmp/n8n_backup_20231201.tar.gz -C /opt/n8n/
```

#### 4. Restart Services
```bash
cd /opt/n8n
docker-compose up -d
```

#### 5. Verify Recovery
```bash
# Check service status
docker-compose ps

# Test connectivity
curl -f https://n8n.yourdomain.com/healthz

# Check logs
docker-compose logs --tail=50
```

### Infrastructure Recovery

#### Recreate Infrastructure
```bash
# Destroy current infrastructure
terraform destroy -auto-approve

# Recreate from scratch
terraform apply -auto-approve

# Redeploy application
./scripts/deploy-docker.sh
```

## 📞 Getting Help

### Information to Gather Before Seeking Help

1. **System Information**
   ```bash
   # Operating system
   cat /etc/os-release
   
   # Docker version
   docker --version
   docker-compose --version
   
   # System resources
   df -h && free -h
   ```

2. **Error Logs**
   ```bash
   # Recent logs
   docker-compose logs --tail=100 > logs.txt
   
   # System logs
   journalctl --since "1 hour ago" > system-logs.txt
   ```

3. **Configuration**
   ```bash
   # Sanitized environment (remove secrets)
   grep -v -E "(PASSWORD|KEY|SECRET|TOKEN)" /opt/n8n/.env
   
   # Docker configuration
   docker-compose config
   ```

### Support Channels

- **GitHub Issues**: Create detailed issue reports
- **n8n Community**: [community.n8n.io](https://community.n8n.io/)
- **Cloud Provider Support**: Use your cloud provider's support
- **Documentation**: Check all docs in `/docs` folder

### Creating Effective Bug Reports

Include:
- Clear description of the problem
- Steps to reproduce
- Expected vs actual behavior
- System information
- Relevant logs (sanitized)
- Screenshots if applicable

Remember: The more information you provide, the faster we can help resolve your issue!