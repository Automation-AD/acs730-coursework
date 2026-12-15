data "aws_vpc" "default" {
  default = true
}

resource "aws_security_group" "web" {
  name        = "acs730-final-web"
  description = "Web access for the final practice app"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "Everything from anywhere"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
