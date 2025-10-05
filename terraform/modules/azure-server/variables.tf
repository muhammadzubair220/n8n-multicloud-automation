# Input variables for Azure n8n server module

variable "domain_name" {
  description = "The primary domain name for the n8n deployment"
  type        = string
}

variable "subdomain" {
  description = "The subdomain for n8n"
  type        = string
  default     = "n8n"
}

variable "azure_region" {
  description = "Azure region for deployment"
  type        = string
  default     = "East US"
}

variable "vm_size" {
  description = "Azure VM size (e.g., Standard_B1s for low cost)"
  type        = string
  default     = "Standard_B1s"
}

variable "instance_name" {
  description = "Name for the VM instance"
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
  default     = "*"
}

variable "data_disk_size" {
  description = "Size of the data disk in GB"
  type        = number
  default     = 30
}

variable "name_prefix" {
  description = "Prefix for resource names"
  type        = string
  default     = "n8n"
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}