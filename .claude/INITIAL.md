# Claude Code Spec — `sf-concurrency-demo`

> Hand this document to Claude Code as a single prompt. It is self-contained.
> Work top to bottom. Ask for confirmation before any `terraform apply` or AWS write operation.

---

## 0. Context

This is a **public reference repository** for an AWS Belgrade Meetup talk on Step Functions
cost and resource management. It demonstrates two things side by side:

1. **Trigger patterns** — legacy (SQS standard + Lambda) vs modern (SQS FIFO + EventBridge Pipe)
2. **DynamoDB semaphore** — atomic-counter concurrency cap with jittered backoff, per-namespace
   counters, and a sweep workflow for lock recovery

Running example: **MeetupMailer** — a fictional service that sends event-notification emails to
attendees of AWS meetups across many cities. Each city = one tenant (`cityId`).
# Claude Code Spec — `sf-concurrency-demo`

> Hand this document to Claude Code as a single prompt. It is self-contained.
> Work top to bottom. Ask for confirmation before any `terraform apply` or AWS write operation.

---

## 0. Context

This is a **public reference repository** for an AWS Belgrade Meetup talk on Step Functions
cost and resource management. It demonstrates two things side by side:

1. **Trigger patterns** — legacy (SQS standard + Lambda) vs modern (SQS FIFO + EventBridge Pipe)
2. **DynamoDB semaphore** — atomic-counter concurrency cap with jittered backoff, per-namespace
   counters, and a sweep workflow for lock recovery

The repo will be kept alive as a reference after the talk. **Infrastructure will be destroyed
after the talk** using `terraform destroy`. Code stays public indefinitely.

---

## 0.1 The MeetupMailer application — full context

**MeetupMailer** is a fictional multi-tenant SaaS that manages event communications for AWS
meetup chapters across many cities. Each city chapter (Belgrade, Amsterdam, Berlin, etc.) is
a **tenant** identified by a `cityId`. MeetupMailer sends transactional emails to registered
attendees when events are created, updated, or cancelled.

### What the product does

MeetupMailer exposes a simple internal API. When an organiser confirms or updates an event,
the platform queues an email batch job for that city's attendees. A batch job contains:

- `cityId` — the tenant identifier (e.g. `"belgrade"`, `"amsterdam"`)
- `batchId` — a unique identifier for this notification batch (e.g. `"batch-2026-06-15-001"`)
- `eventType` — one of `event_created`, `event_updated`, `event_cancelled`
- `recipientCount` — number of attendees to notify in this batch

Each batch is processed by the **MeetupMailer Orchestrator** — an AWS Step Functions Standard
workflow that acquires a semaphore, calls the downstream email provider, and releases the lock.

### The downstream constraint that drives everything

MeetupMailer sends via a third-party email provider (modelled as a generic HTTP endpoint —
think any transactional email API). That provider enforces a **rate limit of N concurrent
active sending sessions**. Exceeding it results in `429 Too Many Requests` and failed batches.

This is the business reason for every architectural decision in the demo:

- **Why SQS FIFO?** Per-city ordering — Belgrade's emails stay in sequence; cities are
  independent of each other. `messageGroupId = cityId`.
- **Why EventBridge Pipe, not Lambda?** All the trigger does is forward a queued job to the
  orchestrator. There is no enrichment logic. Lambda here is pure overhead.
