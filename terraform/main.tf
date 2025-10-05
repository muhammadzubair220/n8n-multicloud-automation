terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
    # azurerm = {
    #   source  = "hashicorp/azurerm"
    #   version = "~> 3.0"
    # }
    # digitalocean = {
    #   source  = "digitalocean/digitalocean"
    #   version = "~> 2.40"
    # }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }

  # Remote state backend - uncomment and configure after creating S3 bucket
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "n8n-multicloud/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-state-lock"
  #   encrypt        = true
  # }
}

# AWS Provider
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project       = "n8n-multicloud-automation"
      Environment   = var.environment
      ManagedBy     = "terraform"
      CloudProvider = "aws"
    }
  }
}

# Azure Provider (commented out for AWS-only testing)
# provider "azurerm" {
#   features {}
# }

# DigitalOcean Provider (commented out for AWS-only testing)
# provider "digitalocean" {
#   # Token should be set via DIGITALOCEAN_TOKEN environment variable
# }

# Generate SSH key pair if it doesn't exist
resource "null_resource" "generate_ssh_key" {
  triggers = {
    key_name = var.key_pair_name
  }

  provisioner "local-exec" {
    command = <<-EOT
      if (!(Test-Path "${var.key_pair_name}.pem")) {
        Write-Host "Generating SSH key pair..."
        ssh-keygen -t rsa -b 4096 -f "${var.key_pair_name}" -N '""' -C "n8n-multicloud-automation"
        Move-Item "${var.key_pair_name}" "${var.key_pair_name}.pem"
        Write-Host "SSH key pair generated: ${var.key_pair_name}.pem"
      } else {
        Write-Host "SSH key pair already exists: ${var.key_pair_name}.pem"
      }
    EOT

    interpreter = ["PowerShell", "-Command"]
    working_dir = path.module
  }
}

# Conditional deployment based on cloud provider
locals {
  common_tags = {
    Project       = "n8n-multicloud-automation"
    Environment   = var.environment
    ManagedBy     = "terraform"
    CloudProvider = var.cloud_provider
  }
}

# AWS Deployment
module "aws_n8n_server" {
  count  = var.cloud_provider == "aws" ? 1 : 0
  source = "./modules/n8n-server"

  domain_name       = var.domain_name
  subdomain         = var.subdomain
  aws_region        = var.aws_region
  instance_type     = var.instance_type
  instance_name     = var.instance_name
  key_pair_name     = var.key_pair_name
  letsencrypt_email = var.letsencrypt_email
  ssh_cidr          = var.ssh_cidr
  ebs_volume_size      = var.ebs_volume_size
  preserve_data_volume = var.preserve_data_volume
  ami_id               = var.ami_id
  vpc_id               = var.vpc_id
  environment          = var.environment

  tags = local.common_tags

  depends_on = [null_resource.generate_ssh_key]
}

# Azure Deployment (commented out for AWS-only testing)
# module "azure_n8n_server" {
#   count  = var.cloud_provider == "azure" ? 1 : 0
#   source = "./modules/azure-server"
#
#   domain_name       = var.domain_name
#   subdomain         = var.subdomain
#   azure_region      = var.azure_region
#   vm_size           = var.azure_vm_size
#   instance_name     = var.instance_name
#   key_pair_name     = var.key_pair_name
#   letsencrypt_email = var.letsencrypt_email
#   ssh_cidr          = var.ssh_cidr
#   data_disk_size    = var.azure_disk_size
#   name_prefix       = "n8n-${var.environment}"
#
#   tags = local.common_tags
#
#   depends_on = [null_resource.generate_ssh_key]
# }

