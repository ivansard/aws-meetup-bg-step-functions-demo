# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html

output "orchestrator_arn" {
  description = "ARN of the main Standard orchestrator state machine."
  value       = module.workflow.orchestrator_arn
}

output "legacy_queue_url" {
  description = "URL of the legacy SQS standard queue."
  value       = module.trigger_legacy.legacy_queue_url
}

output "modern_queue_url" {
  description = "URL of the modern SQS FIFO queue."
  value       = module.trigger_modern.modern_queue_url
}

output "semaphore_table_name" {
  description = "Name of the DynamoDB semaphore table."
  value       = module.semaphore.table_name
}

output "acquire_sfn_arn" {
  description = "ARN of the Acquire Express state machine."
  value       = module.semaphore.acquire_sfn_arn
}

output "release_sfn_arn" {
  description = "ARN of the Release Express state machine."
  value       = module.semaphore.release_sfn_arn
}
