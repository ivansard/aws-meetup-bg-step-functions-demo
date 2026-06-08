# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/sfn-best-practices.html

variable "aws_region" {
  type        = string
  description = "AWS region to deploy into."
  # No default — must be set explicitly. Recommended: eu-central-1
}

variable "project_tag" {
  type        = string
  default     = "sf-part-2"
  description = "Value for the Workshop tag applied to every resource."
}

variable "concurrency_limit" {
  type        = number
  default     = 2
  description = "Maximum concurrent MeetupMailer orchestrator executions."
}

variable "lock_ttl_minutes" {
  type        = number
  default     = 5
  description = "TTL for semaphore lock items in DynamoDB (minutes)."
}

variable "log_level" {
  type        = string
  default     = "ERROR"
  description = "Step Functions logging level. Use ERROR by default; ALL for incident debugging."
  validation {
    condition     = contains(["OFF", "ERROR", "FATAL", "ALL"], var.log_level)
    error_message = "log_level must be OFF, ERROR, FATAL, or ALL."
  }
}

variable "sweep_schedule_minutes" {
  type        = number
  default     = 5
  description = "How often (minutes) the sweep workflow runs to reclaim leaked locks."
}
