# Route53 Module Variables

variable "domain_name" {
  description = "The root domain name (e.g., n8m.click)"
  type        = string
}

variable "subdomain" {
  description = "The subdomain for n8n (e.g., n8n for n8n.n8m.click)"
  type        = string
  default     = "n8n"
}

variable "instance_public_ip" {
  description = "The public IP address of the EC2 instance"
  type        = string
}

variable "dns_ttl" {
  description = "TTL for DNS records in seconds"
  type        = number
  default     = 300
}

variable "tags" {
  description = "A map of tags to assign to the resources"
  type        = map(string)
  default     = {}
}