# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html
# LEGACY PATH — Standard SQS queue (no DLQ).
# No DLQ intentionally: shows the contrast with the modern path's native failure handling.
# Messages that fail processing are lost with no visibility — a teaching point.

resource "aws_sqs_queue" "legacy_standard" {
  name = "meetupmailer-legacy-${var.project_tag}"
  tags = { Workshop = var.project_tag }
}
