# MeetupMailer — Step Functions Concurrency Demo

<!-- TODO: add talk link -->

A public reference repository for an AWS Belgrade Meetup talk on Step Functions cost and
resource management. It demonstrates two trigger patterns side-by-side (legacy SQS + Lambda
vs modern SQS FIFO + EventBridge Pipe) and a production-grade DynamoDB semaphore pattern for
capping downstream concurrency. See `.claude/INITIAL.md` for the full implementation spec.

---

## MeetupMailer — the scenario

**MeetupMailer** is a fictional multi-tenant SaaS that manages event communications for AWS
meetup chapters across many cities. Each city chapter (Belgrade, Amsterdam, Berlin, etc.) is
a **tenant** identified by a `cityId`. When an organiser confirms or updates an event,
MeetupMailer queues an email batch job for that city's attendees.

The downstream email provider enforces a **rate limit of 2 concurrent active sending
sessions**. Exceeding it results in `429 Too Many Requests` and failed batches. This single
constraint drives every architectural decision in the demo:

- **Why SQS FIFO?** Per-city ordering — Belgrade's emails stay in sequence; cities are
  independent of each other. `messageGroupId = cityId`.
- **Why EventBridge Pipe, not Lambda?** All the trigger does is forward a queued job to the
  orchestrator. There is no enrichment logic. Lambda here is pure overhead.
- **Why a semaphore?** The email provider cannot handle more than 2 concurrent batches.
  Without a cap, 10 cities firing simultaneously would overwhelm it.
- **Why atomic counter, not Scan?** A single `UpdateItem` with a `ConditionExpression` is
  O(1) regardless of tenant count. Scan degrades linearly.
- **Why a sweep workflow?** If the orchestrator crashes mid-execution, the semaphore counter
  is never decremented. Without a sweep, leaked locks accumulate and block all sends.

### System boundary diagram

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
  ├─ MainWork              (mocked as 10s Wait in demo; real = HTTP call to email provider)
  └─ ReleaseSemaphore      (Express SFN → DynamoDB UpdateItem)
     │
     ▼
Email Provider API  (rate-limited to N concurrent sessions)

EventBridge Scheduler (every 5 min)
     │
     ▼
Sweep Workflow  (Express SFN → DynamoDB — reclaims leaked locks)
```

### Demo scenario

Ten cities all confirm their events at the same time. Ten batch jobs land on the FIFO queue
simultaneously. The Pipe forwards all ten to the Orchestrator. The semaphore allows 2 in,
and 8 sit in jittered backoff. Watch the Step Functions console drain in real time as each
batch completes and releases its lock slot to the next city in queue.

---

## Architecture

### Trigger patterns

**Legacy — `terraform/trigger-legacy/`**

An SQS Standard queue feeds a Lambda function which calls `StartExecution` on the
orchestrator. `reserved_concurrent_executions = 2` is set on the Lambda to cap throughput.
Teaching point: Lambda adds cold-start latency, reserved-concurrency tuning, and potential
ENI churn if deployed inside a VPC — all for a function that does nothing except forward a
message. There is also no DLQ, so failed messages are silently lost.

**Modern — `terraform/trigger-modern/`**

An SQS FIFO queue feeds an EventBridge Pipe directly into the orchestrator with
`FIRE_AND_FORGET` invocation. Zero compute, native SQS retry + DLQ after 3 receive attempts,
IAM-only security surface, and FIFO ordering by `messageGroupId = cityId`. The Pipe's
`input_template` injects the semaphore ARNs and table name as static values at deploy time
while passing `cityId` and `batchId` dynamically from the message body.

### Semaphore pattern — `terraform/semaphore/`

Three Express Step Functions wrap DynamoDB `UpdateItem` calls:

- **Acquire** — increments `current_count` only if it is below `limit`. Retries 20 times
  with jittered exponential backoff on `ConditionalCheckFailedException`.
- **Release** — decrements `current_count` only if it is above 0.
- **Sweep** — resets `current_count` to 0 if it is non-zero. Runs every 5 minutes via
  EventBridge Scheduler to recover from executions that crashed without releasing.

The orchestrator calls Acquire and Release as nested synchronous Express SFNs
(`startExecution.sync:2`), which keeps execution history in the Standard workflow while
keeping the semaphore operations cheap (Express billing).

---

## Prerequisites

- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html)
- [Terraform >= 1.7](https://developer.hashicorp.com/terraform/install)
- [Node.js >= 20](https://nodejs.org/) — required for the Lambda zip in the legacy path

---

## Setup

```bash
git clone https://github.com/ivansard/sf-concurrency-demo
cd sf-concurrency-demo

# 1. Configure the sf-demo AWS CLI profile
./scripts/setup-aws-profile.sh

# 2. Create your tfvars file
cp terraform/demo.tfvars.example terraform/demo.tfvars
# Edit demo.tfvars — aws_region is the only required change (set to eu-central-1)

# 3. Initialise and apply
cd terraform
terraform init
terraform plan -var-file=demo.tfvars
terraform apply -var-file=demo.tfvars
```

> **Note:** `terraform apply` will prompt for confirmation before creating any resources.
> The billing alarm sends a confirmation email to `ivan.ssardelic@gmail.com` — confirm the
> SNS subscription to activate it.

---

## Running the demo

```bash
# Export the orchestrator ARN from Terraform outputs
export ORCHESTRATOR_ARN=$(terraform -chdir=terraform output -raw orchestrator_arn)

# Fire 10 parallel executions (one per city)
./scripts/fire-n-executions.sh 10

# Open the Step Functions console — watch 8 executions queue against a cap of 2
# https://console.aws.amazon.com/states/home#/statemachines
```

---

## Cost estimate

```bash
# Estimate for 10M messages (default)
./scripts/cost-comparison.sh 10000000

# Custom volume
./scripts/cost-comparison.sh 1000000
```

---

## Teardown

> Run this after the talk. The `Workshop = sf-part-2` tag makes verification trivial.

```bash
cd terraform
terraform destroy -var-file=demo.tfvars

# Verify all tagged resources are gone
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Workshop,Values=sf-part-2 \
  --profile sf-demo
```

---

## Key implementation notes

- **Atomic counter, not Scan** — a single `UpdateItem` with `ConditionExpression` is O(1) at
  any tenant scale; Scan degrades linearly and introduces race conditions.
- **Jittered backoff** — `JitterStrategy: FULL` on acquire retries prevents the thundering
  herd when all waiting executions try to acquire simultaneously after a slot opens.
- **Sweep workflow** — runs independently of any execution every 5 minutes; the only reliable
  recovery mechanism when an orchestrator crashes between acquire and release.
- **Tiered logging** — `log_level = "ERROR"` and `include_execution_data = false` by default;
  flip to `ALL` only for incident debugging to avoid CloudWatch cost surprises.

---

## Reference documentation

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

> **Morning-of reminder:** verify all pricing numbers against the pages above before going on
> stage. The numbers in `scripts/cost-comparison.sh` may have drifted since this was written.

---

## Speaker

**Ivan Sardelić** · ISTECH · [linkedin.com/in/ivan-sardelic](https://linkedin.com/in/ivan-sardelic)
