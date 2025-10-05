# Backup Module Outputs

output "backup_vault_name" {
  description = "Name of the AWS Backup vault"
  value       = aws_backup_vault.n8n_backup_vault.name
}

output "backup_vault_arn" {
  description = "ARN of the AWS Backup vault"
  value       = aws_backup_vault.n8n_backup_vault.arn
}

output "backup_plan_id" {
  description = "ID of the backup plan"
  value       = aws_backup_plan.n8n_backup_plan.id
}

output "backup_bucket_name" {
  description = "Name of the S3 backup bucket"
  value       = aws_s3_bucket.backup_bucket.bucket
}

output "backup_bucket_arn" {
  description = "ARN of the S3 backup bucket"
  value       = aws_s3_bucket.backup_bucket.arn
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic for backup notifications"
  value       = aws_sns_topic.backup_notifications.arn
}

output "kms_key_id" {
  description = "ID of the KMS key used for backup encryption"
  value       = aws_kms_key.backup_key.key_id
}

output "lambda_function_name" {
  description = "Name of the backup Lambda function"
  value       = aws_lambda_function.backup_lambda.function_name
}