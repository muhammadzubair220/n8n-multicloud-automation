# Route53 DNS Configuration Module
# This module manages DNS records for the n8n deployment

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.70"
    }
  }
}

# Data source to get existing hosted zone
data "aws_route53_zone" "main" {
  name         = var.domain_name
  private_zone = false
}

# A record for subdomain (e.g., n8n.yourdomain.com)
resource "aws_route53_record" "n8n" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = var.subdomain
  type    = "A"
  ttl     = var.dns_ttl
  records = [var.instance_public_ip]
}