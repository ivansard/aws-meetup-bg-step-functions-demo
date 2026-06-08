# Ref: https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/TTL.html
# Ref: https://docs.aws.amazon.com/amazondynamodb/latest/APIReference/API_UpdateItem.html

resource "aws_dynamodb_table" "semaphores" {
  name         = "meetupmailer-semaphores-${var.project_tag}"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "semaphore_id"

  attribute {
    name = "semaphore_id"
    type = "S"
  }

  ttl {
    attribute_name = "expires_at"
    enabled        = true
    # TTL is best-effort (up to 48h delay). The sweep workflow is the real safety net for leaked locks.
  }

  tags = { Workshop = var.project_tag }
}

# Seed the counter item so acquire can check attribute_exists(semaphore_id).
# Without this item, the first acquire would fail the condition expression.
resource "null_resource" "seed_semaphore" {
  triggers = {
    table_name        = aws_dynamodb_table.semaphores.name
    concurrency_limit = var.concurrency_limit
  }

  provisioner "local-exec" {
    command = <<-EOF
      aws dynamodb put-item \
        --profile sf-demo \
        --region ${var.aws_region} \
        --table-name ${aws_dynamodb_table.semaphores.name} \
        --item '{"semaphore_id":{"S":"email-provider"},"current_count":{"N":"0"},"limit":{"N":"${var.concurrency_limit}"}}'
    EOF
  }

  depends_on = [aws_dynamodb_table.semaphores]
}
