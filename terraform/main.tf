# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/choosing-workflow-type.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html

terraform {
  required_version = ">= 1.7"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }
  # Local state — intentional for a demo repo.
  # terraform.tfstate is gitignored.
}

provider "aws" {
  region  = var.aws_region
  profile = "sf-demo"
}

# Billing metrics only exist in us-east-1 — separate provider alias required.
provider "aws" {
  alias   = "us_east_1"
  region  = "us-east-1"
  profile = "sf-demo"
}

provider "null" {}

provider "archive" {}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
}

module "semaphore" {
  source = "./semaphore"

  project_tag            = var.project_tag
  aws_region             = var.aws_region
  concurrency_limit      = var.concurrency_limit
  lock_ttl_minutes       = var.lock_ttl_minutes
  log_level              = var.log_level
  sweep_schedule_minutes = var.sweep_schedule_minutes
  account_id             = local.account_id
}

module "workflow" {
  source = "./workflow"

  project_tag          = var.project_tag
  aws_region           = var.aws_region
  acquire_sfn_arn      = module.semaphore.acquire_sfn_arn
  release_sfn_arn      = module.semaphore.release_sfn_arn
  semaphore_table_name = module.semaphore.table_name
  concurrency_limit    = var.concurrency_limit
  log_level            = var.log_level
  account_id           = local.account_id
}

module "trigger_legacy" {
  source = "./trigger-legacy"

  project_tag       = var.project_tag
  aws_region        = var.aws_region
  orchestrator_arn  = module.workflow.orchestrator_arn
  acquire_sfn_arn   = module.semaphore.acquire_sfn_arn
  release_sfn_arn   = module.semaphore.release_sfn_arn
  table_name        = module.semaphore.table_name
  concurrency_limit = var.concurrency_limit
  account_id        = local.account_id
}

module "trigger_modern" {
  source = "./trigger-modern"

  project_tag       = var.project_tag
  orchestrator_arn  = module.workflow.orchestrator_arn
  acquire_sfn_arn   = module.semaphore.acquire_sfn_arn
  release_sfn_arn   = module.semaphore.release_sfn_arn
  table_name        = module.semaphore.table_name
  concurrency_limit = var.concurrency_limit
  account_id        = local.account_id
}
