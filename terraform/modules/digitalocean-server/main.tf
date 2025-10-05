# DigitalOcean n8n Server Module
# This module creates all resources needed for a single n8n server deployment on DigitalOcean

terraform {
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.0"
    }
  }
}

# SSH Key
resource "digitalocean_ssh_key" "n8n" {
  name       = var.key_pair_name
  public_key = file("${path.root}/${var.key_pair_name}.pub")
}

# Firewall
resource "digitalocean_firewall" "n8n" {
  name = "${var.name_prefix}-firewall"

  droplet_ids = [digitalocean_droplet.n8n.id]

  inbound_rule {
    protocol         = "tcp"
    port_range       = "22"
    source_addresses = [var.ssh_cidr]
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "80"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  inbound_rule {
    protocol         = "tcp"
    port_range       = "443"
    source_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "tcp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "udp"
    port_range            = "1-65535"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }

  outbound_rule {
    protocol              = "icmp"
    destination_addresses = ["0.0.0.0/0", "::/0"]
  }
}

# Droplet (VM)
resource "digitalocean_droplet" "n8n" {
  image    = var.droplet_image
  name     = var.instance_name
  region   = var.do_region
  size     = var.droplet_size
  ssh_keys = [digitalocean_ssh_key.n8n.fingerprint]

  user_data = templatefile("${path.module}/user-data.sh", {
    domain_name       = var.domain_name
    subdomain         = var.subdomain
    letsencrypt_email = var.letsencrypt_email
    do_region         = var.do_region
  })

  tags = [
    "n8n",
    "automation",
    var.environment
  ]
}

# Volume for persistent data
resource "digitalocean_volume" "n8n_data" {
  region                  = var.do_region
  name                    = "${var.name_prefix}-data"
  size                    = var.volume_size
  initial_filesystem_type = "ext4"
  description             = "n8n persistent data volume"

  tags = [
    "n8n",
    "data",
    var.environment
  ]
}

# Attach volume to droplet
resource "digitalocean_volume_attachment" "n8n_data" {
  droplet_id = digitalocean_droplet.n8n.id
  volume_id  = digitalocean_volume.n8n_data.id
}