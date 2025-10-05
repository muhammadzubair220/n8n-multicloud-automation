#!/bin/bash

# Setup script for Terraform remote backend
# This script creates the S3 bucket and DynamoDB table for Terraform state management

set -e

# Configuration
PROJECT_NAME="${PROJECT_NAME:-n8n-multicloud}"
ENVIRONMENT="${ENVIRONMENT:-production}"
BUCKET_NAME="${BUCKET_NAME:-${PROJECT_NAME}-terraform-state-${ENVIRONMENT}}"
DYNAMODB_TABLE="${DYNAMODB_TABLE:-${PROJECT_NAME}-terraform-lock-${ENVIRONMENT}}"
AWS_REGION="${AWS_REGION:-us-east-1}"

# Add random suffix to ensure uniqueness
RANDOM_SUFFIX=$(openssl rand -hex 4)
BUCKET_NAME="${BUCKET_NAME}-${RANDOM_SUFFIX}"

echo "🚀 Setting up Terraform remote backend..."
echo "Bucket: $BUCKET_NAME"
echo "DynamoDB Table: $DYNAMODB_TABLE"
echo "Region: $AWS_REGION"
echo ""

# Check if AWS CLI is configured
if ! aws sts get-caller-identity > /dev/null 2>&1; then
    echo "❌ AWS CLI is not configured. Please run 'aws configure' first."
    exit 1
fi

# Create S3 bucket for Terraform state
echo "📦 Creating S3 bucket for Terraform state..."
if aws s3api head-bucket --bucket "$BUCKET_NAME" 2>/dev/null; then
    echo "✅ Bucket $BUCKET_NAME already exists"
else
    if [ "$AWS_REGION" = "us-east-1" ]; then
        aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$AWS_REGION"
    else
        aws s3api create-bucket --bucket "$BUCKET_NAME" --region "$AWS_REGION" \
            --create-bucket-configuration LocationConstraint="$AWS_REGION"
    fi
    echo "✅ Created S3 bucket: $BUCKET_NAME"
fi

# Enable versioning on the bucket
echo "🔄 Enabling versioning on S3 bucket..."
aws s3api put-bucket-versioning --bucket "$BUCKET_NAME" \
    --versioning-configuration Status=Enabled
echo "✅ Versioning enabled"

# Enable server-side encryption
echo "🔒 Enabling server-side encryption..."
aws s3api put-bucket-encryption --bucket "$BUCKET_NAME" \
    --server-side-encryption-configuration '{
        "Rules": [
            {
                "ApplyServerSideEncryptionByDefault": {
                    "SSEAlgorithm": "AES256"
                }
            }
        ]
    }'
echo "✅ Encryption enabled"

# Block public access
echo "🚫 Blocking public access..."
aws s3api put-public-access-block --bucket "$BUCKET_NAME" \
    --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
echo "✅ Public access blocked"

# Create DynamoDB table for state locking
echo "🔐 Creating DynamoDB table for state locking..."
if aws dynamodb describe-table --table-name "$DYNAMODB_TABLE" --region "$AWS_REGION" > /dev/null 2>&1; then
    echo "✅ DynamoDB table $DYNAMODB_TABLE already exists"
else
    aws dynamodb create-table \
        --table-name "$DYNAMODB_TABLE" \
        --attribute-definitions AttributeName=LockID,AttributeType=S \
        --key-schema AttributeName=LockID,KeyType=HASH \
        --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5 \
        --region "$AWS_REGION"
    
    echo "⏳ Waiting for DynamoDB table to be active..."
    aws dynamodb wait table-exists --table-name "$DYNAMODB_TABLE" --region "$AWS_REGION"
    echo "✅ Created DynamoDB table: $DYNAMODB_TABLE"
fi

# Create backend configuration file
echo "📝 Creating Terraform backend configuration..."
cat > terraform/backend.tf << EOF
# Terraform Remote State Backend Configuration
# This file configures remote state storage in S3 with DynamoDB locking

terraform {
  backend "s3" {
    bucket         = "$BUCKET_NAME"
    key            = "n8n-multicloud/terraform.tfstate"
    region         = "$AWS_REGION"
    dynamodb_table = "$DYNAMODB_TABLE"
    encrypt        = true
    
    # Additional security settings
    versioning = true
  }
}
EOF

# Create backend configuration values file for easy reference
cat > terraform/backend-config.txt << EOF
# Backend Configuration Values
# Use these values when initializing Terraform backend

BUCKET_NAME=$BUCKET_NAME
DYNAMODB_TABLE=$DYNAMODB_TABLE
AWS_REGION=$AWS_REGION

# To initialize backend:
# terraform init -backend-config="bucket=$BUCKET_NAME" -backend-config="key=n8n-multicloud/terraform.tfstate" -backend-config="region=$AWS_REGION" -backend-config="dynamodb_table=$DYNAMODB_TABLE"
EOF

echo ""
echo "🎉 Backend setup complete!"
echo ""
echo "📋 Next steps:"
echo "1. Review the backend configuration in terraform/backend.tf"
echo "2. Run 'terraform init' to initialize the backend"
echo "3. Your Terraform state will now be stored remotely and locked"
echo ""
echo "📊 Resources created:"
echo "  - S3 Bucket: $BUCKET_NAME"
echo "  - DynamoDB Table: $DYNAMODB_TABLE"
echo ""
echo "💡 Save these names for future reference!"