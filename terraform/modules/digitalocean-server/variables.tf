# Input variables for DigitalOcean n8n server module

variable "domain_name" {
  description = "The primary domain name for the n8n deployment"
  type        = string
}

variable "subdomain" {
  description = "The subdomain for n8n"
  type        = string
  default     = "n8n"
}

variable "do_region" {
  description = "DigitalOcean region for deployment"
  type        = string
  default     = "nyc1"
}

variable "droplet_size" {
  description = "DigitalOcean droplet size (e.g., s-1vcpu-1gb for $6/month)"
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "droplet_image" {
  description = "DigitalOcean droplet image"
  type        = string
  default     = "ubuntu-20-04-x64"
}

variable "instance_name" {
  description = "Name for the droplet"
  type        = string
  default     = "n8n-server"
}

variable "key_pair_name" {
  description = "Name of the SSH key pair"
  type        = string
}

variable "letsencrypt_email" {
  description = "Email address for Let's Encrypt SSL certificate registration"
  type        = string
}

variable "ssh_cidr" {
  description = "CIDR block for SSH access"
  type        = string
  default     = "0.0.0.0/0"
}

variable "volume_size" {
  description = "Size of the data volume in GB"
  type        = number
  default     = 25
}

variable "name_prefix" {
  description = "Prefix for resource names"
  type        = string
  default     = "n8n"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "production"
}