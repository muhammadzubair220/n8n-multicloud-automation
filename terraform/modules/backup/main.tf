# Simple AWS Backup Module for n8n Deployment

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Random suffix for unique naming
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# S3 bucket for backup storage
resource "aws_s3_bucket" "backup_bucket" {
  bucket = "${var.project_name}-${var.environment}-backups-${random_id.bucket_suffix.hex}"

  tags = merge(var.tags, {
    Name        = "${var.project_name}-${var.environment}-backups"
    Purpose     = "n8n-backups"
    Environment = var.environment
  })
}

# S3 bucket versioning
resource "aws_s3_bucket_versioning" "backup_bucket_versioning" {
  bucket = aws_s3_bucket.backup_bucket.id
  versioning_configuration {
    status = "Enabled"
  }
}

# S3 bucket encryption
resource "aws_s3_bucket_server_side_encryption_configuration" "backup_bucket_encryption" {
  bucket = aws_s3_bucket.backup_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# S3 bucket lifecycle configuration
resource "aws_s3_bucket_lifecycle_configuration" "backup_bucket_lifecycle" {
  bucket = aws_s3_bucket.backup_bucket.id

  rule {
    id     = "backup_lifecycle"
    status = "Enabled"

    filter {
      prefix = ""
    }

    expiration {
      days = var.backup_retention_days
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# AWS Backup vault
resource "aws_backup_vault" "n8n_backup_vault" {
  name        = "${var.project_name}-${var.environment}-vault"
  kms_key_arn = aws_kms_key.backup_key.arn

  tags = merge(var.tags, {
    Name        = "${var.project_name}-${var.environment}-backup-vault"
    Environment = var.environment
  })
}

# KMS key for backup encryption
resource "aws_kms_key" "backup_key" {
  description             = "KMS key for ${var.project_name} ${var.environment} backups"
  deletion_window_in_days = 7

  tags = merge(var.tags, {
    Name        = "${var.project_name}-${var.environment}-backup-key"
    Environment = var.environment
  })
}

resource "aws_kms_alias" "backup_key_alias" {
  name          = "alias/${var.project_name}-${var.environment}-backup-key"
  target_key_id = aws_kms_key.backup_key.key_id
}

# IAM role for AWS Backup
resource "aws_iam_role" "backup_role" {
  name = "${var.project_name}-${var.environment}-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "backup.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

# Attach AWS Backup service role policy
resource "aws_iam_role_policy_attachment" "backup_policy" {
  role       = aws_iam_role.backup_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

# Backup plan
resource "aws_backup_plan" "n8n_backup_plan" {
  name = "${var.project_name}-${var.environment}-backup-plan"

  rule {
    rule_name         = "daily_backups"
    target_vault_name = aws_backup_vault.n8n_backup_vault.name
    schedule          = var.backup_schedule

    lifecycle {
      cold_storage_after = var.cold_storage_after_days
      delete_after       = var.backup_retention_days
    }

    recovery_point_tags = merge(var.tags, {
      BackupType = "automated"
    })
  }

  rule {
    rule_name         = "weekly_backups"
    target_vault_name = aws_backup_vault.n8n_backup_vault.name
    schedule          = "cron(0 2 ? * SUN *)"  # Weekly on Sunday at 2 AM

    lifecycle {
      cold_storage_after = 30
      delete_after       = 90
    }

    recovery_point_tags = merge(var.tags, {
      BackupType = "weekly"
    })
  }

  tags = merge(var.tags, {
    Name        = "${var.project_name}-${var.environment}-backup-plan"
    Environment = var.environment
  })
}

# Backup selection
resource "aws_backup_selection" "n8n_backup_selection" {
  iam_role_arn = aws_iam_role.backup_role.arn
  name         = "${var.project_name}-${var.environment}-backup-selection"
  plan_id      = aws_backup_plan.n8n_backup_plan.id

  resources = [
    var.ebs_volume_arn
  ]

  condition {
    string_equals {
      key   = "aws:ResourceTag/Environment"
      value = var.environment
    }
  }

  condition {
    string_equals {
      key   = "aws:ResourceTag/BackupEnabled"
      value = "true"
    }
  }
}

# SNS topic for backup notifications
resource "aws_sns_topic" "backup_notifications" {
  name = "${var.project_name}-${var.environment}-backup-notifications"

  tags = var.tags
}

# SNS topic subscription for email notifications
resource "aws_sns_topic_subscription" "backup_email_notification" {
  count     = var.notification_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.backup_notifications.arn
  protocol  = "email"
  endpoint  = var.notification_email
}

# EventBridge rule for backup job state changes
resource "aws_cloudwatch_event_rule" "backup_job_events" {
  name        = "${var.project_name}-${var.environment}-backup-events"
  description = "Capture backup job state changes"

  event_pattern = jsonencode({
    source      = ["aws.backup"]
    detail-type = ["Backup Job State Change"]
    detail = {
      state = ["COMPLETED", "FAILED", "ABORTED"]
    }
  })

  tags = var.tags
}

# EventBridge target to send notifications to SNS
resource "aws_cloudwatch_event_target" "backup_sns_target" {
  rule      = aws_cloudwatch_event_rule.backup_job_events.name
  target_id = "SendToSNS"
  arn       = aws_sns_topic.backup_notifications.arn

  input_transformer {
    input_paths = {
      state      = "$.detail.state"
      jobId      = "$.detail.backupJobId"
      vaultName  = "$.detail.backupVaultName"
      startTime  = "$.detail.startTime"
      endTime    = "$.detail.completionTime"
    }

    input_template = jsonencode({
      message = "Backup Job Status: <state>\nJob ID: <jobId>\nVault: <vaultName>\nStart Time: <startTime>\nEnd Time: <endTime>"
    })
  }
}

# IAM policy for EventBridge to publish to SNS
resource "aws_sns_topic_policy" "backup_notifications_policy" {
  arn = aws_sns_topic.backup_notifications.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "events.amazonaws.com"
        }
        Action   = "SNS:Publish"
        Resource = aws_sns_topic.backup_notifications.arn
      }
    ]
  })
}

# Lambda function for custom backup operations
resource "aws_lambda_function" "backup_lambda" {
  filename         = data.archive_file.backup_lambda_zip.output_path
  function_name    = "${var.project_name}-${var.environment}-backup-handler"
  role            = aws_iam_role.lambda_backup_role.arn
  handler         = "index.handler"
  source_code_hash = data.archive_file.backup_lambda_zip.output_base64sha256
  runtime         = "python3.9"
  timeout         = 300

  environment {
    variables = {
      BACKUP_BUCKET = aws_s3_bucket.backup_bucket.bucket
      SNS_TOPIC_ARN = aws_sns_topic.backup_notifications.arn
    }
  }

  tags = var.tags
}

# Lambda function code
data "archive_file" "backup_lambda_zip" {
  type        = "zip"
  output_path = "/tmp/backup_lambda.zip"
  source {
    content = templatefile("${path.module}/lambda/backup_handler.py", {
      backup_bucket = aws_s3_bucket.backup_bucket.bucket
    })
    filename = "index.py"
  }
}

# IAM role for Lambda function
resource "aws_iam_role" "lambda_backup_role" {
  name = "${var.project_name}-${var.environment}-lambda-backup-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

# IAM policy for Lambda function
resource "aws_iam_role_policy" "lambda_backup_policy" {
  name = "${var.project_name}-${var.environment}-lambda-backup-policy"
  role = aws_iam_role.lambda_backup_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.backup_bucket.arn,
          "${aws_s3_bucket.backup_bucket.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.backup_notifications.arn
      },
      {
        Effect = "Allow"
        Action = [
          "ec2:DescribeInstances",
          "ec2:DescribeVolumes",
          "ec2:CreateSnapshot",
          "ec2:DescribeSnapshots"
        ]
        Resource = "*"
      }
    ]
  })
}

# CloudWatch event rule to trigger Lambda for custom backups
resource "aws_cloudwatch_event_rule" "backup_schedule" {
  name                = "${var.project_name}-${var.environment}-custom-backup-schedule"
  description         = "Trigger custom backup Lambda function"
  schedule_expression = var.custom_backup_schedule

  tags = var.tags
}

# CloudWatch event target for Lambda
resource "aws_cloudwatch_event_target" "backup_lambda_target" {
  rule      = aws_cloudwatch_event_rule.backup_schedule.name
  target_id = "BackupLambdaTarget"
  arn       = aws_lambda_function.backup_lambda.arn
}

# Lambda permission for CloudWatch Events
resource "aws_lambda_permission" "allow_cloudwatch" {
  statement_id  = "AllowExecutionFromCloudWatch"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backup_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.backup_schedule.arn
}