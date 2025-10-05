# Output values from n8n server module

output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.n8n_server.id
}

output "instance_public_ip" {
  description = "Public IP address of the EC2 instance"
  value       = aws_eip.n8n_eip.public_ip
}

output "instance_private_ip" {
  description = "Private IP address of the EC2 instance"
  value       = aws_instance.n8n_server.private_ip
}

output "instance_public_dns" {
  description = "Public DNS name of the EC2 instance"
  value       = aws_instance.n8n_server.public_dns
}

output "security_group_id" {
  description = "ID of the security group"
  value       = aws_security_group.n8n_sg.id
}

output "eip_id" {
  description = "Elastic IP allocation ID"
  value       = aws_eip.n8n_eip.id
}

output "ebs_volume_id" {
  description = "EBS volume ID for persistent data"
  value       = aws_ebs_volume.n8n_data.id
}

output "ebs_volume_arn" {
  description = "EBS volume ARN for backup configuration"
  value       = aws_ebs_volume.n8n_data.arn
}

output "key_pair_name" {
  description = "Name of the key pair used"
  value       = aws_key_pair.n8n_key.key_name
}

output "ssh_command" {
  description = "SSH command to connect to the instance"
  value       = "ssh -i ${var.key_pair_name}.pem ubuntu@${aws_eip.n8n_eip.public_ip}"
}

output "n8n_url" {
  description = "URL to access n8n"
  value       = "https://${var.subdomain}.${var.domain_name}"
}