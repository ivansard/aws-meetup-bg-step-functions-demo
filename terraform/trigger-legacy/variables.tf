# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html
# Ref: https://aws.amazon.com/lambda/pricing/

variable "project_tag" {
  type        = string
  description = "Value for the Workshop tag applied to every resource."
}

variable "aws_region" {
  type        = string
  description = "AWS region."
}

variable "orchestrator_arn" {
  type        = string
  description = "ARN of the orchestrator Standard state machine."
}

variable "acquire_sfn_arn" {
  type        = string
  description = "ARN of the Acquire Express state machine."
}

variable "release_sfn_arn" {
  type        = string
  description = "ARN of the Release Express state machine."
}

variable "table_name" {
  type        = string
  description = "Name of the DynamoDB semaphore table."
}

variable "concurrency_limit" {
  type        = number
  description = "Maximum concurrent orchestrator executions."
}

variable "account_id" {
  type        = string
  description = "AWS account ID (from data.aws_caller_identity)."
}
