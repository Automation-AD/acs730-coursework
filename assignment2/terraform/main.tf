terraform {
  required_version = "1.10.3"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "5.100.0"
    }
  }

  backend "s3" {
    bucket       = "acs730-tfstate-077932765602"
    key          = "assignment2/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "web" {
  name        = "acs730-a2-web-sg"
  description = "Assignment 2 web servers, HTTP only"

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "acs730-a2-web-sg", Assignment = "assignment2" }
}

resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = var.instance_profile

  tags = {
    Name       = "a2-web-${count.index}"
    Assignment = "assignment2"
    Role       = "web"
  }
}

resource "aws_instance" "golden" {
  count                  = var.golden_ami_id == "" ? 0 : 1
  ami                    = var.golden_ami_id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = var.instance_profile

  tags = {
    Name       = "a2-golden"
    Assignment = "assignment2"
    Role       = "golden"
  }
}
