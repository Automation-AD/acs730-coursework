data "aws_caller_identity" "current" {}

resource "aws_kms_key" "alerts" {
  description         = "Encrypts the ${var.project} alert topic"
  enable_key_rotation = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "Account"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-alerts"
  kms_master_key_id = aws_kms_key.alerts.arn
  tags              = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "unavailable_replicas" {
  alarm_name          = "${var.project}-unavailable-replicas"
  alarm_description   = "Pods of acs730-web are not becoming available"
  namespace           = "ACS730/FinalPractice"
  metric_name         = "UnavailableReplicas"
  dimensions          = { Deployment = "acs730-web" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  tags                = local.common_tags
}
