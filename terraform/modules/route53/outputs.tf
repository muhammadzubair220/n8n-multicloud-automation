# Route53 Module Outputs

output "hosted_zone_id" {
  description = "The hosted zone ID"
  value       = data.aws_route53_zone.main.zone_id
}

output "hosted_zone_name_servers" {
  description = "The name servers for the hosted zone"
  value       = data.aws_route53_zone.main.name_servers
}

output "domain_name" {
  description = "The domain name"
  value       = var.domain_name
}

output "subdomain_fqdn" {
  description = "The fully qualified domain name for the subdomain"
  value       = "${var.subdomain}.${var.domain_name}"
}