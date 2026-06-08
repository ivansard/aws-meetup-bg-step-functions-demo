# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/choosing-workflow-type.html

output "orchestrator_arn" {
  description = "ARN of the main Standard orchestrator state machine."
  value       = aws_sfn_state_machine.orchestrator.arn
}
