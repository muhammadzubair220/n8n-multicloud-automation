#!/bin/bash

# Enhanced Monitoring Setup Script for n8n Multi-Cloud Deployment
# This script sets up comprehensive monitoring, alerting, and logging

set -e

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
MONITORING_DIR="$PROJECT_ROOT/terraform/modules/monitoring"

# Default values
PROJECT_NAME="${PROJECT_NAME:-n8n-multicloud}"
ENVIRONMENT="${ENVIRONMENT:-production}"
AWS_REGION="${AWS_REGION:-us-east-1}"
ALERT_EMAIL="${ALERT_EMAIL:-admin@example.com}"
SLACK_WEBHOOK="${SLACK_WEBHOOK:-}"
SNS_TOPIC_NAME="${PROJECT_NAME}-${ENVIRONMENT}-alerts"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

log_info() {
    echo -e "${BLUE}ℹ️  $1${NC}"
}

log_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

log_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

log_error() {
    echo -e "${RED}❌ $1${NC}"
}

log_debug() {
    echo -e "${CYAN}🔍 $1${NC}"
}

echo "📊 Setting up comprehensive monitoring for n8n deployment..."
echo "Project: $PROJECT_NAME"
echo "Environment: $ENVIRONMENT"
echo "Region: $AWS_REGION"
echo ""

# Create monitoring module directory
mkdir -p "$MONITORING_DIR"

# Create CloudWatch monitoring configuration
log_info "Creating CloudWatch monitoring configuration..."
cat > "$MONITORING_DIR/main.tf" << 'EOF'
# CloudWatch Monitoring Module for n8n Deployment

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# SNS Topic for alerts
resource "aws_sns_topic" "alerts" {
  name = var.sns_topic_name

  tags = var.tags
}

# SNS Topic Subscription for email alerts
resource "aws_sns_topic_subscription" "email_alerts" {
  count     = var.alert_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# CloudWatch Log Group for n8n application logs
resource "aws_cloudwatch_log_group" "n8n_logs" {
  name              = "/aws/ec2/${var.instance_name}/n8n"
  retention_in_days = var.log_retention_days

  tags = var.tags
}

# CloudWatch Log Group for system logs
resource "aws_cloudwatch_log_group" "system_logs" {
  name              = "/aws/ec2/${var.instance_name}/system"
  retention_in_days = var.log_retention_days

  tags = var.tags
}

# CloudWatch Alarm for high CPU usage
resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.instance_name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = "300"
  statistic           = "Average"
  threshold           = "80"
  alarm_description   = "This metric monitors ec2 cpu utilization"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    InstanceId = var.instance_id
  }

  tags = var.tags
}

# CloudWatch Alarm for high memory usage
resource "aws_cloudwatch_metric_alarm" "high_memory" {
  alarm_name          = "${var.instance_name}-high-memory"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "MemoryUtilization"
  namespace           = "CWAgent"
  period              = "300"
  statistic           = "Average"
  threshold           = "85"
  alarm_description   = "This metric monitors memory utilization"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    InstanceId = var.instance_id
  }

  tags = var.tags
}

# CloudWatch Alarm for disk space
resource "aws_cloudwatch_metric_alarm" "high_disk_usage" {
  alarm_name          = "${var.instance_name}-high-disk-usage"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "DiskSpaceUtilization"
  namespace           = "CWAgent"
  period              = "300"
  statistic           = "Average"
  threshold           = "85"
  alarm_description   = "This metric monitors disk space utilization"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    InstanceId = var.instance_id
    MountPath  = "/"
  }

  tags = var.tags
}

# CloudWatch Alarm for instance status check
resource "aws_cloudwatch_metric_alarm" "instance_status_check" {
  alarm_name          = "${var.instance_name}-status-check-failed"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "StatusCheckFailed"
  namespace           = "AWS/EC2"
  period              = "300"
  statistic           = "Maximum"
  threshold           = "0"
  alarm_description   = "This metric monitors instance status check"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    InstanceId = var.instance_id
  }

  tags = var.tags
}

