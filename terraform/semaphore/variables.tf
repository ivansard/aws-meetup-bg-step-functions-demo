# Ref: https://github.com/aws-samples/aws-stepfunctions-examples/tree/main/sam/app-control-concurrency-with-dynamodb
# Ref: https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Expressions.OperatorsAndFunctions.html

variable "project_tag" {
  type        = string
  description = "Value for the Workshop tag applied to every resource."
}

variable "aws_region" {
  type        = string
  description = "AWS region."
}

variable "concurrency_limit" {
  type        = number
  description = "Maximum concurrent orchestrator executions (seeded into DynamoDB)."
}

variable "lock_ttl_minutes" {
  type        = number
  description = "TTL for semaphore lock items in DynamoDB (minutes)."
}

variable "log_level" {
  type        = string
  description = "Step Functions logging level."
}

variable "sweep_schedule_minutes" {
  type        = number
  description = "How often (minutes) the sweep workflow runs."
}

variable "account_id" {
  type        = string
  description = "AWS account ID (from data.aws_caller_identity)."
}
