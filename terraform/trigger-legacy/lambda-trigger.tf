# LEGACY PATH — SQS standard + Lambda trigger.
# Teaching point: adds compute, cold starts, reserved concurrency tuning, ENI churn if VPC.
# Ref: https://aws.amazon.com/lambda/pricing/

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/index.js"
  output_path = "${path.module}/lambda/trigger.zip"
}

resource "aws_iam_role" "lambda" {
  name = "meetupmailer-lambda-trigger-${var.project_tag}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })

  tags = { Workshop = var.project_tag }
}

resource "aws_iam_role_policy" "lambda" {
  name = "meetupmailer-lambda-trigger-policy-${var.project_tag}"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["states:StartExecution"]
        Resource = var.orchestrator_arn
      },
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes"
        ]
        Resource = aws_sqs_queue.legacy_standard.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:${var.account_id}:log-group:/aws/lambda/meetupmailer-trigger-${var.project_tag}:*"
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/meetupmailer-trigger-${var.project_tag}"
  retention_in_days = 1
  tags              = { Workshop = var.project_tag }
}

resource "aws_lambda_function" "trigger" {
  function_name    = "meetupmailer-trigger-${var.project_tag}"
  role             = aws_iam_role.lambda.arn
  handler          = "index.handler"
  runtime          = "nodejs20.x"
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  # Teaching point: reserved concurrency must be tuned to match downstream capacity.
  # Too low → messages queue up; too high → the semaphore is the only cap and Lambda costs accrue.
  # This manual tuning is one reason to prefer the Pipe approach.
  reserved_concurrent_executions = 2

  environment {
    variables = {
      ORCHESTRATOR_ARN  = var.orchestrator_arn
      ACQUIRE_SFN_ARN   = var.acquire_sfn_arn
      RELEASE_SFN_ARN   = var.release_sfn_arn
      TABLE_NAME        = var.table_name
      CONCURRENCY_LIMIT = tostring(var.concurrency_limit)
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda]
  tags       = { Workshop = var.project_tag }
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.legacy_standard.arn
  function_name    = aws_lambda_function.trigger.arn
  batch_size       = 1
}
