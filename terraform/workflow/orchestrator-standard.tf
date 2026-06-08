# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/choosing-workflow-type.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cw-logs.html
# Standard workflow: durable execution history, audit trail, nested Express SFN calls via sync:2.

resource "aws_cloudwatch_log_group" "orchestrator" {
  name              = "/aws/sfn/meetupmailer-orchestrator-${var.project_tag}"
  retention_in_days = 1
  tags              = { Workshop = var.project_tag }
}

resource "aws_iam_role" "orchestrator" {
  name = "meetupmailer-orchestrator-${var.project_tag}"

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

resource "aws_iam_role_policy" "orchestrator" {
  name = "meetupmailer-orchestrator-policy-${var.project_tag}"
  role = aws_iam_role.orchestrator.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # startExecution.sync:2 requires StartExecution + DescribeExecution + StopExecution on child SFNs
        Effect = "Allow"
        Action = [
          "states:StartExecution",
          "states:DescribeExecution",
          "states:StopExecution"
        ]
        Resource = [
          var.acquire_sfn_arn,
          var.release_sfn_arn
        ]
      },
      {
        # EventBridge rule required for sync:2 callback mechanism
        Effect = "Allow"
        Action = [
          "events:PutTargets",
          "events:PutRule",
          "events:DescribeRule"
        ]
        Resource = "arn:aws:events:${var.aws_region}:${var.account_id}:rule/StepFunctionsGetEventsForStepFunctionsExecutionRule"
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

resource "aws_sfn_state_machine" "orchestrator" {
  name       = "meetupmailer-orchestrator-${var.project_tag}"
  role_arn   = aws_iam_role.orchestrator.arn
  type       = "STANDARD"
  definition = file("${path.module}/definitions/orchestrator.asl.json")

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.orchestrator.arn}:*"
    include_execution_data = false
    level                  = var.log_level
  }

  tags = { Workshop = var.project_tag }
}
