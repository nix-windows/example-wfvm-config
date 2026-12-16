#!/usr/bin/env bash
# Follow a bootstrapping instance through SSM, without ssh: the tail of its bootstrap log, every
# minute, until the log says "done" or shows an error.
#
#   bootstrap/watch.sh <instance-id>
#
# In the AWS account and region the AWS CLI is set up for (`AWS_PROFILE`, `AWS_REGION`, ...).
set -euo pipefail

id=${1:?usage: watch.sh <instance-id>}

until [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
  --query 'InstanceInformationList[0].PingStatus' --output text)" = Online ]; do
  echo "waiting for SSM to see $id..."
  sleep 30
done

while true; do
  cmd=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunPowerShellScript \
    --parameters 'commands=["Get-Content C:\\ProgramData\\wfvm-bootstrap.log -Tail 15 -ErrorAction SilentlyContinue"]' \
    --query Command.CommandId --output text)
  aws ssm wait command-executed --command-id "$cmd" --instance-id "$id" 2>/dev/null || true
  out=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$id" \
    --query StandardOutputContent --output text)
  clear
  date
  echo "$out"
  if grep -q '^== .* done$' <<<"$out"; then
    echo "bootstrap finished"
    exit 0
  fi
  if grep -qiE 'exception|exited with|error:' <<<"$out"; then
    echo "bootstrap reported an error"
    exit 1
  fi
  sleep 60
done
