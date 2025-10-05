#!/bin/bash

# User data script for n8n server setup
# This script runs on first boot to configure the Ubuntu EC2 instance

set -e

# Logging
exec > >(tee /var/log/user-data.log|logger -t user-data -s 2>/dev/console) 2>&1
echo "Starting n8n server setup at $(date)"

# Variables from Terraform
DOMAIN_NAME="${domain_name}"
SUBDOMAIN="${subdomain}"
LETSENCRYPT_EMAIL="${letsencrypt_email}"
AWS_REGION="${aws_region}"

# Update system packages
echo "Updating system packages..."
apt-get update -y
apt-get upgrade -y

# Install required packages
echo "Installing required packages..."
apt-get install -y \
    docker.io \
    docker-compose \
    git \
    htop \
    curl \
    wget \
    unzip \
    jq \
    ca-certificates \
    gnupg \
    lsb-release

# Start and enable Docker service
echo "Starting Docker service..."
systemctl start docker
systemctl enable docker

# Add ubuntu user to docker group
usermod -aG docker ubuntu

# Create application directory
echo "Creating application directories..."
mkdir -p /opt/n8n
mkdir -p /opt/n8n/data
mkdir -p /opt/n8n/traefik
mkdir -p /opt/n8n/letsencrypt

# Set up EBS volume for persistent data
echo "Setting up EBS volume..."
# Wait for the EBS volume to be attached
while [ ! -e /dev/xvdf ]; do
    echo "Waiting for EBS volume to be attached..."
    sleep 5
done

# Check if the volume has a filesystem
if ! blkid /dev/xvdf; then
    echo "Creating filesystem on EBS volume..."
    mkfs.ext4 /dev/xvdf
fi

# Mount the EBS volume
echo "Mounting EBS volume..."
mount /dev/xvdf /opt/n8n/data

# Add to fstab for persistent mounting
echo "/dev/xvdf /opt/n8n/data ext4 defaults,nofail 0 2" >> /etc/fstab

# Set proper permissions
chown -R ubuntu:ubuntu /opt/n8n
chmod -R 755 /opt/n8n

# Create environment file
echo "Creating environment configuration..."
cat > /opt/n8n/.env << EOF
# Domain Configuration
DOMAIN=$DOMAIN_NAME
SUBDOMAIN=$SUBDOMAIN

# SSL Configuration
LETSENCRYPT_EMAIL=$LETSENCRYPT_EMAIL

# n8n Configuration
N8N_HOST=$SUBDOMAIN.$DOMAIN_NAME
N8N_PORT=5678
N8N_PROTOCOL=https
WEBHOOK_URL=https://$SUBDOMAIN.$DOMAIN_NAME
N8N_ENCRYPTION_KEY=$(openssl rand -hex 32)

# Traefik Configuration
TRAEFIK_LOG_LEVEL=INFO
EOF

# Set proper permissions for environment file
chown ubuntu:ubuntu /opt/n8n/.env
chmod 600 /opt/n8n/.env

# Variables are now properly substituted in the docker-compose.yml above

# Create acme.json file with proper permissions
touch /opt/n8n/letsencrypt/acme.json
chmod 600 /opt/n8n/letsencrypt/acme.json
chown ubuntu:ubuntu /opt/n8n/letsencrypt/acme.json

# Install AWS CLI v2
echo "Installing AWS CLI v2..."
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip awscliv2.zip
./aws/install
rm -rf aws awscliv2.zip

# Create systemd service for n8n stack
echo "Creating systemd service..."
cat > /etc/systemd/system/n8n-stack.service << EOF
[Unit]
Description=n8n Docker Stack
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
WorkingDirectory=/opt/n8n
ExecStart=/usr/bin/docker-compose up -d
ExecStop=/usr/bin/docker-compose down
TimeoutStartSec=0
User=ubuntu
Group=ubuntu

[Install]
WantedBy=multi-user.target
EOF

# Enable the service (will be started after docker-compose.yml is created)
systemctl daemon-reload
systemctl enable n8n-stack.service

# Create a simple health check script
echo "Creating health check script..."
cat > /opt/n8n/health-check.sh << 'EOF'
#!/bin/bash

# Simple health check for n8n services
echo "Checking n8n services health..."

# Check if containers are running
if docker-compose -f /opt/n8n/docker-compose.yml ps | grep -q "Up"; then
    echo "✅ Docker containers are running"
else
    echo "❌ Docker containers are not running"
    exit 1
fi

# Check if n8n is responding
if curl -f -s https://$SUBDOMAIN.$DOMAIN_NAME > /dev/null; then
    echo "✅ n8n is responding on HTTPS"
else
    echo "⚠️  n8n is not responding on HTTPS (may be starting up)"
fi

echo "Health check completed at $(date)"
EOF

chmod +x /opt/n8n/health-check.sh
chown ubuntu:ubuntu /opt/n8n/health-check.sh

