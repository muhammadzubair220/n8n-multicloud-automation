variable "domain_name" {
  description = "The primary domain name for the n8n deployment"
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{1,61}[a-zA-Z0-9]\\.[a-zA-Z]{2,}$", var.domain_name))
    error_message = "Domain name must be a valid domain format."
  }
}

variable "subdomain" {
  description = "The subdomain for n8n (e.g., 'n8n' for n8n.yourdomain.com)"
  type        = string
  default     = "n8n"
  validation {
    condition     = can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]*[a-zA-Z0-9]$", var.subdomain))
    error_message = "Subdomain must contain only alphanumeric characters and hyphens."
  }
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type (recommended: t2.micro or t3.micro for Free Tier)"
  type        = string
  default     = "t2.micro"
  validation {
    condition = contains([
      "t2.micro", "t2.small", "t2.medium",
      "t3.micro", "t3.small", "t3.medium"
    ], var.instance_type)
    error_message = "Instance type must be a valid t2 or t3 instance type."
  }
}

variable "key_pair_name" {
  description = "Name of the AWS key pair for SSH access"
  type        = string
  default     = "n8n-keypair"
}

variable "letsencrypt_email" {
  description = "Email address for Let's Encrypt SSL certificate registration"
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}$", var.letsencrypt_email))
    error_message = "Must be a valid email address."
  }
}

variable "ssh_cidr" {
  description = "CIDR block for SSH access (default allows all, restrict for security)"
  type        = string
  default     = "0.0.0.0/0"
  validation {
    condition     = can(cidrhost(var.ssh_cidr, 0))
    error_message = "SSH CIDR must be a valid CIDR block."
  }
}

variable "instance_name" {
  description = "Name tag for the EC2 instance"
  type        = string
  default     = "n8n-server"
}

variable "ebs_volume_size" {
  description = "Size of the EBS volume in GB (Free Tier allows up to 30GB)"
  type        = number
  default     = 30
  validation {
    condition     = var.ebs_volume_size >= 8 && var.ebs_volume_size <= 100
    error_message = "EBS volume size must be between 8 and 100 GB."
  }
}

variable "ami_id" {
  description = "AMI ID to use (leave empty to use latest Amazon Linux 2)"
  type        = string
  default     = ""
}

variable "vpc_id" {
  description = "VPC ID to use (leave empty to use default VPC)"
  type        = string
  default     = ""
}

variable "environment" {
  description = "Environment name (e.g., production, staging, development)"
  type        = string
  default     = "production"
}

variable "dns_ttl" {
  description = "TTL for DNS records in seconds"
  type        = number
  default     = 300
}

# Multi-cloud configuration
variable "cloud_provider" {
  description = "Cloud provider to use (aws, azure, digitalocean)"
  type        = string
  default     = "aws"
  validation {
    condition     = contains(["aws", "azure", "digitalocean"], var.cloud_provider)
    error_message = "Cloud provider must be one of: aws, azure, digitalocean."
  }
}

# Azure-specific variables
variable "azure_region" {
  description = "Azure region for deployment"
  type        = string
  default     = "East US"
}

variable "azure_vm_size" {
  description = "Azure VM size"
  type        = string
  default     = "Standard_B1s"
}

variable "azure_disk_size" {
  description = "Size of Azure data disk in GB"
  type        = number
  default     = 30
}

# DigitalOcean-specific variables
variable "do_region" {
  description = "DigitalOcean region for deployment"
  type        = string
  default     = "nyc1"
}

variable "do_droplet_size" {
  description = "DigitalOcean droplet size"
  type        = string
  default     = "s-1vcpu-1gb"
}

variable "do_droplet_image" {
  description = "DigitalOcean droplet image"
  type        = string
  default     = "ubuntu-20-04-x64"
}

variable "do_volume_size" {
  description = "Size of DigitalOcean volume in GB"
  type        = number
  default     = 25
}

variable "preserve_data_volume" {
  description = "Preserve EBS data volume when instance is destroyed (set to false for easy cleanup)"
  type        = bool
  default     = false
}