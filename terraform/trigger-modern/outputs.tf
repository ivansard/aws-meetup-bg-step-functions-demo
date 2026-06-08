# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes.html

output "modern_queue_url" {
  description = "URL of the modern SQS FIFO queue."
  value       = aws_sqs_queue.events_fifo.url
}
