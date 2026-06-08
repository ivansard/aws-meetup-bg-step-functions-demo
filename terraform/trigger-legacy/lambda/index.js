// Ref: https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html
// LEGACY PATH — Minimal SQS → Step Functions forwarder.
// Teaching point: if you're only forwarding messages with no enrichment, you don't need Lambda.
// The EventBridge Pipe in trigger-modern does the same job with zero compute.

const { SFNClient, StartExecutionCommand } = require("@aws-sdk/client-sfn");
const client = new SFNClient({});

exports.handler = async (event) => {
  for (const record of event.Records) {
    const body = JSON.parse(record.body);
    await client.send(
      new StartExecutionCommand({
        stateMachineArn: process.env.ORCHESTRATOR_ARN,
        input: JSON.stringify({
          cityId:                body.cityId,
          batchId:               body.batchId,
          acquireStateMachineArn: process.env.ACQUIRE_SFN_ARN,
          releaseStateMachineArn: process.env.RELEASE_SFN_ARN,
          tableName:             process.env.TABLE_NAME,
          concurrencyLimit:      Number(process.env.CONCURRENCY_LIMIT),
        }),
      })
    );
  }
};
