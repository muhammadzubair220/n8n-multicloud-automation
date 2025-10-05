# n8n Server Module
# This module creates all resources needed for a single n8n server deployment

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# Data sources
data "aws_vpc" "selected" {
  id      = var.vpc_id != "" ? var.vpc_id : null
  default = var.vpc_id == "" ? true : null
}

data "aws_subnets" "selected" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.selected.id]
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Security Group
resource "aws_security_group" "n8n_sg" {
  name_prefix = "${var.name_prefix}-"
  description = "Security group for n8n server"
  vpc_id      = data.aws_vpc.selected.id

  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.ssh_cidr]
  }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.instance_name}-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# SSH Key Pair
resource "aws_key_pair" "n8n_key" {
  key_name   = var.key_pair_name
  public_key = file("${path.root}/${var.key_pair_name}.pub")

  tags = merge(var.tags, {
    Name = var.key_pair_name
  })

  lifecycle {
    ignore_changes = [public_key]
  }
}

# EC2 Instance
resource "aws_instance" "n8n_server" {
  ami                    = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name              = aws_key_pair.n8n_key.key_name
  vpc_security_group_ids = [aws_security_group.n8n_sg.id]
  subnet_id             = data.aws_subnets.selected.ids[0]

  monitoring    = var.detailed_monitoring
  ebs_optimized = var.instance_type != "t2.micro"

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
    http_put_response_hop_limit = 1
  }

  user_data = base64encode(templatefile("${path.module}/user-data.sh", {
    domain_name       = var.domain_name
    subdomain         = var.subdomain
    letsencrypt_email = var.letsencrypt_email
    aws_region        = var.aws_region
  }))

  root_block_device {
    volume_type           = "gp2"
    volume_size           = var.root_volume_size
    delete_on_termination = true
    encrypted             = true

    tags = merge(var.tags, {
      Name = "${var.instance_name}-root"
    })
  }

  tags = merge(var.tags, {
    Name        = var.instance_name
    Environment = var.environment
    Application = "n8n"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# Elastic IP
resource "aws_eip" "n8n_eip" {
  instance = aws_instance.n8n_server.id
  domain   = "vpc"

  tags = merge(var.tags, {
    Name = "${var.instance_name}-eip"
  })

  depends_on = [aws_instance.n8n_server]
}

# EBS Volume for persistent data
resource "aws_ebs_volume" "n8n_data" {
  availability_zone = aws_instance.n8n_server.availability_zone
  size              = var.ebs_volume_size
  type              = var.ebs_volume_type
  encrypted         = true

  tags = merge(var.tags, {
    Name = "${var.instance_name}-data"
  })
}

# Attach EBS volume
resource "aws_volume_attachment" "n8n_data_attachment" {
  device_name = "/dev/xvdf"
  volume_id   = aws_ebs_volume.n8n_data.id
  instance_id = aws_instance.n8n_server.id

  skip_destroy = var.preserve_data_volume
}