# Create log rotation for Docker logs
echo "Setting up log rotation..."
cat > /etc/logrotate.d/docker << EOF
/var/lib/docker/containers/*/*.log {
    rotate 7
    daily
    compress
    size=1M
    missingok
    delaycompress
    copytruncate
}
EOF

# Create Docker Compose file with proper variable substitution
echo "Creating Docker Compose configuration..."
cat > /opt/n8n/docker-compose.yml << EOF
version: '3.8'

volumes:
  db_storage:
  n8n_storage:

services:
  traefik:
    image: "traefik:v2.10"
    restart: always
    command:
      - --api=true
      - --api.insecure=true
      - --providers.docker=true
      - --providers.docker.exposedbydefault=false
      - --entrypoints.websecure.address=:443
      - --entrypoints.web.address=:80
      - --entrypoints.web.http.redirections.entrypoint.to=websecure
      - --entrypoints.web.http.redirections.entrypoint.scheme=https
      - --certificatesresolvers.mytlschallenge.acme.tlschallenge=true
      - --certificatesresolvers.mytlschallenge.acme.email=$LETSENCRYPT_EMAIL
      - --certificatesresolvers.mytlschallenge.acme.storage=/letsencrypt/acme.json
    ports:
      - "80:80"
      - "443:443"
    volumes:
      - /opt/n8n/letsencrypt:/letsencrypt
      - /var/run/docker.sock:/var/run/docker.sock:ro

  n8n:
    image: docker.n8n.io/n8nio/n8n
    restart: always
    ports:
      - "127.0.0.1:5678:5678"
    labels:
      - traefik.enable=true
      - traefik.http.routers.n8n.rule=Host(\`$SUBDOMAIN.$DOMAIN_NAME\`)
      - traefik.http.routers.n8n.tls=true
      - traefik.http.routers.n8n.entrypoints=websecure
      - traefik.http.routers.n8n.tls.certresolver=mytlschallenge
      - traefik.http.middlewares.n8n.headers.SSLRedirect=true
      - traefik.http.middlewares.n8n.headers.STSSeconds=315360000
      - traefik.http.middlewares.n8n.headers.browserXSSFilter=true
      - traefik.http.middlewares.n8n.headers.contentTypeNosniff=true
      - traefik.http.middlewares.n8n.headers.forceSTSHeader=true
      - traefik.http.middlewares.n8n.headers.SSLHost=$SUBDOMAIN.$DOMAIN_NAME
      - traefik.http.middlewares.n8n.headers.STSIncludeSubdomains=true
      - traefik.http.middlewares.n8n.headers.STSPreload=true
      - traefik.http.routers.n8n.middlewares=n8n@docker
    environment:
      - N8N_HOST=$SUBDOMAIN.$DOMAIN_NAME
      - N8N_PORT=5678
      - N8N_PROTOCOL=https
      - NODE_ENV=production
      - WEBHOOK_URL=https://$SUBDOMAIN.$DOMAIN_NAME/
      - GENERIC_TIMEZONE=UTC
    volumes:
      - /opt/n8n/data:/home/node/.n8n
    depends_on:
      - traefik
EOF

# Set proper permissions
chown ubuntu:ubuntu /opt/n8n/docker-compose.yml
chmod 644 /opt/n8n/docker-compose.yml

# Start the n8n stack
echo "Starting n8n services..."
cd /opt/n8n

# Verify docker-compose file was created correctly
if [ ! -f docker-compose.yml ]; then
    echo "ERROR: docker-compose.yml file not found!"
    exit 1
fi

echo "Docker Compose file created successfully. Starting services..."
sudo -u ubuntu docker-compose up -d

# Wait for services to start
echo "Waiting for services to start..."
sleep 30

# Check service status
echo "Checking service status..."
sudo -u ubuntu docker-compose ps

# Check if containers are actually running
RUNNING_CONTAINERS=$(sudo -u ubuntu docker-compose ps --services --filter "status=running" | wc -l)
if [ "$RUNNING_CONTAINERS" -eq 0 ]; then
    echo "ERROR: No containers are running! Checking logs..."
    sudo -u ubuntu docker-compose logs
    exit 1
fi

# Test if Traefik is responding
echo "Testing Traefik response..."
sleep 10
if curl -f -s http://localhost:80 > /dev/null; then
    echo "✅ Traefik is responding on port 80"
else
    echo "⚠️ Traefik is not responding yet (may still be starting)"
fi

echo "User data script completed successfully at $(date)"
echo "Services started:"
echo "- Traefik (reverse proxy): Running on ports 80/443"
echo "- n8n: Available at https://$SUBDOMAIN.$DOMAIN_NAME"
echo ""
echo "To check logs:"
echo "  docker-compose logs -f n8n"
echo "  docker-compose logs -f traefik"
echo ""
echo "SSL certificate generation may take a few minutes..."