# DigitalOcean Deployment (commented out for AWS-only testing)
# module "digitalocean_n8n_server" {
#   count  = var.cloud_provider == "digitalocean" ? 1 : 0
#   source = "./modules/digitalocean-server"
#
#   domain_name       = var.domain_name
#   subdomain         = var.subdomain
#   do_region         = var.do_region
#   droplet_size      = var.do_droplet_size
#   droplet_image     = var.do_droplet_image
#   instance_name     = var.instance_name
#   key_pair_name     = var.key_pair_name
#   letsencrypt_email = var.letsencrypt_email
#   ssh_cidr          = var.ssh_cidr
#   volume_size       = var.do_volume_size
#   name_prefix       = "n8n-${var.environment}"
#   environment       = var.environment
#
#   depends_on = [null_resource.generate_ssh_key]
# }

# Route53 DNS Module (works with any cloud provider)
module "route53" {
  source = "./modules/route53"

  domain_name        = var.domain_name
  subdomain          = var.subdomain
  instance_public_ip = local.instance_public_ip
  dns_ttl            = var.dns_ttl

  tags = local.common_tags

  depends_on = [
    module.aws_n8n_server
    # module.azure_n8n_server,
    # module.digitalocean_n8n_server
  ]
}

# Monitoring Module (Production Feature)
module "monitoring" {
  count  = var.cloud_provider == "aws" ? 1 : 0
  source = "./modules/monitoring"
  
  instance_name    = var.instance_name
  instance_id      = local.instance_id
  domain_name      = var.domain_name
  aws_region       = var.aws_region
  sns_topic_name   = "${var.instance_name}-alerts"
  alert_email      = var.letsencrypt_email
  
  tags = local.common_tags
  
  depends_on = [
    module.aws_n8n_server
  ]
}

# Backup Module (Production Feature)
module "backup" {
  count  = var.cloud_provider == "aws" ? 1 : 0
  source = "./modules/backup"
  
  project_name         = "n8n-multicloud"
  environment          = var.environment
  ebs_volume_arn       = length(module.aws_n8n_server) > 0 ? module.aws_n8n_server[0].ebs_volume_arn : ""
  notification_email   = var.letsencrypt_email
  
  tags = local.common_tags
  
  depends_on = [
    module.aws_n8n_server
  ]
}

# Local values for conditional outputs
locals {
  instance_public_ip = var.cloud_provider == "aws" ? (
    length(module.aws_n8n_server) > 0 ? module.aws_n8n_server[0].instance_public_ip : ""
  ) : ""
  # Commented out for AWS-only testing:
  # ) : var.cloud_provider == "azure" ? (
  #   length(module.azure_n8n_server) > 0 ? module.azure_n8n_server[0].instance_public_ip : ""
  # ) : var.cloud_provider == "digitalocean" ? (
  #   length(module.digitalocean_n8n_server) > 0 ? module.digitalocean_n8n_server[0].instance_public_ip : ""
  # ) : ""

  ssh_command = var.cloud_provider == "aws" ? (
    length(module.aws_n8n_server) > 0 ? module.aws_n8n_server[0].ssh_command : ""
  ) : ""
  # Commented out for AWS-only testing:
  # ) : var.cloud_provider == "azure" ? (
  #   length(module.azure_n8n_server) > 0 ? module.azure_n8n_server[0].ssh_command : ""
  # ) : var.cloud_provider == "digitalocean" ? (
  #   length(module.digitalocean_n8n_server) > 0 ? module.digitalocean_n8n_server[0].ssh_command : ""
  # ) : ""

  instance_id = var.cloud_provider == "aws" ? (
    length(module.aws_n8n_server) > 0 ? module.aws_n8n_server[0].instance_id : ""
  ) : ""
  # Commented out for AWS-only testing:
  # ) : var.cloud_provider == "azure" ? (
  #   length(module.azure_n8n_server) > 0 ? module.azure_n8n_server[0].instance_id : ""
  # ) : var.cloud_provider == "digitalocean" ? (
  #   length(module.digitalocean_n8n_server) > 0 ? module.digitalocean_n8n_server[0].instance_id : ""
  # ) : ""
}