# CloudWatch Alarm for SSL certificate expiry (custom metric)
resource "aws_cloudwatch_metric_alarm" "ssl_cert_expiry" {
  alarm_name          = "${var.instance_name}-ssl-cert-expiry"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "SSLCertDaysToExpiry"
  namespace           = "Custom/SSL"
  period              = "86400"  # Daily check
  statistic           = "Average"
  threshold           = "30"     # Alert 30 days before expiry
  alarm_description   = "SSL certificate expires in less than 30 days"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  treat_missing_data  = "breaching"

  dimensions = {
    Domain = var.domain_name
  }

  tags = var.tags
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "n8n_dashboard" {
  dashboard_name = "${var.instance_name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/EC2", "CPUUtilization", "InstanceId", var.instance_id],
            ["CWAgent", "MemoryUtilization", "InstanceId", var.instance_id],
            ["CWAgent", "DiskSpaceUtilization", "InstanceId", var.instance_id, "MountPath", "/"]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          title   = "System Metrics"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6

        properties = {
          metrics = [
            ["AWS/EC2", "NetworkIn", "InstanceId", var.instance_id],
            [".", "NetworkOut", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          title   = "Network Traffic"
          period  = 300
        }
      }
    ]
  })
}

# IAM role for CloudWatch agent
resource "aws_iam_role" "cloudwatch_agent_role" {
  name = "${var.instance_name}-cloudwatch-agent-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = var.tags
}

# Attach CloudWatch agent policy
resource "aws_iam_role_policy_attachment" "cloudwatch_agent_policy" {
  role       = aws_iam_role.cloudwatch_agent_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

# Instance profile for CloudWatch agent
resource "aws_iam_instance_profile" "cloudwatch_agent_profile" {
  name = "${var.instance_name}-cloudwatch-agent-profile"
  role = aws_iam_role.cloudwatch_agent_role.name

  tags = var.tags
}
EOF

# Create variables file for monitoring module
log_info "Creating monitoring module variables..."
cat > "$MONITORING_DIR/variables.tf" << 'EOF'
variable "instance_name" {
  description = "Name of the EC2 instance"
  type        = string
}

variable "instance_id" {
  description = "ID of the EC2 instance to monitor"
  type        = string
}

variable "domain_name" {
  description = "Domain name for SSL monitoring"
  type        = string
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "sns_topic_name" {
  description = "Name of the SNS topic for alerts"
  type        = string
}

variable "alert_email" {
  description = "Email address for alerts"
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Number of days to retain logs"
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
EOF

# Create outputs file for monitoring module
log_info "Creating monitoring module outputs..."
cat > "$MONITORING_DIR/outputs.tf" << 'EOF'
output "sns_topic_arn" {
  description = "ARN of the SNS topic for alerts"
  value       = aws_sns_topic.alerts.arn
}

output "cloudwatch_log_group_names" {
  description = "Names of the CloudWatch log groups"
  value = {
    n8n_logs    = aws_cloudwatch_log_group.n8n_logs.name
    system_logs = aws_cloudwatch_log_group.system_logs.name
  }
}

output "dashboard_url" {
  description = "URL of the CloudWatch dashboard"
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.n8n_dashboard.dashboard_name}"
}

output "cloudwatch_agent_instance_profile_name" {
  description = "Name of the IAM instance profile for CloudWatch agent"
  value       = aws_iam_instance_profile.cloudwatch_agent_profile.name
}
EOF

# Create CloudWatch agent configuration
log_info "Creating CloudWatch agent configuration..."
mkdir -p "$PROJECT_ROOT/config"
cat > "$PROJECT_ROOT/config/cloudwatch-agent-config.json" << 'EOF'
{
  "agent": {
    "metrics_collection_interval": 300,
    "run_as_user": "cwagent"
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          {
            "file_path": "/var/log/user-data.log",
            "log_group_name": "/aws/ec2/{instance_name}/system",
            "log_stream_name": "{instance_id}/user-data",
            "timezone": "UTC"
          },
          {
            "file_path": "/opt/n8n/logs/*.log",
            "log_group_name": "/aws/ec2/{instance_name}/n8n",
            "log_stream_name": "{instance_id}/n8n-app",
            "timezone": "UTC"
          }
        ]
      }
    }
  },
  "metrics": {
    "namespace": "CWAgent",
    "metrics_collected": {
      "cpu": {
        "measurement": [
          "cpu_usage_idle",
          "cpu_usage_iowait",
          "cpu_usage_user",
          "cpu_usage_system"
        ],
        "metrics_collection_interval": 300,
        "totalcpu": false
      },
      "disk": {
        "measurement": [
          "used_percent"
        ],
        "metrics_collection_interval": 300,
        "resources": [
          "*"
        ]
      },
      "diskio": {
        "measurement": [
          "io_time"
        ],
        "metrics_collection_interval": 300,
        "resources": [
          "*"
        ]
      },
      "mem": {
        "measurement": [
          "mem_used_percent"
        ],
        "metrics_collection_interval": 300
      },
      "netstat": {
        "measurement": [
          "tcp_established",
          "tcp_time_wait"
        ],
        "metrics_collection_interval": 300
      },
      "swap": {
        "measurement": [
          "swap_used_percent"
        ],
        "metrics_collection_interval": 300
      }
    }
  }
}
EOF

