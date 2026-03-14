#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ -f "$REPO_ROOT/.aws-config.json" ]; then
  echo "=== Stopping Agents (AWS) ==="
  REGION=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['region'])")
  PROFILE=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['profile'])")
  INSTANCE_ID=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['instanceId'])")

  CMD_B64=$(echo 'pkill -f "node main.js" 2>/dev/null || true; echo "Agents stopped"' | base64)

  aws ssm send-command --profile "$PROFILE" --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --document-name "AWS-RunShellScript" \
    --parameters commands="[\"echo '$CMD_B64' | base64 -d | bash\"]" \
    --output text --query 'Command.CommandId' >/dev/null

  echo "Stop command sent. Agents will shut down shortly."
else
  echo "=== Stopping Agents (Local) ==="
  pkill -f "node main.js" 2>/dev/null || echo "No agent process found."
  docker compose -f "$REPO_ROOT/docker-compose.yml" down 2>/dev/null || echo "No Docker containers found."
  echo "Stopped."
fi
