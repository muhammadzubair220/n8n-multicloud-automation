# Output values from Azure n8n server module

output "instance_id" {
  description = "ID of the Azure VM"
  value       = azurerm_linux_virtual_machine.n8n.id
}

output "instance_public_ip" {
  description = "Public IP address of the Azure VM"
  value       = azurerm_public_ip.n8n.ip_address
}

output "instance_private_ip" {
  description = "Private IP address of the Azure VM"
  value       = azurerm_network_interface.n8n.private_ip_address
}

output "instance_fqdn" {
  description = "FQDN of the Azure VM"
  value       = azurerm_public_ip.n8n.fqdn
}

output "resource_group_name" {
  description = "Name of the resource group"
  value       = azurerm_resource_group.n8n.name
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${var.key_pair_name}.pem azureuser@${azurerm_public_ip.n8n.ip_address}"
}

output "n8n_url" {
  description = "URL to access n8n"
  value       = "https://${var.subdomain}.${var.domain_name}"
}

output "data_disk_id" {
  description = "ID of the data disk"
  value       = azurerm_managed_disk.n8n_data.id
}