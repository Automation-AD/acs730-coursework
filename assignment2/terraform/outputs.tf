output "web_public_ips" {
  value = aws_instance.web[*].public_ip
}

output "golden_public_ip" {
  value = one(aws_instance.golden[*].public_ip)
}
