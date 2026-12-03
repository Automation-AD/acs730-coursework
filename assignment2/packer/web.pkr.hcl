packer {
  required_version = "1.11.2"
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "= 1.3.9"
    }
    ansible = {
      source  = "github.com/hashicorp/ansible"
      version = "= 1.1.3"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

locals {
  stamp = formatdate("YYYYMMDD-hhmmss", timestamp())
}

source "amazon-ebs" "web" {
  region        = var.aws_region
  instance_type = var.instance_type
  ssh_username  = "ec2-user"
  ami_name      = "acs730-a2-web-${local.stamp}"

  temporary_security_group_source_public_ip = true

  source_ami_filter {
    filters = {
      name                = "al2023-ami-2023.*-kernel-6.1-x86_64"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
    owners      = ["amazon"]
    most_recent = true
  }

  tags = {
    Name       = "acs730-a2-web-${local.stamp}"
    Assignment = "assignment2"
  }

  snapshot_tags = {
    Name       = "acs730-a2-web-${local.stamp}"
    Assignment = "assignment2"
  }
}

build {
  name    = "golden-web"
  sources = ["source.amazon-ebs.web"]

  provisioner "ansible" {
    playbook_file    = "${path.root}/../ansible/site.yml"
    user             = "ec2-user"
    use_proxy        = false
    ansible_env_vars = ["ANSIBLE_HOST_KEY_CHECKING=False"]
    extra_arguments = [
      "--scp-extra-args", "'-O'",
      "--extra-vars", "build_tag=golden-ami"
    ]
  }
}
