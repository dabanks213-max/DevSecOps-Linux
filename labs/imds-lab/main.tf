terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "imds-lab"
    }
  }
}

# ---------------------------------------------------------------------------
# Networking: use the default VPC, in an AZ that supports the instance type
# ---------------------------------------------------------------------------
data "aws_vpc" "default" {
  default = true
}

data "aws_ec2_instance_type_offerings" "supported" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = [var.instance_type]
  }
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
  filter {
    name   = "availability-zone"
    values = data.aws_ec2_instance_type_offerings.supported.locations
  }
}

# Latest Amazon Linux 2023 (has the AWS CLI and SSM agent preinstalled)
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

# ---------------------------------------------------------------------------
# The "target": a private bucket with a fake secret in it
# ---------------------------------------------------------------------------
resource "aws_s3_bucket" "lab" {
  bucket_prefix = "imds-lab-"
  force_destroy = true # lets terraform destroy delete it even with objects inside
}

resource "aws_s3_object" "fake_secret" {
  bucket  = aws_s3_bucket.lab.id
  key     = "fake-secret.txt"
  content = "If you can read this, so can anyone holding this instance's role credentials.\n"
}

# ---------------------------------------------------------------------------
# IAM role for the instance (this is what IMDS hands out credentials for)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lab" {
  name_prefix        = "imds-lab-"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

# Lets you connect with Session Manager — no SSH, no open ports
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.lab.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# BEFORE (least_privilege = false): read access to EVERY bucket in the account
resource "aws_iam_role_policy_attachment" "s3_broad" {
  count      = var.least_privilege ? 0 : 1
  role       = aws_iam_role.lab.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"
}

# AFTER (least_privilege = true): read access to the lab bucket only
data "aws_iam_policy_document" "s3_scoped" {
  statement {
    sid       = "ListLabBucket"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.lab.arn]
  }
  statement {
    sid       = "ReadLabObjects"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.lab.arn}/*"]
  }
}

resource "aws_iam_role_policy" "s3_scoped" {
  count  = var.least_privilege ? 1 : 0
  name   = "s3-lab-bucket-read-only"
  role   = aws_iam_role.lab.id
  policy = data.aws_iam_policy_document.s3_scoped.json
}

resource "aws_iam_instance_profile" "lab" {
  name_prefix = "imds-lab-"
  role        = aws_iam_role.lab.name
}

# ---------------------------------------------------------------------------
# Security group: no inbound by default (SSM only). SSH opens only if my_ip set.
# ---------------------------------------------------------------------------
resource "aws_security_group" "lab" {
  name_prefix = "imds-lab-"
  description = "IMDS lab instance"
  vpc_id      = data.aws_vpc.default.id

  dynamic "ingress" {
    for_each = var.my_ip == null ? [] : [var.my_ip]
    content {
      description = "SSH from my IP only"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = ["${ingress.value}/32"]
    }
  }

  egress {
    description = "Outbound (needed for SSM, dnf, and AWS API calls)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# ---------------------------------------------------------------------------
# The instance
# ---------------------------------------------------------------------------
resource "aws_instance" "lab" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = var.instance_type
  subnet_id                   = data.aws_subnets.default.ids[0]
  vpc_security_group_ids      = [aws_security_group.lab.id]
  iam_instance_profile        = aws_iam_instance_profile.lab.name
  key_name                    = var.key_name
  associate_public_ip_address = true

  # The Part C toggle. Changing these updates the instance in place.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = var.imds_tokens # "optional" = v1 allowed, "required" = v2 only
    http_put_response_hop_limit = var.imds_hop_limit
  }

  root_block_device {
    encrypted = true
  }

  user_data = <<-EOF
    #!/bin/bash
    dnf install -y strace
  EOF

  tags = {
    Name = "imds-lab"
  }
}
