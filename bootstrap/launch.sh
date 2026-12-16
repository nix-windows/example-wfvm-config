#!/usr/bin/env bash
# Launch a fresh Windows Server instance that sets itself up from this configuration: Nix from
# a bootstrap Nix (zip or MSI), then this flake at a fixed revision (user-data.ps1).
# Follow it through SSM: watch.sh.
#
#   bootstrap/launch.sh <name> [<rev>]
#
# <name> names the instance (tag Name, e.g. wfvm-fresh-test-1); <rev> defaults to HEAD, which
# must be pushed. The new instance sits beside an existing one, `BESIDE`: its subnet,
# security group and instance profile (which must allow SSM). The AWS account and region are
# the AWS CLI's own (`AWS_PROFILE`, `AWS_REGION`, ...). Settings below can be overridden from
# the environment.
set -euo pipefail

name=${1:?usage: launch.sh <name> [<rev>]}
rev=${2:-$(git -C "$(dirname "$0")/.." rev-parse HEAD)}
: "${BESIDE:?set BESIDE to an instance whose subnet, security group and instance profile to use}"
: "${INSTANCE_TYPE:=c7i.4xlarge}"
: "${DISK_GB:=300}"
# the bootstrap Nix: a zip of Nix and its DLLs, or an MSI installing them to Program Files
: "${BOOTSTRAP:=https://github.com/obsidiansystems/nix/releases/download/nix-bootstrap-msi-windows-provisional-2/nix-bootstrap-x86_64.msi}"
# extra nix.conf lines for the bootstrap build. By default, the binary cache the existing
# machine fills, which is readable only from inside its VPC (through an S3 gateway endpoint)
: "${EXTRA_NIX_CONF:=substituters = https://nix-windows-cache-8864f11c.s3.us-east-1.amazonaws.com
trusted-public-keys = nix-windows-cache-1:sLtO+a5rYU5KN3/jSGLE3+O7yP19YJPsStLebQkpZNA=}"
# a stock Windows Server 2025 AMI, as AWS publishes it
: "${AMI:=$(aws ssm get-parameter --name /aws/service/ami-windows-latest/Windows_Server-2025-English-Full-Base --query Parameter.Value --output text)}"

git -C "$(dirname "$0")/.." branch -r --contains "$rev" | grep -q . || {
  echo "revision $rev is not pushed" >&2
  exit 1
}

read -r subnet sg profile <<<"$(aws ec2 describe-instances --instance-ids "$BESIDE" --query \
  'Reservations[0].Instances[0].[SubnetId,SecurityGroups[0].GroupId,IamInstanceProfile.Arn]' --output text)"

userdata=$(mktemp)
trap 'rm -f "$userdata"' EXIT
sed -e "s|@bootstrap@|$BOOTSTRAP|" -e "s|@rev@|$rev|" "$(dirname "$0")/user-data.ps1" |
  awk -v conf="$EXTRA_NIX_CONF" '{ if ($0 == "@extraNixConf@") print conf; else print }' >"$userdata"

aws ec2 run-instances \
  --image-id "$AMI" \
  --instance-type "$INSTANCE_TYPE" \
  --subnet-id "$subnet" \
  --security-group-ids "$sg" \
  --iam-instance-profile "Arn=$profile" \
  --block-device-mappings "DeviceName=/dev/sda1,Ebs={VolumeSize=$DISK_GB,VolumeType=gp3,DeleteOnTermination=true}" \
  --user-data "file://$userdata" \
  --tag-specifications \
  "ResourceType=instance,Tags=[{Key=Name,Value=$name},{Key=purpose,Value=wfvm fresh-machine test of example-wfvm-config $rev},{Key=owner,Value=jcericson}]" \
  "ResourceType=volume,Tags=[{Key=Name,Value=$name}]" \
  --query 'Instances[0].InstanceId' --output text
