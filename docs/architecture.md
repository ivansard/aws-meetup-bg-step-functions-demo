# Architecture

## System boundary diagram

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

## Trigger comparison

| Attribute               | Legacy (SQS Standard + Lambda)            | Modern (SQS FIFO + EventBridge Pipe)         |
|-------------------------|-------------------------------------------|----------------------------------------------|
| Compute                 | Lambda invocation per message             | Zero compute                                 |
| Cold starts             | Yes                                       | No                                           |
| Ordering                | Best-effort                               | Per-`messageGroupId` (= cityId) FIFO         |
| Dead-letter handling    | Manual / not implemented in demo          | Native SQS DLQ after 3 receive attempts      |
| Concurrency control     | `reserved_concurrent_executions` on Lambda | Semaphore in orchestrator                   |
| Cost at 10M messages    | ~$0.50 (Lambda) + SFN                     | ~$0.40 (Pipe) + SFN                          |
| Terraform module        | `terraform/trigger-legacy/`               | `terraform/trigger-modern/`                  |

## Semaphore pattern

| Component               | Purpose                                                |
|-------------------------|--------------------------------------------------------|
| DynamoDB counter item   | Single `email-provider` row; `current_count` tracks active sessions |
| Acquire (Express SFN)   | `UpdateItem` with `ConditionExpression`: increment only if `current_count < limit` |
| Release (Express SFN)   | `UpdateItem` with `ConditionExpression`: decrement only if `current_count > 0` |
| Sweep (Express SFN)     | Runs every N minutes via EventBridge Scheduler; resets counter to 0 to recover leaked locks |
| Jittered backoff        | `JitterStrategy: FULL` on acquire retries — prevents thundering herd when many executions unblock simultaneously |

## Why atomic counter, not Scan?

A DynamoDB `UpdateItem` with `ConditionExpression` is O(1) regardless of how many cities
(tenants) are using MeetupMailer. A `Scan`-based approach would degrade linearly as the
tenant count grows, and would introduce race conditions requiring additional locking.

## Why a sweep workflow?

If the orchestrator crashes between acquiring and releasing the semaphore, `current_count`
is never decremented. Without a sweep, leaked locks accumulate and eventually block all
email sends indefinitely. The sweep workflow provides a safety net that runs independently
of any individual execution.

## Module structure

```
terraform/
├── main.tf               # root: provider config, module instantiation
├── variables.tf           # all input variables
├── outputs.tf             # surface key ARNs and URLs
├── billing-alarm.tf       # $5 CloudWatch billing alarm (us-east-1)
├── trigger-legacy/        # module: SQS Standard + Lambda
├── trigger-modern/        # module: SQS FIFO + EventBridge Pipe
├── semaphore/             # module: DynamoDB + acquire/release/sweep Express SFNs
└── workflow/              # module: Orchestrator Standard SFN
```
