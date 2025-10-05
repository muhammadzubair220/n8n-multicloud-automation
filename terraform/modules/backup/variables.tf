# Backup Module Variables

variable "project_name" {
  description = "Name of the project"
  type        = string
  default     = "n8n-multicloud"
}

variable "environment" {
  description = "Environment name (e.g., production, staging)"
  type        = string
  default     = "production"
}

variable "ebs_volume_arn" {
  description = "ARN of the EBS volume to backup"
  type        = string
}

variable "backup_schedule" {
  description = "Cron expression for backup schedule"
  type        = string
  default     = "cron(0 3 * * ? *)"  # Daily at 3 AM UTC
}

variable "custom_backup_schedule" {
  description = "Cron expression for custom backup operations"
  type        = string
  default     = "cron(0 4 * * ? *)"  # Daily at 4 AM UTC
}

variable "backup_retention_days" {
  description = "Number of days to retain backups"
  type        = number
  default     = 30
}

variable "cold_storage_after_days" {
  description = "Number of days after which to move backups to cold storage"
  type        = number
  default     = 7
}

variable "notification_email" {
  description = "Email address for backup notifications"
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}