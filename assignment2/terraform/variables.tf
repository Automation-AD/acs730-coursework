variable "aws_region" {
  type        = string
  description = "AWS region"
}

variable "instance_count" {
  type        = number
  description = "Number of web servers that Ansible configures"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type"
}

variable "instance_profile" {
  type        = string
  description = "Instance profile that lets SSM reach the instance"
}

variable "golden_ami_id" {
  type        = string
  description = "Set to launch one instance from the golden AMI"
  default     = ""
}
