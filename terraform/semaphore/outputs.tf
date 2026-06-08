# Ref: https://github.com/aws-samples/aws-stepfunctions-examples/tree/main/sam/app-control-concurrency-with-dynamodb

output "acquire_sfn_arn" {
  description = "ARN of the Acquire Express state machine."
  value       = aws_sfn_state_machine.acquire.arn
}

output "release_sfn_arn" {
  description = "ARN of the Release Express state machine."
  value       = aws_sfn_state_machine.release.arn
}

output "sweep_sfn_arn" {
  description = "ARN of the Sweep Express state machine."
  value       = aws_sfn_state_machine.sweep.arn
}

output "table_name" {
  description = "Name of the DynamoDB semaphore table."
  value       = aws_dynamodb_table.semaphores.name
}
