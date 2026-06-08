# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html

output "legacy_queue_url" {
  description = "URL of the legacy SQS standard queue."
  value       = aws_sqs_queue.legacy_standard.url
}
