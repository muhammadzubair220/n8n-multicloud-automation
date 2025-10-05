#!/bin/bash

# User data script for n8n server setup on DigitalOcean
# This script runs on first boot to configure the DigitalOcean droplet

set -e

# Logging
exec > >(tee /var/log/user-data.log|logger -t user-data -s 2>/dev/console) 2>&1
echo "Starting n8n server setup on DigitalOcean at $(date)"

# Variables from Terraform
DOMAIN_NAME="${domain_name}"
SUBDOMAIN="${subdomain}"
LETSENCRYPT_EMAIL="${letsencrypt_email}"
DO_REGION="${do_region}"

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

# Add root to docker group (DigitalOcean uses root by default)
usermod -aG docker root

# Create application directory
echo "Creating application directories..."
mkdir -p /opt/n8n
mkdir -p /opt/n8n/data
mkdir -p /opt/n8n/traefik
mkdir -p /opt/n8n/letsencrypt

# Set up DigitalOcean volume for persistent data
echo "Setting up DigitalOcean volume..."
# Wait for the volume to be attached (usually /dev/sda on DO)
VOLUME_DEVICE="/dev/sda"
while [ ! -e $VOLUME_DEVICE ]; do
    echo "Waiting for volume to be attached..."
    sleep 5
    # Try alternative device names
    if [ -e "/dev/sdb" ]; then
        VOLUME_DEVICE="/dev/sdb"
        break
    fi
    if [ -e "/dev/disk/by-id/scsi-0DO_Volume_n8n-data" ]; then
        VOLUME_DEVICE="/dev/disk/by-id/scsi-0DO_Volume_n8n-data"
        break
    fi
done

# Check if the volume has a filesystem (DO volumes come pre-formatted)
if ! blkid $VOLUME_DEVICE; then
    echo "Creating filesystem on volume..."
    mkfs.ext4 $VOLUME_DEVICE
fi

# Mount the volume
echo "Mounting volume..."
mount $VOLUME_DEVICE /opt/n8n/data

# Add to fstab for persistent mounting
echo "$VOLUME_DEVICE /opt/n8n/data ext4 defaults,nofail 0 2" >> /etc/fstab

# Set proper permissions
chown -R root:root /opt/n8n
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

# Cloud Provider
CLOUD_PROVIDER=digitalocean
DO_REGION=$DO_REGION
EOF

# Set proper permissions for environment file
chown root:root /opt/n8n/.env
chmod 600 /opt/n8n/.env

# Create Traefik configuration
echo "Creating Traefik configuration..."
cat > /opt/n8n/traefik/traefik.yml << EOF
api:
  dashboard: false
  insecure: false

entryPoints:
  web:
    address: ":80"
    http:
      redirections:
        entrypoint:
          to: websecure
          scheme: https
  websecure:
    address: ":443"

providers:
  docker:
    endpoint: "unix:///var/run/docker.sock"
    exposedByDefault: false

certificatesResolvers:
  letsencrypt:
    acme:
      email: $LETSENCRYPT_EMAIL
      storage: /letsencrypt/acme.json
      httpChallenge:
        entryPoint: web

log:
  level: INFO

accessLog: {}
EOF

# Set proper permissions
chown -R root:root /opt/n8n/traefik
chmod 755 /opt/n8n/traefik
chmod 644 /opt/n8n/traefik/traefik.yml

# Create acme.json file with proper permissions
touch /opt/n8n/letsencrypt/acme.json
chmod 600 /opt/n8n/letsencrypt/acme.json
chown root:root /opt/n8n/letsencrypt/acme.json

# Install DigitalOcean CLI (doctl)
echo "Installing DigitalOcean CLI..."
cd /tmp
wget https://github.com/digitalocean/doctl/releases/download/v1.94.0/doctl-1.94.0-linux-amd64.tar.gz
tar xf doctl-1.94.0-linux-amd64.tar.gz
mv doctl /usr/local/bin
rm doctl-1.94.0-linux-amd64.tar.gz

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
User=root
Group=root

[Install]
WantedBy=multi-user.target
EOF

# Enable the service
systemctl daemon-reload
systemctl enable n8n-stack.service

# Create health check script
echo "Creating health check script..."
cat > /opt/n8n/health-check.sh << 'EOF'
#!/bin/bash

echo "Checking n8n services health on DigitalOcean..."

if docker-compose -f /opt/n8n/docker-compose.yml ps | grep -q "Up"; then
    echo "✅ Docker containers are running"
else
    echo "❌ Docker containers are not running"
    exit 1
fi

if curl -f -s https://$SUBDOMAIN.$DOMAIN_NAME > /dev/null; then
    echo "✅ n8n is responding on HTTPS"
else
    echo "⚠️  n8n is not responding on HTTPS (may be starting up)"
fi

echo "Health check completed at $(date)"
EOF

chmod +x /opt/n8n/health-check.sh
chown root:root /opt/n8n/health-check.sh

echo "DigitalOcean user data script completed successfully at $(date)"
echo "Next steps:"
echo "1. Docker Compose file will be deployed via Terraform"
echo "2. Services will start automatically"
echo "3. n8n will be available at https://$SUBDOMAIN.$DOMAIN_NAME"