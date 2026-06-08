# Ref: https://github.com/aws-samples/aws-stepfunctions-examples/tree/main/sam/app-control-concurrency-with-dynamodb
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html

resource "aws_cloudwatch_log_group" "release" {
  name              = "/aws/sfn/meetupmailer-release-${var.project_tag}"
  retention_in_days = 1
  tags              = { Workshop = var.project_tag }
}

resource "aws_iam_role" "release" {
  name = "meetupmailer-release-${var.project_tag}"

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

resource "aws_iam_role_policy" "release" {
  name = "meetupmailer-release-policy-${var.project_tag}"
  role = aws_iam_role.release.id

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

resource "aws_sfn_state_machine" "release" {
  name       = "meetupmailer-release-${var.project_tag}"
  role_arn   = aws_iam_role.release.arn
  type       = "EXPRESS"
  definition = file("${path.module}/definitions/release.asl.json")

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.release.arn}:*"
    include_execution_data = false
    level                  = var.log_level
  }

  tags = { Workshop = var.project_tag }
}
