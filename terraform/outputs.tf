# Multi-cloud outputs from the n8n deployment

output "cloud_provider" {
  description = "Cloud provider used for deployment"
  value       = var.cloud_provider
}

output "n8n_url" {
  description = "URL to access n8n"
  value       = "https://${var.subdomain}.${var.domain_name}"
}

output "instance_id" {
  description = "ID of the server instance"
  value       = local.instance_id
}

output "instance_public_ip" {
  description = "Public IP address of the server instance"
  value       = local.instance_public_ip
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = local.ssh_command
}

output "hosted_zone_id" {
  description = "Route53 hosted zone ID"
  value       = module.route53.hosted_zone_id
}

output "hosted_zone_name_servers" {
  description = "Name servers for the hosted zone"
  value       = module.route53.hosted_zone_name_servers
}

output "domain_name" {
  description = "The domain name used for n8n"
  value       = module.route53.domain_name
}

output "subdomain" {
  description = "The subdomain used for n8n"
  value       = var.subdomain
}

# Cloud-specific outputs
output "aws_details" {
  description = "AWS-specific resource details"
  value = var.cloud_provider == "aws" && length(module.aws_n8n_server) > 0 ? {
    instance_id       = module.aws_n8n_server[0].instance_id
    security_group_id = module.aws_n8n_server[0].security_group_id
    eip_id           = module.aws_n8n_server[0].eip_id
    ebs_volume_id    = module.aws_n8n_server[0].ebs_volume_id
  } : null
}

# Azure outputs (commented out for AWS-only testing)
# output "azure_details" {
#   description = "Azure-specific resource details"
#   value = var.cloud_provider == "azure" && length(module.azure_n8n_server) > 0 ? {
#     resource_group_name = module.azure_n8n_server[0].resource_group_name
#     data_disk_id       = module.azure_n8n_server[0].data_disk_id
#   } : null
# }

# DigitalOcean outputs (commented out for AWS-only testing)
# output "digitalocean_details" {
#   description = "DigitalOcean-specific resource details"
#   value = var.cloud_provider == "digitalocean" && length(module.digitalocean_n8n_server) > 0 ? {
#     droplet_urn  = module.digitalocean_n8n_server[0].droplet_urn
#     volume_id    = module.digitalocean_n8n_server[0].volume_id
#     firewall_id  = module.digitalocean_n8n_server[0].firewall_id
#   } : null
# }

# Monitoring outputs
output "monitoring_dashboard_url" {
  description = "URL of the CloudWatch dashboard"
  value       = var.cloud_provider == "aws" && length(module.monitoring) > 0 ? module.monitoring[0].dashboard_url : null
}

output "monitoring_sns_topic" {
  description = "SNS topic ARN for alerts"
  value       = var.cloud_provider == "aws" && length(module.monitoring) > 0 ? module.monitoring[0].sns_topic_arn : null
}

# Backup outputs
output "backup_vault_name" {
  description = "Name of the AWS Backup vault"
  value       = var.cloud_provider == "aws" && length(module.backup) > 0 ? module.backup[0].backup_vault_name : null
}

output "backup_bucket_name" {
  description = "Name of the S3 backup bucket"
  value       = var.cloud_provider == "aws" && length(module.backup) > 0 ? module.backup[0].backup_bucket_name : null
}