- **Why a semaphore?** The email provider cannot handle more than 2 concurrent batches (set
  to 2 for the demo; production would match the real provider's limit). Without a cap, 10
  cities firing simultaneously would overwhelm it.
- **Why atomic counter, not Scan?** Thousands of cities could eventually run MeetupMailer.
  A Scan-based lock would degrade linearly. A single `UpdateItem` with a `ConditionExpression`
  is O(1) regardless of tenant count.
- **Why a sweep workflow?** If the orchestrator crashes mid-execution, the semaphore counter
  is never decremented. Without a sweep, leaked locks accumulate and eventually block all sends.

### System boundary diagram (describe this in the README)

```
Organiser API
     │
     ▼
SQS FIFO Queue  (messageGroupId = cityId)
     │
     ▼ EventBridge Pipe (FIRE_AND_FORGET)
     │
     ▼
MeetupMailer Orchestrator  (Standard SFN)
  ├─ AcquireSemaphore      (Express SFN → DynamoDB UpdateItem)
  ├─ MainWork              (mocked as Wait in demo; real = HTTP call to email provider)
  └─ ReleaseSemaphore      (Express SFN → DynamoDB UpdateItem)
     │
     ▼
Email Provider API  (rate-limited to N concurrent sessions)

EventBridge Scheduler (every 5 min)
     │
     ▼
Sweep Workflow  (Express SFN → DynamoDB — reclaims leaked locks)
```

### Demo scenario (what the audience watches)

Ten cities all confirm their events at the same time. Ten batch jobs land on the FIFO queue
simultaneously. The Pipe forwards all ten to the Orchestrator. But the email provider only
tolerates 2 concurrent sending sessions — so the semaphore allows 2 in, and 8 sit in jittered
backoff. The audience watches the Step Functions console drain in real time as each batch
completes and releases its lock slot to the next city in queue.

### What MeetupMailer deliberately does NOT include

- Real email sending (the `MainWork` state is a 10-second `Wait` for the demo).
- A real HTTP enrichment in the Pipe (no Lambda; no enrichment stage).
- Multi-region setup, authentication flows, or a frontend.
  These are out of scope — the point is the orchestration pattern, not the product.

---

## 0.2 Reference documentation

The following AWS documentation links are directly relevant to the code in this repo.
Include them in the README under a **"Reference documentation"** section, and add the
relevant link as an inline comment in each Terraform file or ASL definition where it applies.

### Step Functions

| Topic | URL |
|---|---|
| What is Step Functions? | https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html |
| Standard vs Express workflows — choosing | https://docs.aws.amazon.com/step-functions/latest/dg/choosing-workflow-type.html |
| Cost optimisation with Express workflows | https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html |
| Step Functions best practices | https://docs.aws.amazon.com/step-functions/latest/dg/sfn-best-practices.html |
| Logging to CloudWatch | https://docs.aws.amazon.com/step-functions/latest/dg/cw-logs.html |
| Service quotas | https://docs.aws.amazon.com/step-functions/latest/dg/service-quotas.html |

### EventBridge Pipes

| Topic | URL |
|---|---|
| Pipes overview | https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes.html |
| Pipes targets — Lambda and Step Functions | https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-event-target.html |
| Pipe target specifics (SFN invocation type) | https://docs.aws.amazon.com/eventbridge/latest/pipes-reference/API_PipeTargetStateMachineParameters.html |
| Pipes error handling and DLQ | https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-error-troubleshooting.html |
| Pipes batching and concurrency | https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-batching-concurrency.html |

### DynamoDB semaphore

| Topic | URL |
|---|---|
| AWS semaphore sample (canonical reference) | https://github.com/aws-samples/aws-stepfunctions-examples/tree/main/sam/app-control-concurrency-with-dynamodb |
| DynamoDB conditional expressions | https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Expressions.OperatorsAndFunctions.html |
| DynamoDB UpdateItem | https://docs.aws.amazon.com/amazondynamodb/latest/APIReference/API_UpdateItem.html |
| DynamoDB TTL | https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/TTL.html |

### Pricing

| Topic | URL |
|---|---|
| Step Functions pricing | https://aws.amazon.com/step-functions/pricing/ |
| EventBridge Pipes pricing | https://aws.amazon.com/eventbridge/pricing/ |
| Lambda pricing | https://aws.amazon.com/lambda/pricing/ |
| CloudWatch pricing | https://aws.amazon.com/cloudwatch/pricing/ |
| DynamoDB pricing | https://aws.amazon.com/dynamodb/pricing/on-demand/ |

> **Morning-of reminder:** verify all pricing numbers against the pricing pages above before
> going on stage. These pages reflect current rates; the numbers hardcoded in
> `scripts/cost-comparison.sh` may have drifted.

---

## 1. Repo structure to create

Create the following directory and file tree exactly. File contents are specified in section 4.

```
sf-concurrency-demo/
├── README.md
├── .gitignore
├── .github/
│   └── CODEOWNERS                        # optional, boilerplate only
├── terraform/
│   ├── main.tf                           # provider, backend, common locals
│   ├── variables.tf                      # all input variables
│   ├── outputs.tf                        # useful outputs (queue URLs, SFN ARNs, etc.)
│   ├── trigger-legacy/
│   │   ├── sqs.tf                        # SQS standard queue
│   │   ├── lambda-trigger.tf             # Lambda + event source mapping
│   │   └── lambda/
│   │       └── index.js                  # minimal trigger handler
│   ├── trigger-modern/
│   │   ├── sqs-fifo.tf                   # SQS FIFO queue
│   │   └── eventbridge-pipe.tf           # Pipe → SFN, FIRE_AND_FORGET, DLQ
│   ├── semaphore/
│   │   ├── dynamodb-table.tf             # single counter table
│   │   ├── acquire-express.tf            # Express SFN for acquire
│   │   ├── release-express.tf            # Express SFN for release
│   │   ├── sweep-express.tf              # Express SFN + EventBridge Scheduler
│   │   └── definitions/
│   │       ├── acquire.asl.json
│   │       ├── release.asl.json
│   │       └── sweep.asl.json
│   └── workflow/
│       ├── orchestrator-standard.tf      # Standard SFN orchestrator
│       └── definitions/
│           └── orchestrator.asl.json     # Acquire → MainWork (Wait) → Release
├── scripts/
│   ├── fire-n-executions.sh              # fire N parallel executions
│   ├── cost-comparison.sh                # estimated cost: legacy vs modern
│   └── setup-aws-profile.sh             # create the sf-demo CLI profile
└── docs/
    └── architecture.md                   # diagram descriptions for the README
```

---

## 2. AWS authentication setup

### 2.1 Create a named CLI profile

Create `scripts/setup-aws-profile.sh`. When run, it should:

1. Prompt the user for their AWS Access Key ID and Secret Access Key.
2. Run `aws configure --profile sf-demo` with those values.
3. Set the default region to `eu-central-1` for this profile.
4. Print a confirmation: `Profile 'sf-demo' configured. Test with: aws sts get-caller-identity --profile sf-demo`

The profile name `sf-demo` is used everywhere in the Terraform provider config and scripts.

### 2.2 Terraform provider

In `terraform/main.tf`:

```hcl
terraform {
  required_version = ">= 1.7"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  # Local state — intentional for a demo repo.
  # terraform.tfstate is gitignored.
}

provider "aws" {
  region  = var.aws_region
  profile = "sf-demo"
}
```

**Account ID must never appear in code.** Use `data "aws_caller_identity" "current" {}` and
reference `data.aws_caller_identity.current.account_id` wherever an account ID is needed
(e.g. in IAM policy ARNs, EventBridge Pipe target ARNs).

---

## 3. Variables (`terraform/variables.tf`)

Define all of the following. Provide sensible defaults for everything except `aws_region`
and `aws_account_id` (which must have no default — force explicit set).

```hcl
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
```

Set variable values for the demo in a `terraform/demo.tfvars` file (gitignored):

```hcl
aws_region        = "eu-central-1"
concurrency_limit = 2
lock_ttl_minutes  = 5
log_level         = "ERROR"
```

Add a `terraform/demo.tfvars.example` file (committed) with the same keys but placeholder
values, so anyone cloning the repo knows what to fill in.

---

## 4. File contents

### 4.1 `.gitignore`

```gitignore
# Terraform
**/.terraform/
*.tfstate
*.tfstate.backup
*.tfstate.lock.info
.terraform.lock.hcl
*.tfvars
!*.tfvars.example

# Node
node_modules/
*.zip

# AWS credentials / environment
.env
.envrc

# macOS
.DS_Store
```

### 4.2 `terraform/trigger-legacy/sqs.tf`

Standard SQS queue. Tagged with `var.project_tag`. No DLQ needed on this queue for the
demo — the point is to show the *absence* of proper failure handling vs the modern path.
Add a comment to that effect.

### 4.3 `terraform/trigger-legacy/lambda-trigger.tf`

- Lambda function sourced from `lambda/index.js` (zip it inline via `archive_file`).
- Runtime: `nodejs20.x`.
- `reserved_concurrent_executions = 2` — this is a teaching point; add a comment.
- Event source mapping from the SQS standard queue to the Lambda.
- The Lambda's role needs `states:StartExecution` on the orchestrator state machine ARN
  and `sqs:ReceiveMessage` / `sqs:DeleteMessage` on the queue.
- Add a comment block at the top of the file: `# LEGACY PATH — SQS standard + Lambda trigger.`
  `# Teaching point: adds compute, cold starts, reserved concurrency tuning, ENI churn if VPC.`

### 4.4 `terraform/trigger-legacy/lambda/index.js`

Minimal handler. Receives SQS event, calls `StartExecution` on the orchestrator SFN.
Extracts `cityId` and `batchId` from the message body. No real enrichment — this is
the point: if you're just forwarding, you don't need Lambda.

```javascript
const { SFNClient, StartExecutionCommand } = require("@aws-sdk/client-sfn");
const client = new SFNClient({});

exports.handler = async (event) => {
  for (const record of event.Records) {
    const body = JSON.parse(record.body);
    await client.send(new StartExecutionCommand({
      stateMachineArn: process.env.ORCHESTRATOR_ARN,
      input: JSON.stringify({ cityId: body.cityId, batchId: body.batchId }),
    }));
  }
};
```

`ORCHESTRATOR_ARN` injected via Lambda environment variable from Terraform.

### 4.5 `terraform/trigger-modern/sqs-fifo.tf`

- SQS FIFO queue. Name must end in `.fifo`.
- `content_based_deduplication = true`.
- DLQ: a separate FIFO queue (`*-dlq.fifo`) wired as the redrive target after 3 receive
  attempts. Tagged `var.project_tag`.
- Comment: `# messageGroupId = cityId ensures per-city ordering without coupling cities.`

### 4.6 `terraform/trigger-modern/eventbridge-pipe.tf`

```hcl
# MODERN PATH — SQS FIFO + EventBridge Pipe → Step Functions.
# Teaching point: zero compute, native SQS retry + DLQ, IAM-only security,
# FIFO ordering by messageGroupId. FIRE_AND_FORGET = no sync polling.

resource "aws_pipes_pipe" "mailer" {
  name     = "meetupmailer-trigger-${var.project_tag}"
  role_arn = aws_iam_role.pipe.arn
  source   = aws_sqs_queue.events_fifo.arn
  target   = aws_sfn_state_machine.orchestrator.arn

  source_parameters {
    sqs_queue_parameters {
      batch_size = 1
    }
  }

  target_parameters {
    step_function_state_machine_parameters {
      invocation_type = "FIRE_AND_FORGET"
    }
    input_template = <<-EOT
      { "cityId": "<$.body.cityId>", "batchId": "<$.body.batchId>" }
    EOT
  }
}
```

IAM role for the Pipe needs `sqs:ReceiveMessage` / `sqs:DeleteMessage` on the FIFO
queue and `states:StartExecution` on the orchestrator. No Lambda in the chain.

### 4.7 `terraform/semaphore/dynamodb-table.tf`

Single table, on-demand billing.

```hcl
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
    # TTL is best-effort (up to 48h). The sweep workflow is the real safety net.
  }

  tags = { Workshop = var.project_tag }
}
```

After the table is created, seed the counter item for `email-provider` using a
`null_resource` + `local-exec` provisioner that runs:

```bash
aws dynamodb put-item \
  --profile sf-demo \
  --region ${var.aws_region} \
  --table-name ${aws_dynamodb_table.semaphores.name} \
  --item '{"semaphore_id":{"S":"email-provider"},"current_count":{"N":"0"},"limit":{"N":"${var.concurrency_limit}"}}'
```

### 4.8 `semaphore/definitions/acquire.asl.json`

```json
{
  "Comment": "Acquire semaphore — atomic UpdateItem. Express workflow.",
  "StartAt": "AcquireSemaphore",
  "States": {
    "AcquireSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = current_count + :one",
        "ConditionExpression": "attribute_exists(semaphore_id) AND current_count < :limit",
        "ExpressionAttributeValues": {
          ":one": { "N": "1" },
          ":limit": { "N.$": "States.Format('{}', $.limit)" }
        },
        "ReturnValues": "UPDATED_NEW"
      },
      "Retry": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "Comment": "Jittered backoff — avoids thundering herd when many executions wake together.",
          "IntervalSeconds": 1,
          "MaxAttempts": 20,
          "BackoffRate": 2.0,
          "JitterStrategy": "FULL"
        }
      ],
      "ResultPath": "$.acquireResult",
      "End": true
    }
  }
}
```

### 4.9 `semaphore/definitions/release.asl.json`

```json
{
  "Comment": "Release semaphore — atomic decrement. Express workflow.",
  "StartAt": "ReleaseSemaphore",
  "States": {
    "ReleaseSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = current_count - :one",
        "ConditionExpression": "current_count > :zero",
        "ExpressionAttributeValues": {
          ":one": { "N": "1" },
          ":zero": { "N": "0" }
        }
      },
      "Retry": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "IntervalSeconds": 1,
          "MaxAttempts": 3,
          "BackoffRate": 2.0
        }
      ],
      "End": true
    }
  }
}
```

### 4.10 `semaphore/definitions/sweep.asl.json`

```json
{
  "Comment": "Sweep workflow — reclaims leaked semaphore locks past their TTL. Express workflow. Runs every N minutes via EventBridge Scheduler.",
  "StartAt": "ScanExpiredLocks",
  "States": {
    "ScanExpiredLocks": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Comment": "Reset counter to 0 if expires_at has passed. Simple reset for demo — production would scan and decrement per expired entry.",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = :zero",
        "ConditionExpression": "expires_at < :now",
        "ExpressionAttributeValues": {
          ":zero": { "N": "0" },
          ":now": { "N.$": "States.Format('{}', $$.Execution.StartTime)" }
        }
      },
      "Catch": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "Comment": "No expired locks — nothing to do.",
          "Next": "NoLocksToReclaim"
        }
      ],
      "End": true
    },
    "NoLocksToReclaim": {
      "Type": "Pass",
      "End": true
    }
  }
}
```

### 4.11 `workflow/definitions/orchestrator.asl.json`

The main Standard workflow. Acquire → MainWork → Release (always, including on failure).
MainWork is a 10-second `Wait` state for the demo so queueing is visible on stage.

```json
{
  "Comment": "MeetupMailer orchestrator. Standard SFN. Acquire semaphore → send email batch (mocked as Wait) → release. Release runs on both success and failure paths.",
  "StartAt": "AcquireSemaphore",
  "States": {
    "AcquireSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::states:startExecution.sync:2",
      "Parameters": {
        "StateMachineArn.$": "$.acquireStateMachineArn",
        "Input": {
          "tableName.$": "$.tableName",
          "semaphoreId": "email-provider",
          "limit.$": "$.concurrencyLimit"
        }
      },
      "ResultPath": "$.acquireOutput",
      "Next": "MainWork",
      "Catch": [
        {
          "ErrorEquals": ["States.ALL"],
          "Next": "ReleaseSemaphore",
          "ResultPath": "$.error"
        }
      ]
    },
    "MainWork": {
      "Type": "Wait",
      "Comment": "Mocked as 10s Wait for the demo. Replace with real work in production.",
      "Seconds": 10,
      "Next": "ReleaseSemaphore"
    },
    "ReleaseSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::states:startExecution.sync:2",
      "Parameters": {
        "StateMachineArn.$": "$.releaseStateMachineArn",
        "Input": {
          "tableName.$": "$.tableName",
          "semaphoreId": "email-provider"
        }
      },
      "End": true
    }
  }
}
```

### 4.12 `scripts/fire-n-executions.sh`

```bash
#!/usr/bin/env bash
# Usage: ./scripts/fire-n-executions.sh <N>
# Fires N parallel orchestrator executions with distinct cityIds.
# Requires: aws CLI configured with sf-demo profile, ORCHESTRATOR_ARN env var set.

set -euo pipefail

N=${1:-10}
ORCHESTRATOR_ARN=${ORCHESTRATOR_ARN:-$(terraform -chdir=terraform output -raw orchestrator_arn)}

echo "Firing $N executions against: $ORCHESTRATOR_ARN"

for i in $(seq 1 "$N"); do
  CITY_ID="city-$(printf '%02d' "$i")"
  BATCH_ID="batch-$(date +%s)-$i"
  aws stepfunctions start-execution \
    --profile sf-demo \
    --state-machine-arn "$ORCHESTRATOR_ARN" \
    --name "demo-$CITY_ID-$(date +%s)" \
    --input "{\"cityId\":\"$CITY_ID\",\"batchId\":\"$BATCH_ID\"}" \
    --no-cli-pager &
done

wait
echo "All $N executions started. Open the Step Functions console to watch the queue."
```

### 4.13 `scripts/cost-comparison.sh`

```bash
#!/usr/bin/env bash
# Prints estimated cost for legacy vs modern trigger paths at a given message volume.
# Purely arithmetic — no AWS calls. Run after the demo as a teaching moment.

set -euo pipefail

MESSAGES=${1:-10000000}  # default 10M

# Pricing (verify the morning of the talk — these drift)
LAMBDA_REQUEST_PRICE=0.0000002   # per request
LAMBDA_GB_S_PRICE=0.0000166667  # per GB-second (128MB, ~100ms = 0.0125 GB-s)
SF_STANDARD_START=0.000025       # per execution (transition pricing applies separately)
PIPE_PRICE=0.0000004             # per invocation

LAMBDA_COST=$(echo "$MESSAGES * ($LAMBDA_REQUEST_PRICE + 0.0125 * $LAMBDA_GB_S_PRICE)" | bc -l)
SF_COST=$(echo "$MESSAGES * $SF_STANDARD_START" | bc -l)
PIPE_COST=$(echo "$MESSAGES * $PIPE_PRICE" | bc -l)

LEGACY_TOTAL=$(echo "$LAMBDA_COST + $SF_COST" | bc -l)
MODERN_TOTAL=$(echo "$PIPE_COST + $SF_COST" | bc -l)

printf "\n=== Cost estimate for %'.0f messages ===\n" "$MESSAGES"
printf "Legacy (Lambda + SFN):  \$%.2f\n" "$LEGACY_TOTAL"
printf "Modern (Pipe + SFN):    \$%.2f\n" "$MODERN_TOTAL"
printf "Saving:                 \$%.2f\n" "$(echo "$LEGACY_TOTAL - $MODERN_TOTAL" | bc -l)"
printf "\nNote: excludes CloudWatch, DynamoDB, and transition costs. Verify pricing before the talk.\n\n"
```

---

## 5. Tagging

Every AWS resource must include:

```hcl
tags = {
  Workshop = var.project_tag
}
```

This makes post-talk cost queries and cleanup trivial. In IAM resources (where `tags` isn't
always top-level), add the tag in the resource block wherever the provider supports it.

---

## 6. Outputs (`terraform/outputs.tf`)

```hcl
output "orchestrator_arn" {
  description = "ARN of the main Standard orchestrator state machine."
  value       = aws_sfn_state_machine.orchestrator.arn
}

output "legacy_queue_url" {
  description = "URL of the legacy SQS standard queue."
  value       = aws_sqs_queue.legacy_standard.url
}

output "modern_queue_url" {
  description = "URL of the modern SQS FIFO queue."
  value       = aws_sqs_queue.events_fifo.url
}

output "semaphore_table_name" {
  description = "Name of the DynamoDB semaphore table."
  value       = aws_dynamodb_table.semaphores.name
}

output "acquire_sfn_arn" {
  description = "ARN of the Acquire Express state machine."
  value       = aws_sfn_state_machine.acquire.arn
}

output "release_sfn_arn" {
  description = "ARN of the Release Express state machine."
  value       = aws_sfn_state_machine.release.arn
}
```

---

## 7. README.md

Write a clean, well-structured README with these sections:

1. **What this is** — one paragraph. MeetupMailer demo for the Step Functions Part 2 talk.
   Link to the talk abstract (placeholder URL — `<!-- TODO: add talk link -->`).

2. **MeetupMailer — the scenario** — pull the system context from section 0.1 of this spec.
   Cover: what the product does, the downstream email-provider rate limit as the business
   reason for the semaphore, and the demo scenario (10 cities, cap of 2, watch them drain).
   Include the system boundary diagram from section 0.1 as an ASCII diagram.

3. **Architecture** — two subsections:
   - *Trigger patterns* — legacy (SQS standard + Lambda) vs modern (SQS FIFO + Pipe).
     One paragraph each. Reference the relevant Terraform module path.
   - *Semaphore pattern* — atomic counter, Express acquire/release, sweep. One paragraph.
     Reference the relevant Terraform module path.

4. **Prerequisites** — aws CLI, Terraform >= 1.7, Node.js >= 20 (for Lambda zip).

5. **Setup**
   ```bash
   git clone https://github.com/ivansard/sf-concurrency-demo
   cd sf-concurrency-demo
   ./scripts/setup-aws-profile.sh        # creates the sf-demo CLI profile
   cp terraform/demo.tfvars.example terraform/demo.tfvars
   # edit demo.tfvars — set aws_region at minimum
   cd terraform && terraform init
   terraform plan -var-file=demo.tfvars
   terraform apply -var-file=demo.tfvars
   ```

6. **Running the demo**
   ```bash
   export ORCHESTRATOR_ARN=$(terraform -chdir=terraform output -raw orchestrator_arn)
   ./scripts/fire-n-executions.sh 10
   # Open the Step Functions console — watch 8 executions queue against a cap of 2
   ```

7. **Cost estimate**
   ```bash
   ./scripts/cost-comparison.sh 10000000   # estimate for 10M messages
   ```

8. **Teardown** — clear and prominent.
   ```bash
   cd terraform && terraform destroy -var-file=demo.tfvars
   # Verify: aws resourcegroupstaggingapi get-resources \
   #   --tag-filters Key=Workshop,Values=sf-part-2 \
   #   --profile sf-demo
   ```

9. **Key implementation notes** — four bullets: atomic counter vs Scan, jittered backoff,
   sweep workflow, tiered logging. One sentence each. This is what makes it production-grade
   vs the AWS sample.

10. **Reference documentation** — render the four doc tables from section 0.2 of this spec
    (Step Functions, EventBridge Pipes, DynamoDB semaphore, Pricing) exactly as markdown
    tables with working links. Add the morning-of pricing reminder beneath them.

11. **Speaker** — Ivan Sardelić · ISTECH · linkedin.com/in/ivan-sardelic

---

## 8. GitHub project setup (do this before writing any code)

1. Create the repo at `github.com/ivansard/sf-concurrency-demo`.
   - Public.
   - No README, no .gitignore from GitHub — the spec generates both.
   - Default branch: `main`.

2. Create the following GitHub labels (used for PRs and issues):
   - `terraform` (blue)
   - `demo` (green)
   - `talk-prep` (yellow)
   - `cleanup` (red) — for the post-talk destroy work

3. Create the following GitHub Milestones:
   - `Pre-talk infra` — deadline: day before the talk
   - `Post-talk cleanup` — deadline: day after the talk

4. Create the following GitHub Issues (assign to `ivansard`, label as noted):

   | # | Title | Label | Milestone |
   |---|-------|-------|-----------|
   | 1 | Bootstrap repo and Terraform skeleton | `terraform`, `talk-prep` | Pre-talk infra |
   | 2 | Implement legacy trigger path (SQS standard + Lambda) | `terraform` | Pre-talk infra |
   | 3 | Implement modern trigger path (SQS FIFO + EventBridge Pipe) | `terraform` | Pre-talk infra |
   | 4 | Implement semaphore — DynamoDB table + acquire/release/sweep | `terraform` | Pre-talk infra |
   | 5 | Implement orchestrator Standard SFN | `terraform` | Pre-talk infra |
   | 6 | Wire scripts: fire-n-executions.sh + cost-comparison.sh | `demo` | Pre-talk infra |
   | 7 | End-to-end rehearsal: deploy + run demo + verify cost guardrails | `demo`, `talk-prep` | Pre-talk infra |
   | 8 | Post-talk: terraform destroy + verify tag-based cleanup | `cleanup` | Post-talk cleanup |
   | 9 | Post-talk: add talk recording / slides link to README | `talk-prep` | Post-talk cleanup |

---

## 9. Cost guardrails (implement these, don't skip)

These are not optional. They protect the sandbox account.

1. **CloudWatch billing alarm** — `$5` threshold on `EstimatedCharges` in `us-east-1`
   (billing metrics only exist there). Alert to an SNS topic; the SNS topic should email
   `ivan.ssardelic@gmail.com`. Implement in a `terraform/billing-alarm.tf` file.

2. **Log group retention** — all CloudWatch log groups created by this module must have
   `retention_in_days = 1`. No exceptions.

3. **`log_level = "ERROR"` by default** — already enforced by `var.log_level`. Never
   change this in `demo.tfvars`. Only change to `ALL` in a local override for incident
   debugging.

4. **`include_execution_data = false` by default** — set this explicitly on every
   `aws_sfn_state_machine` logging configuration block.

---

## 10. Inline documentation comments

Every Terraform file and ASL definition must include a `# Ref:` comment at the top pointing
to the most relevant doc URL from section 0.2. This is a teaching repo — readers should be
able to jump straight to the authoritative source for each resource.

Examples:

```hcl
# terraform/trigger-modern/eventbridge-pipe.tf
# Ref: https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-pipes-event-target.html
# Ref: https://docs.aws.amazon.com/eventbridge/latest/pipes-reference/API_PipeTargetStateMachineParameters.html
```

```hcl
# terraform/semaphore/dynamodb-table.tf
# Ref: https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/TTL.html
```

```json
// semaphore/definitions/acquire.asl.json
// Ref: https://github.com/aws-samples/aws-stepfunctions-examples/tree/main/sam/app-control-concurrency-with-dynamodb
// Ref: https://docs.aws.amazon.com/amazondynamodb/latest/APIReference/API_UpdateItem.html
```

```hcl
# terraform/workflow/orchestrator-standard.tf
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/choosing-workflow-type.html
# Ref: https://docs.aws.amazon.com/step-functions/latest/dg/cost-opt-exp-workflows.html
```

Apply the same pattern to every other file — match the URL to what the file actually implements.

---

## 11. What Claude Code should NOT do

- Do not run `terraform apply` without explicit confirmation.
- Do not hardcode any AWS account ID anywhere. Use `data.aws_caller_identity.current.account_id`.
- Do not commit `terraform.tfstate`, `.tfvars` files, or any file matching `.env*`.
- Do not create any resource outside the `eu-central-1` region without asking.
- Do not add CI/CD workflows (GitHub Actions). The repo is local-run only.
- Do not install or use any Terraform modules from the registry — write resources directly.
  This is a teaching repo; readers should see every resource explicitly.
- Do not omit the `# Ref:` doc comments — they are required on every file.

---

## 12. Verification checklist (run before handing back)

- [ ] `terraform init` completes without errors
- [ ] `terraform validate` passes
- [ ] `terraform plan -var-file=demo.tfvars` produces a plan with no errors
- [ ] `.gitignore` correctly excludes `*.tfstate`, `*.tfvars`, `.terraform/`
- [ ] `demo.tfvars.example` is committed; `demo.tfvars` is not
- [ ] No AWS account ID appears anywhere in committed files
- [ ] All resources have the `Workshop = sf-part-2` tag
- [ ] All log groups have `retention_in_days = 1`
- [ ] `scripts/fire-n-executions.sh` is executable (`chmod +x`)
- [ ] `scripts/cost-comparison.sh` is executable
- [ ] `scripts/setup-aws-profile.sh` is executable
- [ ] Every Terraform file and ASL definition has a `# Ref:` doc comment at the top
- [ ] README includes a "Reference documentation" section with all doc tables from section 0.2

The repo will be kept alive as a reference after the talk. **Infrastructure will be destroyed
after the talk** using `terraform destroy`. Code stays public indefinitely.

---

## 1. Repo structure to create

Create the following directory and file tree exactly. File contents are specified in section 4.

```
sf-concurrency-demo/
├── README.md
├── .gitignore
├── .github/
│   └── CODEOWNERS                        # optional, boilerplate only
├── terraform/
│   ├── main.tf                           # provider, backend, common locals
│   ├── variables.tf                      # all input variables
│   ├── outputs.tf                        # useful outputs (queue URLs, SFN ARNs, etc.)
│   ├── trigger-legacy/
│   │   ├── sqs.tf                        # SQS standard queue
│   │   ├── lambda-trigger.tf             # Lambda + event source mapping
│   │   └── lambda/
│   │       └── index.js                  # minimal trigger handler
│   ├── trigger-modern/
│   │   ├── sqs-fifo.tf                   # SQS FIFO queue
│   │   └── eventbridge-pipe.tf           # Pipe → SFN, FIRE_AND_FORGET, DLQ
│   ├── semaphore/
│   │   ├── dynamodb-table.tf             # single counter table
│   │   ├── acquire-express.tf            # Express SFN for acquire
│   │   ├── release-express.tf            # Express SFN for release
│   │   ├── sweep-express.tf              # Express SFN + EventBridge Scheduler
│   │   └── definitions/
│   │       ├── acquire.asl.json
│   │       ├── release.asl.json
│   │       └── sweep.asl.json
│   └── workflow/
│       ├── orchestrator-standard.tf      # Standard SFN orchestrator
│       └── definitions/
│           └── orchestrator.asl.json     # Acquire → MainWork (Wait) → Release
├── scripts/
│   ├── fire-n-executions.sh              # fire N parallel executions
│   ├── cost-comparison.sh                # estimated cost: legacy vs modern
│   └── setup-aws-profile.sh             # create the sf-demo CLI profile
└── docs/
    └── architecture.md                   # diagram descriptions for the README
```

---

## 2. AWS authentication setup

### 2.1 Create a named CLI profile

Create `scripts/setup-aws-profile.sh`. When run, it should:

1. Prompt the user for their AWS Access Key ID and Secret Access Key.
2. Run `aws configure --profile sf-demo` with those values.
3. Set the default region to `eu-central-1` for this profile.
4. Print a confirmation: `Profile 'sf-demo' configured. Test with: aws sts get-caller-identity --profile sf-demo`

The profile name `sf-demo` is used everywhere in the Terraform provider config and scripts.

### 2.2 Terraform provider

In `terraform/main.tf`:

```hcl
terraform {
  required_version = ">= 1.7"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
  # Local state — intentional for a demo repo.
  # terraform.tfstate is gitignored.
}

provider "aws" {
  region  = var.aws_region
  profile = "sf-demo"
}
```

**Account ID must never appear in code.** Use `data "aws_caller_identity" "current" {}` and
reference `data.aws_caller_identity.current.account_id` wherever an account ID is needed
(e.g. in IAM policy ARNs, EventBridge Pipe target ARNs).

---

## 3. Variables (`terraform/variables.tf`)

Define all of the following. Provide sensible defaults for everything except `aws_region`
and `aws_account_id` (which must have no default — force explicit set).

```hcl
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
```

Set variable values for the demo in a `terraform/demo.tfvars` file (gitignored):

```hcl
aws_region        = "eu-central-1"
concurrency_limit = 2
lock_ttl_minutes  = 5
log_level         = "ERROR"
```

Add a `terraform/demo.tfvars.example` file (committed) with the same keys but placeholder
values, so anyone cloning the repo knows what to fill in.

---

## 4. File contents

### 4.1 `.gitignore`

```gitignore
# Terraform
**/.terraform/
*.tfstate
*.tfstate.backup
*.tfstate.lock.info
.terraform.lock.hcl
*.tfvars
!*.tfvars.example

# Node
node_modules/
*.zip

# AWS credentials / environment
.env
.envrc

# macOS
.DS_Store
```

### 4.2 `terraform/trigger-legacy/sqs.tf`

Standard SQS queue. Tagged with `var.project_tag`. No DLQ needed on this queue for the
demo — the point is to show the *absence* of proper failure handling vs the modern path.
Add a comment to that effect.

### 4.3 `terraform/trigger-legacy/lambda-trigger.tf`

- Lambda function sourced from `lambda/index.js` (zip it inline via `archive_file`).
- Runtime: `nodejs20.x`.
- `reserved_concurrent_executions = 2` — this is a teaching point; add a comment.
- Event source mapping from the SQS standard queue to the Lambda.
- The Lambda's role needs `states:StartExecution` on the orchestrator state machine ARN
  and `sqs:ReceiveMessage` / `sqs:DeleteMessage` on the queue.
- Add a comment block at the top of the file: `# LEGACY PATH — SQS standard + Lambda trigger.`
  `# Teaching point: adds compute, cold starts, reserved concurrency tuning, ENI churn if VPC.`

### 4.4 `terraform/trigger-legacy/lambda/index.js`

Minimal handler. Receives SQS event, calls `StartExecution` on the orchestrator SFN.
Extracts `cityId` and `batchId` from the message body. No real enrichment — this is
the point: if you're just forwarding, you don't need Lambda.

```javascript
const { SFNClient, StartExecutionCommand } = require("@aws-sdk/client-sfn");
const client = new SFNClient({});

exports.handler = async (event) => {
  for (const record of event.Records) {
    const body = JSON.parse(record.body);
    await client.send(new StartExecutionCommand({
      stateMachineArn: process.env.ORCHESTRATOR_ARN,
      input: JSON.stringify({ cityId: body.cityId, batchId: body.batchId }),
    }));
  }
};
```

`ORCHESTRATOR_ARN` injected via Lambda environment variable from Terraform.

### 4.5 `terraform/trigger-modern/sqs-fifo.tf`

- SQS FIFO queue. Name must end in `.fifo`.
- `content_based_deduplication = true`.
- DLQ: a separate FIFO queue (`*-dlq.fifo`) wired as the redrive target after 3 receive
  attempts. Tagged `var.project_tag`.
- Comment: `# messageGroupId = cityId ensures per-city ordering without coupling cities.`

### 4.6 `terraform/trigger-modern/eventbridge-pipe.tf`

```hcl
# MODERN PATH — SQS FIFO + EventBridge Pipe → Step Functions.
# Teaching point: zero compute, native SQS retry + DLQ, IAM-only security,
# FIFO ordering by messageGroupId. FIRE_AND_FORGET = no sync polling.

resource "aws_pipes_pipe" "mailer" {
  name     = "meetupmailer-trigger-${var.project_tag}"
  role_arn = aws_iam_role.pipe.arn
  source   = aws_sqs_queue.events_fifo.arn
  target   = aws_sfn_state_machine.orchestrator.arn

  source_parameters {
    sqs_queue_parameters {
      batch_size = 1
    }
  }

  target_parameters {
    step_function_state_machine_parameters {
      invocation_type = "FIRE_AND_FORGET"
    }
    input_template = <<-EOT
      { "cityId": "<$.body.cityId>", "batchId": "<$.body.batchId>" }
    EOT
  }
}
```

IAM role for the Pipe needs `sqs:ReceiveMessage` / `sqs:DeleteMessage` on the FIFO
queue and `states:StartExecution` on the orchestrator. No Lambda in the chain.

### 4.7 `terraform/semaphore/dynamodb-table.tf`

Single table, on-demand billing.

```hcl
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
    # TTL is best-effort (up to 48h). The sweep workflow is the real safety net.
  }

  tags = { Workshop = var.project_tag }
}
```

After the table is created, seed the counter item for `email-provider` using a
`null_resource` + `local-exec` provisioner that runs:

```bash
aws dynamodb put-item \
  --profile sf-demo \
  --region ${var.aws_region} \
  --table-name ${aws_dynamodb_table.semaphores.name} \
  --item '{"semaphore_id":{"S":"email-provider"},"current_count":{"N":"0"},"limit":{"N":"${var.concurrency_limit}"}}'
```

### 4.8 `semaphore/definitions/acquire.asl.json`

```json
{
  "Comment": "Acquire semaphore — atomic UpdateItem. Express workflow.",
  "StartAt": "AcquireSemaphore",
  "States": {
    "AcquireSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = current_count + :one",
        "ConditionExpression": "attribute_exists(semaphore_id) AND current_count < :limit",
        "ExpressionAttributeValues": {
          ":one": { "N": "1" },
          ":limit": { "N.$": "States.Format('{}', $.limit)" }
        },
        "ReturnValues": "UPDATED_NEW"
      },
      "Retry": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "Comment": "Jittered backoff — avoids thundering herd when many executions wake together.",
          "IntervalSeconds": 1,
          "MaxAttempts": 20,
          "BackoffRate": 2.0,
          "JitterStrategy": "FULL"
        }
      ],
      "ResultPath": "$.acquireResult",
      "End": true
    }
  }
}
```

### 4.9 `semaphore/definitions/release.asl.json`

```json
{
  "Comment": "Release semaphore — atomic decrement. Express workflow.",
  "StartAt": "ReleaseSemaphore",
  "States": {
    "ReleaseSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = current_count - :one",
        "ConditionExpression": "current_count > :zero",
        "ExpressionAttributeValues": {
          ":one": { "N": "1" },
          ":zero": { "N": "0" }
        }
      },
      "Retry": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "IntervalSeconds": 1,
          "MaxAttempts": 3,
          "BackoffRate": 2.0
        }
      ],
      "End": true
    }
  }
}
```

### 4.10 `semaphore/definitions/sweep.asl.json`

```json
{
  "Comment": "Sweep workflow — reclaims leaked semaphore locks past their TTL. Express workflow. Runs every N minutes via EventBridge Scheduler.",
  "StartAt": "ScanExpiredLocks",
  "States": {
    "ScanExpiredLocks": {
      "Type": "Task",
      "Resource": "arn:aws:states:::dynamodb:updateItem",
      "Comment": "Reset counter to 0 if expires_at has passed. Simple reset for demo — production would scan and decrement per expired entry.",
      "Parameters": {
        "TableName.$": "$.tableName",
        "Key": {
          "semaphore_id": { "S.$": "$.semaphoreId" }
        },
        "UpdateExpression": "SET current_count = :zero",
        "ConditionExpression": "expires_at < :now",
        "ExpressionAttributeValues": {
          ":zero": { "N": "0" },
          ":now": { "N.$": "States.Format('{}', $$.Execution.StartTime)" }
        }
      },
      "Catch": [
        {
          "ErrorEquals": ["DynamoDB.ConditionalCheckFailedException"],
          "Comment": "No expired locks — nothing to do.",
          "Next": "NoLocksToReclaim"
        }
      ],
      "End": true
    },
    "NoLocksToReclaim": {
      "Type": "Pass",
      "End": true
    }
  }
}
```

### 4.11 `workflow/definitions/orchestrator.asl.json`

The main Standard workflow. Acquire → MainWork → Release (always, including on failure).
MainWork is a 10-second `Wait` state for the demo so queueing is visible on stage.

```json
{
  "Comment": "MeetupMailer orchestrator. Standard SFN. Acquire semaphore → send email batch (mocked as Wait) → release. Release runs on both success and failure paths.",
  "StartAt": "AcquireSemaphore",
  "States": {
    "AcquireSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::states:startExecution.sync:2",
      "Parameters": {
        "StateMachineArn.$": "$.acquireStateMachineArn",
        "Input": {
          "tableName.$": "$.tableName",
          "semaphoreId": "email-provider",
          "limit.$": "$.concurrencyLimit"
        }
      },
      "ResultPath": "$.acquireOutput",
      "Next": "MainWork",
      "Catch": [
        {
          "ErrorEquals": ["States.ALL"],
          "Next": "ReleaseSemaphore",
          "ResultPath": "$.error"
        }
      ]
    },
    "MainWork": {
      "Type": "Wait",
      "Comment": "Mocked as 10s Wait for the demo. Replace with real work in production.",
      "Seconds": 10,
      "Next": "ReleaseSemaphore"
    },
    "ReleaseSemaphore": {
      "Type": "Task",
      "Resource": "arn:aws:states:::states:startExecution.sync:2",
      "Parameters": {
        "StateMachineArn.$": "$.releaseStateMachineArn",
        "Input": {
          "tableName.$": "$.tableName",
          "semaphoreId": "email-provider"
        }
      },
      "End": true
    }
  }
}
```

### 4.12 `scripts/fire-n-executions.sh`

```bash
#!/usr/bin/env bash
# Usage: ./scripts/fire-n-executions.sh <N>
# Fires N parallel orchestrator executions with distinct cityIds.
# Requires: aws CLI configured with sf-demo profile, ORCHESTRATOR_ARN env var set.

set -euo pipefail

N=${1:-10}
ORCHESTRATOR_ARN=${ORCHESTRATOR_ARN:-$(terraform -chdir=terraform output -raw orchestrator_arn)}

echo "Firing $N executions against: $ORCHESTRATOR_ARN"

for i in $(seq 1 "$N"); do
  CITY_ID="city-$(printf '%02d' "$i")"
  BATCH_ID="batch-$(date +%s)-$i"
  aws stepfunctions start-execution \
    --profile sf-demo \
    --state-machine-arn "$ORCHESTRATOR_ARN" \
    --name "demo-$CITY_ID-$(date +%s)" \
    --input "{\"cityId\":\"$CITY_ID\",\"batchId\":\"$BATCH_ID\"}" \
    --no-cli-pager &
done

wait
echo "All $N executions started. Open the Step Functions console to watch the queue."
```

### 4.13 `scripts/cost-comparison.sh`

```bash
#!/usr/bin/env bash
# Prints estimated cost for legacy vs modern trigger paths at a given message volume.
# Purely arithmetic — no AWS calls. Run after the demo as a teaching moment.

set -euo pipefail

MESSAGES=${1:-10000000}  # default 10M

# Pricing (verify the morning of the talk — these drift)
LAMBDA_REQUEST_PRICE=0.0000002   # per request
LAMBDA_GB_S_PRICE=0.0000166667  # per GB-second (128MB, ~100ms = 0.0125 GB-s)
SF_STANDARD_START=0.000025       # per execution (transition pricing applies separately)
PIPE_PRICE=0.0000004             # per invocation

LAMBDA_COST=$(echo "$MESSAGES * ($LAMBDA_REQUEST_PRICE + 0.0125 * $LAMBDA_GB_S_PRICE)" | bc -l)
SF_COST=$(echo "$MESSAGES * $SF_STANDARD_START" | bc -l)
PIPE_COST=$(echo "$MESSAGES * $PIPE_PRICE" | bc -l)

LEGACY_TOTAL=$(echo "$LAMBDA_COST + $SF_COST" | bc -l)
MODERN_TOTAL=$(echo "$PIPE_COST + $SF_COST" | bc -l)

printf "\n=== Cost estimate for %'.0f messages ===\n" "$MESSAGES"
printf "Legacy (Lambda + SFN):  \$%.2f\n" "$LEGACY_TOTAL"
printf "Modern (Pipe + SFN):    \$%.2f\n" "$MODERN_TOTAL"
printf "Saving:                 \$%.2f\n" "$(echo "$LEGACY_TOTAL - $MODERN_TOTAL" | bc -l)"
printf "\nNote: excludes CloudWatch, DynamoDB, and transition costs. Verify pricing before the talk.\n\n"
```

---

## 5. Tagging

Every AWS resource must include:

```hcl
tags = {
  Workshop = var.project_tag
}
```

This makes post-talk cost queries and cleanup trivial. In IAM resources (where `tags` isn't
always top-level), add the tag in the resource block wherever the provider supports it.

---

## 6. Outputs (`terraform/outputs.tf`)

```hcl
output "orchestrator_arn" {
  description = "ARN of the main Standard orchestrator state machine."
  value       = aws_sfn_state_machine.orchestrator.arn
}

output "legacy_queue_url" {
  description = "URL of the legacy SQS standard queue."
  value       = aws_sqs_queue.legacy_standard.url
}

output "modern_queue_url" {
  description = "URL of the modern SQS FIFO queue."
  value       = aws_sqs_queue.events_fifo.url
}

output "semaphore_table_name" {
  description = "Name of the DynamoDB semaphore table."
  value       = aws_dynamodb_table.semaphores.name
}

output "acquire_sfn_arn" {
  description = "ARN of the Acquire Express state machine."
  value       = aws_sfn_state_machine.acquire.arn
}

output "release_sfn_arn" {
  description = "ARN of the Release Express state machine."
  value       = aws_sfn_state_machine.release.arn
}
```

---

## 7. README.md

Write a clean, well-structured README with these sections:

1. **What this is** — one paragraph. MeetupMailer demo for the Step Functions Part 2 talk.
   Link to the talk abstract (placeholder URL — `<!-- TODO: add talk link -->`).
2. **Architecture** — two subsections: Trigger patterns (legacy vs modern), Semaphore pattern.
   Each with a brief description and a reference to the relevant Terraform module.
3. **Prerequisites** — aws CLI, Terraform >= 1.7, Node.js >= 20 (for Lambda zip).
4. **Setup**
   ```bash
   git clone https://github.com/ivansard/sf-concurrency-demo
   cd sf-concurrency-demo
   ./scripts/setup-aws-profile.sh        # creates the sf-demo CLI profile
   cp terraform/demo.tfvars.example terraform/demo.tfvars
   # edit demo.tfvars — set aws_region at minimum
   cd terraform && terraform init
   terraform plan -var-file=demo.tfvars
   terraform apply -var-file=demo.tfvars
   ```
5. **Running the demo**
   ```bash
   export ORCHESTRATOR_ARN=$(terraform -chdir=terraform output -raw orchestrator_arn)
   ./scripts/fire-n-executions.sh 10
   # Open the Step Functions console — watch 8 executions queue against a cap of 2
   ```
6. **Cost estimate**
   ```bash
   ./scripts/cost-comparison.sh 10000000   # estimate for 10M messages
   ```
7. **Teardown** — clear and prominent.
   ```bash
   cd terraform && terraform destroy -var-file=demo.tfvars
   # Verify: aws resourcegroupstaggingapi get-resources \
   #   --tag-filters Key=Workshop,Values=sf-part-2 \
   #   --profile sf-demo
   ```
8. **Key implementation notes** — four bullets: atomic counter vs Scan, jittered backoff,
   sweep workflow, tiered logging. One sentence each. This is what makes it production-grade
   vs the AWS sample.
9. **Speaker** — Ivan Sardelić · ISTECH · linkedin.com/in/ivan-sardelic

---

## 8. GitHub project setup (do this before writing any code)

1. Create the repo at `github.com/ivansard/sf-concurrency-demo`.
   - Public.
   - No README, no .gitignore from GitHub — the spec generates both.
   - Default branch: `main`.

2. Create the following GitHub labels (used for PRs and issues):
   - `terraform` (blue)
   - `demo` (green)
   - `talk-prep` (yellow)
   - `cleanup` (red) — for the post-talk destroy work

3. Create the following GitHub Milestones:
   - `Pre-talk infra` — deadline: day before the talk
   - `Post-talk cleanup` — deadline: day after the talk

4. Create the following GitHub Issues (assign to `ivansard`, label as noted):

   | # | Title | Label | Milestone |
   |---|-------|-------|-----------|
   | 1 | Bootstrap repo and Terraform skeleton | `terraform`, `talk-prep` | Pre-talk infra |
   | 2 | Implement legacy trigger path (SQS standard + Lambda) | `terraform` | Pre-talk infra |
   | 3 | Implement modern trigger path (SQS FIFO + EventBridge Pipe) | `terraform` | Pre-talk infra |
   | 4 | Implement semaphore — DynamoDB table + acquire/release/sweep | `terraform` | Pre-talk infra |
   | 5 | Implement orchestrator Standard SFN | `terraform` | Pre-talk infra |
   | 6 | Wire scripts: fire-n-executions.sh + cost-comparison.sh | `demo` | Pre-talk infra |
   | 7 | End-to-end rehearsal: deploy + run demo + verify cost guardrails | `demo`, `talk-prep` | Pre-talk infra |
   | 8 | Post-talk: terraform destroy + verify tag-based cleanup | `cleanup` | Post-talk cleanup |
   | 9 | Post-talk: add talk recording / slides link to README | `talk-prep` | Post-talk cleanup |

---

## 9. Cost guardrails (implement these, don't skip)

These are not optional. They protect the sandbox account.

1. **CloudWatch billing alarm** — `$5` threshold on `EstimatedCharges` in `us-east-1`
   (billing metrics only exist there). Alert to an SNS topic; the SNS topic should email
   `ivan.ssardelic@gmail.com`. Implement in a `terraform/billing-alarm.tf` file.

2. **Log group retention** — all CloudWatch log groups created by this module must have
   `retention_in_days = 1`. No exceptions.

3. **`log_level = "ERROR"` by default** — already enforced by `var.log_level`. Never
   change this in `demo.tfvars`. Only change to `ALL` in a local override for incident
   debugging.

4. **`include_execution_data = false` by default** — set this explicitly on every
   `aws_sfn_state_machine` logging configuration block.

---

## 10. What Claude Code should NOT do

- Do not run `terraform apply` without explicit confirmation.
- Do not hardcode any AWS account ID anywhere. Use `data.aws_caller_identity.current.account_id`.
- Do not commit `terraform.tfstate`, `.tfvars` files, or any file matching `.env*`.
- Do not create any resource outside the `eu-central-1` region without asking.
- Do not add CI/CD workflows (GitHub Actions). The repo is local-run only.
- Do not install or use any Terraform modules from the registry — write resources directly.
  This is a teaching repo; readers should see every resource explicitly.

---

## 11. Verification checklist (run before handing back)

- [ ] `terraform init` completes without errors
- [ ] `terraform validate` passes
- [ ] `terraform plan -var-file=demo.tfvars` produces a plan with no errors
- [ ] `.gitignore` correctly excludes `*.tfstate`, `*.tfvars`, `.terraform/`
- [ ] `demo.tfvars.example` is committed; `demo.tfvars` is not
- [ ] No AWS account ID appears anywhere in committed files
- [ ] All resources have the `Workshop = sf-part-2` tag
- [ ] All log groups have `retention_in_days = 1`
- [ ] `scripts/fire-n-executions.sh` is executable (`chmod +x`)
- [ ] `scripts/cost-comparison.sh` is executable
- [ ] `scripts/setup-aws-profile.sh` is executable
- [ ] README teardown section is present and accurate