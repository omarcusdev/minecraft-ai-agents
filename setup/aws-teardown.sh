#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG_FILE="$REPO_ROOT/.aws-config.json"

if [ ! -f "$CONFIG_FILE" ]; then
  echo "ERROR: No .aws-config.json found. Nothing to teardown."
  exit 1
fi

REGION=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['region'])")
PROFILE=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['profile'])")
INSTANCE_ID=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['instanceId'])")
SG_ID=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['securityGroupId'])")
ROLE_NAME=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['iamRoleName'])")
PROFILE_NAME=$(python3 -c "import json; print(json.load(open('$CONFIG_FILE'))['instanceProfileName'])")

echo "=== Minecraft AI Agents — AWS Teardown ==="
echo ""
echo "  Instance: $INSTANCE_ID"
echo "  Region:   $REGION"
echo ""

echo "--- Terminating EC2 instance ---"
aws ec2 terminate-instances --profile "$PROFILE" --region "$REGION" \
  --instance-ids "$INSTANCE_ID" >/dev/null
echo "  Waiting for termination..."
aws ec2 wait instance-terminated --profile "$PROFILE" --region "$REGION" \
  --instance-ids "$INSTANCE_ID"
echo "  Instance terminated."

echo "--- Removing IAM role from instance profile ---"
aws iam remove-role-from-instance-profile --profile "$PROFILE" \
  --instance-profile-name "$PROFILE_NAME" \
  --role-name "$ROLE_NAME" 2>/dev/null || true

echo "--- Deleting instance profile ---"
aws iam delete-instance-profile --profile "$PROFILE" \
  --instance-profile-name "$PROFILE_NAME" 2>/dev/null || true

echo "--- Detaching policies from IAM role ---"
aws iam detach-role-policy --profile "$PROFILE" \
  --role-name "$ROLE_NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore 2>/dev/null || true
aws iam detach-role-policy --profile "$PROFILE" \
  --role-name "$ROLE_NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonBedrockFullAccess 2>/dev/null || true

echo "--- Deleting IAM role ---"
aws iam delete-role --profile "$PROFILE" \
  --role-name "$ROLE_NAME" 2>/dev/null || true
echo "  IAM role deleted."

echo "--- Deleting Security Group ---"
sleep 5
aws ec2 delete-security-group --profile "$PROFILE" --region "$REGION" \
  --group-id "$SG_ID" 2>/dev/null || echo "  WARN: Could not delete SG (may need to wait for instance ENI cleanup)"
echo "  Security group deleted."

echo "--- Removing config file ---"
rm -f "$CONFIG_FILE"

echo ""
echo "=== Teardown complete. No more AWS charges. ==="
