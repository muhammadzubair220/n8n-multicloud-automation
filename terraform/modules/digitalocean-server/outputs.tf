# Output values from DigitalOcean n8n server module

output "instance_id" {
  description = "ID of the DigitalOcean droplet"
  value       = digitalocean_droplet.n8n.id
}

output "instance_public_ip" {
  description = "Public IP address of the droplet"
  value       = digitalocean_droplet.n8n.ipv4_address
}

output "instance_private_ip" {
  description = "Private IP address of the droplet"
  value       = digitalocean_droplet.n8n.ipv4_address_private
}

output "droplet_urn" {
  description = "URN of the droplet"
  value       = digitalocean_droplet.n8n.urn
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${var.key_pair_name}.pem root@${digitalocean_droplet.n8n.ipv4_address}"
}

output "n8n_url" {
  description = "URL to access n8n"
  value       = "https://${var.subdomain}.${var.domain_name}"
}

output "volume_id" {
  description = "ID of the data volume"
  value       = digitalocean_volume.n8n_data.id
}

output "firewall_id" {
  description = "ID of the firewall"
  value       = digitalocean_firewall.n8n.id
}