#!/usr/bin/env bash
# Usage: ./scripts/fire-n-executions.sh [N]
# Fires N parallel orchestrator executions with distinct cityIds.
# Requires: aws CLI configured with sf-demo profile, terraform applied.
#
# The orchestrator input includes the semaphore ARNs and table name so the
# workflow can call acquire/release without those values being baked into
# the state machine definition — they vary per deployment.

set -euo pipefail

N=${1:-10}

ORCHESTRATOR_ARN=${ORCHESTRATOR_ARN:-$(terraform -chdir=terraform output -raw orchestrator_arn)}
ACQUIRE_ARN=$(terraform -chdir=terraform output -raw acquire_sfn_arn)
RELEASE_ARN=$(terraform -chdir=terraform output -raw release_sfn_arn)
TABLE_NAME=$(terraform -chdir=terraform output -raw semaphore_table_name)
CONCURRENCY_LIMIT=2

echo "Firing $N executions against: $ORCHESTRATOR_ARN"
echo "Semaphore cap: $CONCURRENCY_LIMIT"
echo ""

for i in $(seq 1 "$N"); do
  CITY_ID="city-$(printf '%02d' "$i")"
  BATCH_ID="batch-$(date +%s)-$i"
  aws stepfunctions start-execution \
    --profile sf-demo \
    --state-machine-arn "$ORCHESTRATOR_ARN" \
    --name "demo-${CITY_ID}-$(date +%s%N | cut -c1-13)" \
    --input "{
      \"cityId\": \"$CITY_ID\",
      \"batchId\": \"$BATCH_ID\",
      \"acquireStateMachineArn\": \"$ACQUIRE_ARN\",
      \"releaseStateMachineArn\": \"$RELEASE_ARN\",
      \"tableName\": \"$TABLE_NAME\",
      \"concurrencyLimit\": $CONCURRENCY_LIMIT
    }" \
    --no-cli-pager &
done

wait
echo ""
echo "All $N executions started. Open the Step Functions console to watch the queue."
echo "https://console.aws.amazon.com/states/home#/statemachines"
