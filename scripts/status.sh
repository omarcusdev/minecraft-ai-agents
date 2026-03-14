#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

BOLD="\033[1m"
DIM="\033[2m"
RESET="\033[0m"
GREEN="\033[32m"
RED="\033[31m"
YELLOW="\033[33m"
CYAN="\033[36m"
WHITE="\033[37m"

REFRESH="${1:-30}"

print_header() {
  clear
  printf "${BOLD}${CYAN}"
  echo "  ╔══════════════════════════════════════════════════════════════╗"
  echo "  ║              MINECRAFT AI AGENTS — STATUS                   ║"
  echo "  ╚══════════════════════════════════════════════════════════════╝"
  printf "${RESET}\n"
}

get_log_content() {
  if [ -f "$REPO_ROOT/.aws-config.json" ]; then
    local region profile instance_id
    region=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['region'])")
    profile=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['profile'])")
    instance_id=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['instanceId'])")

    local cmd_id
    cmd_id=$(aws ssm send-command --profile "$profile" --region "$region" \
      --instance-ids "$instance_id" \
      --document-name "AWS-RunShellScript" \
      --parameters commands='["tail -50 /home/ec2-user/mindcraft.log 2>/dev/null || echo NO_LOG"]' \
      --output text --query 'Command.CommandId' 2>/dev/null) || return 1

    sleep 5

    aws ssm get-command-invocation --profile "$profile" --region "$region" \
      --command-id "$cmd_id" --instance-id "$instance_id" \
      --output json 2>/dev/null | python3 -c "import sys,json; print(json.load(sys.stdin)['StandardOutputContent'])" 2>/dev/null
  else
    local log_file="$REPO_ROOT/mindcraft-ce/mindcraft.log"
    if [ -f "$log_file" ]; then
      tail -50 "$log_file"
    else
      echo "NO_LOG"
    fi
  fi
}

while true; do
  print_header

  LOG=$(get_log_content 2>/dev/null || echo "Failed to retrieve logs")

  if [ "$LOG" = "NO_LOG" ] || [ "$LOG" = "Failed to retrieve logs" ]; then
    printf "  ${RED}No log data available. Are agents running?${RESET}\n"
  else
    AGENT_LINES=$(echo "$LOG" | grep "full response" || true)
    if [ -n "$AGENT_LINES" ]; then
      printf "  ${BOLD}RECENT ACTIVITY${RESET}\n"
      printf "  ${DIM}────────────────────────────────────────────────────────${RESET}\n"
      echo "$AGENT_LINES" | tail -15 | while IFS= read -r line; do
        local_ts=$(echo "$line" | sed -n 's/^\[\([0-9:]*\)\].*/\1/p')
        agent=$(echo "$line" | sed -n 's/.*\] \([A-Za-z]*\) full response.*/\1/p')
        msg=$(echo "$line" | sed 's/.*full response to [^:]*: ""\(.*\)""/\1/' | head -c 100)
        [ -z "$agent" ] && continue
        printf "  ${DIM}%s${RESET} ${GREEN}%-8s${RESET} %s\n" "${local_ts:-??:??:??}" "$agent" "$msg"
      done
    else
      printf "  ${YELLOW}No agent responses in recent log.${RESET}\n"
    fi
  fi

  printf "\n  ${DIM}Updated: $(date '+%H:%M:%S') | Refresh: ${REFRESH}s | Ctrl+C to exit${RESET}\n"
  sleep "$REFRESH"
done
