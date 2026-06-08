# MODERN PATH — SQS FIFO + EventBridge Pipe → Step Functions.
# Teaching point: zero compute, native SQS retry + DLQ, IAM-only security,
# FIFO ordering by messageGroupId. FIRE_AND_FORGET = no sync polling cost.
# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-event-target.html
# Ref: https://docs.aws.amazon.com/eventbridge/latest/pipes-reference/API_PipeTargetStateMachineParameters.html
# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-error-troubleshooting.html

resource "aws_iam_role" "pipe" {
  name = "meetupmailer-pipe-${var.project_tag}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "pipes.amazonaws.com" }
    }]
  })

  tags = { Workshop = var.project_tag }
}

resource "aws_iam_role_policy" "pipe" {
  name = "meetupmailer-pipe-policy-${var.project_tag}"
  role = aws_iam_role.pipe.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.events_fifo.arn
      },
      {
        Effect   = "Allow"
        Action   = ["states:StartExecution"]
        Resource = var.orchestrator_arn
      }
    ]
  })
}

resource "aws_pipes_pipe" "mailer" {
  name     = "meetupmailer-trigger-${var.project_tag}"
  role_arn = aws_iam_role.pipe.arn
  source   = aws_sqs_queue.events_fifo.arn
  target   = var.orchestrator_arn

  source_parameters {
    sqs_queue_parameters {
      batch_size = 1
    }
  }

  target_parameters {
    step_function_state_machine_parameters {
      invocation_type = "FIRE_AND_FORGET"
    }
    # Static semaphore ARNs and table name are injected at deploy time via Terraform interpolation.
    # Dynamic cityId/batchId come from the SQS message body at runtime via <$.body.*> syntax.
    # EventBridge Pipes deserialises the SQS body as JSON when it is valid JSON.
    input_template = <<-EOT
      {
        "cityId": "<$.body.cityId>",
        "batchId": "<$.body.batchId>",
        "acquireStateMachineArn": "${var.acquire_sfn_arn}",
        "releaseStateMachineArn": "${var.release_sfn_arn}",
        "tableName": "${var.table_name}",
        "concurrencyLimit": ${var.concurrency_limit}
      }
    EOT
  }

  tags = { Workshop = var.project_tag }
}
