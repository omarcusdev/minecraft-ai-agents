#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ ! -d "$REPO_ROOT/mindcraft-ce" ]; then
  echo "ERROR: mindcraft-ce not found. Run setup/local.sh or setup/aws.sh first."
  exit 1
fi

if [ -f "$REPO_ROOT/.aws-config.json" ]; then
  echo "=== Starting Agents (AWS) ==="
  REGION=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['region'])")
  PROFILE=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['profile'])")
  INSTANCE_ID=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['instanceId'])")

  SETTINGS_B64=$(base64 < "$REPO_ROOT/mindcraft-ce/settings.js")

  PROFILES_CMD=""
  for pfile in "$REPO_ROOT"/mindcraft-ce/profiles/*.json; do
    [ -f "$pfile" ] || continue
    BASENAME=$(basename "$pfile")
    P_B64=$(base64 < "$pfile")
    PROFILES_CMD="$PROFILES_CMD
echo '$P_B64' | base64 -d > /home/ec2-user/mindcraft-ce/profiles/$BASENAME"
  done

  CMD_B64=$(echo "
echo '$SETTINGS_B64' | base64 -d > /home/ec2-user/mindcraft-ce/settings.js
mkdir -p /home/ec2-user/mindcraft-ce/profiles
$PROFILES_CMD
cd /home/ec2-user/mindcraft-ce
nohup node main.js > /home/ec2-user/mindcraft.log 2>&1 &
echo \"Agents started (PID: \$!)\"
" | base64)

  CMD_ID=$(aws ssm send-command --profile "$PROFILE" --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --document-name "AWS-RunShellScript" \
    --parameters commands="[\"echo '$CMD_B64' | base64 -d | bash\"]" \
    --output text --query 'Command.CommandId')

  sleep 10

  RESULT=$(aws ssm get-command-invocation --profile "$PROFILE" --region "$REGION" \
    --command-id "$CMD_ID" --instance-id "$INSTANCE_ID" \
    --output json 2>/dev/null)
  echo "$RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('StandardOutputContent',''))" 2>/dev/null

  PUBLIC_IP=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['publicIp'])")
  echo ""
  echo "Minecraft server: $PUBLIC_IP:25565"
  echo "Monitor: scripts/status.sh"
else
  echo "=== Starting Agents (Local) ==="
  docker compose -f "$REPO_ROOT/docker-compose.yml" up -d
  cd "$REPO_ROOT/mindcraft-ce"
  echo "Starting mindcraft-ce... (Ctrl+C to stop)"
  node main.js
fi
