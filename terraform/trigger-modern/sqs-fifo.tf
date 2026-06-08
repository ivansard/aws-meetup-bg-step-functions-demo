# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes.html
# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-batching-concurrency.html
# messageGroupId = cityId ensures per-city ordering without coupling cities.
# Each city's messages are processed in sequence; cities are independent of each other.

resource "aws_sqs_queue" "events_fifo_dlq" {
  name                        = "meetupmailer-events-dlq-${var.project_tag}.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  tags                        = { Workshop = var.project_tag }
}

resource "aws_sqs_queue" "events_fifo" {
  name                        = "meetupmailer-events-${var.project_tag}.fifo"
  fifo_queue                  = true
  content_based_deduplication = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.events_fifo_dlq.arn
    maxReceiveCount     = 3
  })

  tags = { Workshop = var.project_tag }
}
