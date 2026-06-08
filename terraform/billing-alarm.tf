# Ref: https://aws.amazon.com/cloudwatch/pricing/
# Billing metrics only exist in us-east-1 — this file uses the aws.us_east_1 provider alias.
# The $5 threshold protects the sandbox account from runaway demo costs.

resource "aws_sns_topic" "billing_alert" {
  provider = aws.us_east_1
  name     = "meetupmailer-billing-alert-${var.project_tag}"
  tags     = { Workshop = var.project_tag }
}

resource "aws_sns_topic_subscription" "billing_email" {
  provider  = aws.us_east_1
  topic_arn = aws_sns_topic.billing_alert.arn
  protocol  = "email"
  endpoint  = "ivan.ssardelic@gmail.com"
}

resource "aws_cloudwatch_metric_alarm" "billing" {
  provider            = aws.us_east_1
  alarm_name          = "meetupmailer-billing-${var.project_tag}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = 86400
  statistic           = "Maximum"
  threshold           = 5
  alarm_description   = "MeetupMailer demo: estimated charges exceeded $5 USD. Check and destroy if no longer needed."
  alarm_actions       = [aws_sns_topic.billing_alert.arn]

  dimensions = {
    Currency = "USD"
  }

  tags = { Workshop = var.project_tag }
}
