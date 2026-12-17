#!/usr/bin/env bash
# Follow a bootstrapping instance through SSM, without ssh: its bootstrap log as it grows, every
# new line printed once, until the log says "done" or shows an error. Derivation resolution, a
# line per derivation, is left out.
#
#   bootstrap/watch.sh <instance-id>
#
# In the AWS account and region the AWS CLI is set up for (`AWS_PROFILE`, `AWS_REGION`, ...).
set -euo pipefail

id=${1:?usage: watch.sh <instance-id>}

until [ "$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
  --query 'InstanceInformationList[0].PingStatus' --output text)" = Online ]; do
  echo "waiting for SSM to see $id..."
  sleep 15
done

# Run on the instance: the log's lines after the first SEEN, 120 at most and each cut to 300
# characters (SSM keeps 24 KB of a command's output), then how far that read, on a line of its own
read -r -d '' poll <<'EOF' || true
$n = SEEN
Get-Content C:\ProgramData\wfvm-bootstrap.log -ErrorAction SilentlyContinue |
  Select-Object -Skip $n -First 120 |
  ForEach-Object {
    $n++
    if ($_ -notmatch '^resolved derivation') {
      if ($_.Length -gt 300) { $_.Substring(0, 300) + [char]0x2026 } else { $_ }
    }
  }
"@@ $n"
EOF

seen=0
while true; do
  params=$(jq -n --arg c "${poll//SEEN/$seen}" '{commands: [$c]}')
  cmd=$(aws ssm send-command --instance-ids "$id" --document-name AWS-RunPowerShellScript \
    --parameters "$params" --query Command.CommandId --output text)
  aws ssm wait command-executed --command-id "$cmd" --instance-id "$id" 2>/dev/null || true
  out=$(aws ssm get-command-invocation --command-id "$cmd" --instance-id "$id" \
    --query StandardOutputContent --output text | tr -d '\r')
  next=$(grep -o '^@@ [0-9]*' <<<"$out" | tail -n 1 | cut -c4- || true)
  seen=${next:-$seen}
  lines=$(grep -v '^@@ [0-9]*$' <<<"$out" || true)
  [ -n "$lines" ] && printf '%s\n' "$lines"
  if grep -q '^== .* done' <<<"$lines"; then
    echo "bootstrap finished"
    exit 0
  fi
  # the bootstrap's own failure, as the PowerShell transcript records it, not any "error" in a
  # build's log
  if grep -q 'TerminatingError(' <<<"$lines"; then
    echo "bootstrap reported an error"
    exit 1
  fi
  sleep 3
done