# Create SSL certificate monitoring script
log_info "Creating SSL certificate monitoring script..."
cat > "$PROJECT_ROOT/scripts/ssl-cert-monitor.sh" << 'EOF'
#!/bin/bash

# SSL Certificate Monitoring Script
# This script checks SSL certificate expiry and sends metrics to CloudWatch

DOMAIN="${1:-n8n.n8m.click}"
AWS_REGION="${AWS_REGION:-us-east-1}"

# Get certificate expiry date
EXPIRY_DATE=$(echo | openssl s_client -servername "$DOMAIN" -connect "$DOMAIN:443" 2>/dev/null | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)

if [ -n "$EXPIRY_DATE" ]; then
    # Calculate days until expiry
    EXPIRY_TIMESTAMP=$(date -d "$EXPIRY_DATE" +%s)
    CURRENT_TIMESTAMP=$(date +%s)
    DAYS_TO_EXPIRY=$(( (EXPIRY_TIMESTAMP - CURRENT_TIMESTAMP) / 86400 ))
    
    # Send metric to CloudWatch
    aws cloudwatch put-metric-data \
        --namespace "Custom/SSL" \
        --metric-data MetricName=SSLCertDaysToExpiry,Value=$DAYS_TO_EXPIRY,Unit=Count,Dimensions=Domain=$DOMAIN \
        --region "$AWS_REGION"
    
    echo "SSL certificate for $DOMAIN expires in $DAYS_TO_EXPIRY days"
else
    echo "Failed to get SSL certificate information for $DOMAIN"
    # Send error metric
    aws cloudwatch put-metric-data \
        --namespace "Custom/SSL" \
        --metric-data MetricName=SSLCertCheckFailed,Value=1,Unit=Count,Dimensions=Domain=$DOMAIN \
        --region "$AWS_REGION"
fi
EOF

chmod +x "$PROJECT_ROOT/scripts/ssl-cert-monitor.sh"

log_success "Monitoring setup complete!"
echo ""
echo "📊 Created monitoring components:"
echo "  - CloudWatch alarms for CPU, memory, disk, and status"
echo "  - SNS topic for alerts: $SNS_TOPIC_NAME"
echo "  - CloudWatch dashboard for system metrics"
echo "  - CloudWatch agent configuration"
echo "  - SSL certificate monitoring script"
echo ""
echo "📝 Files created:"
echo "  - terraform/modules/monitoring/ (Terraform monitoring module)"
echo "  - config/cloudwatch-agent-config.json (CloudWatch agent config)"
echo "  - scripts/ssl-cert-monitor.sh (SSL monitoring script)"
echo ""
echo "🔧 Next steps:"
echo "1. Add monitoring module to your main Terraform configuration"
echo "2. Apply Terraform changes to create monitoring resources"
echo "3. Install CloudWatch agent on your EC2 instance"
echo "4. Set up cron job for SSL certificate monitoring"
echo ""
echo "📧 Email alerts will be sent to: $ALERT_EMAIL"
log_warning "Don't forget to confirm the SNS email subscription!"