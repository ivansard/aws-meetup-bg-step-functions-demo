# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/sfn-best-practices.html
# Sweep workflow: reclaims leaked semaphore locks, triggered by EventBridge Scheduler.

resource "aws_cloudwatch_log_group" "sweep" {
  name              = "/aws/sfn/meetupmailer-sweep-${var.project_tag}"
  retention_in_days = 1
  tags              = { Workshop = var.project_tag }
}

resource "aws_iam_role" "sweep" {
  name = "meetupmailer-sweep-${var.project_tag}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "states.amazonaws.com" }
    }]
  })

  tags = { Workshop = var.project_tag }
}

resource "aws_iam_role_policy" "sweep" {
  name = "meetupmailer-sweep-policy-${var.project_tag}"
  role = aws_iam_role.sweep.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:UpdateItem"]
        Resource = aws_dynamodb_table.semaphores.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogDelivery",
          "logs:PutLogEvents",
          "logs:GetLogDelivery",
          "logs:UpdateLogDelivery",
          "logs:DeleteLogDelivery",
          "logs:ListLogDeliveries",
          "logs:PutResourcePolicy",
          "logs:DescribeResourcePolicies",
          "logs:DescribeLogGroups"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_sfn_state_machine" "sweep" {
  name       = "meetupmailer-sweep-${var.project_tag}"
  role_arn   = aws_iam_role.sweep.arn
  type       = "EXPRESS"
  definition = file("${path.module}/definitions/sweep.asl.json")

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.sweep.arn}:*"
    include_execution_data = false
    level                  = var.log_level
  }

  tags = { Workshop = var.project_tag }
}

# EventBridge Scheduler role — allowed to start the sweep SFN
resource "aws_iam_role" "scheduler" {
  name = "meetupmailer-scheduler-${var.project_tag}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action    = "sts:AssumeRole"
      Effect    = "Allow"
      Principal = { Service = "scheduler.amazonaws.com" }
    }]
  })

  tags = { Workshop = var.project_tag }
}

resource "aws_iam_role_policy" "scheduler" {
  name = "meetupmailer-scheduler-policy-${var.project_tag}"
  role = aws_iam_role.scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["states:StartExecution"]
      Resource = aws_sfn_state_machine.sweep.arn
    }]
  })
}

resource "aws_scheduler_schedule" "sweep" {
  name = "meetupmailer-sweep-${var.project_tag}"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression = "rate(${var.sweep_schedule_minutes} minutes)"

  target {
    arn      = aws_sfn_state_machine.sweep.arn
    role_arn = aws_iam_role.scheduler.arn

    input = jsonencode({
      tableName   = aws_dynamodb_table.semaphores.name
      semaphoreId = "email-provider"
    })
  }
  # aws_scheduler_schedule does not support a tags argument; resource is identified by name.
}
