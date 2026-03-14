#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

BOLD="\033[1m"
DIM="\033[2m"
RESET="\033[0m"
GREEN="\033[32m"
YELLOW="\033[33m"
CYAN="\033[36m"
WHITE="\033[37m"

COST_SCRIPT='
const fs = require("fs");
const pricing = {
  "opus-4-6": { input: 15.0, output: 75.0 },
  "opus-4.6": { input: 15.0, output: 75.0 },
  "sonnet-4-6": { input: 3.0, output: 15.0 },
  "sonnet-4-5": { input: 3.0, output: 15.0 },
  "sonnet-4.6": { input: 3.0, output: 15.0 },
  "haiku-4-5": { input: 0.8, output: 4.0 },
  "haiku-4.5": { input: 0.8, output: 4.0 },
  "default": { input: 3.0, output: 15.0 }
};
const getPricing = (model) => {
  const m = model.toLowerCase();
  for (const [key, val] of Object.entries(pricing)) {
    if (key !== "default" && m.includes(key)) return val;
  }
  return pricing["default"];
};
const usagePath = process.argv[2] || "./bedrock-usage.json";
let usage = {};
try { usage = JSON.parse(fs.readFileSync(usagePath, "utf8")); }
catch { console.log("NO_DATA"); process.exit(0); }
let grandIn = 0, grandOut = 0, grandReqs = 0, grandCost = 0;
Object.keys(usage).sort().forEach(day => {
  console.log("DAY:" + day);
  Object.entries(usage[day]).forEach(([model, data]) => {
    const p = getPricing(model);
    const cost = (data.input_tokens / 1e6) * p.input + (data.output_tokens / 1e6) * p.output;
    grandIn += data.input_tokens; grandOut += data.output_tokens;
    grandReqs += data.requests; grandCost += cost;
    console.log("MODEL:" + model + "|" + data.input_tokens + "|" + data.output_tokens + "|" + data.requests + "|" + cost.toFixed(4));
  });
});
console.log("TOTAL:" + grandIn + "|" + grandOut + "|" + grandReqs + "|" + grandCost.toFixed(4));
'

get_cost_data() {
  if [ -f "$REPO_ROOT/.aws-config.json" ]; then
    local region profile instance_id
    region=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['region'])")
    profile=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['profile'])")
    instance_id=$(python3 -c "import json; print(json.load(open('$REPO_ROOT/.aws-config.json'))['instanceId'])")

    local cost_b64
    cost_b64=$(echo "$COST_SCRIPT" | base64)
    local cmd_id
    cmd_id=$(aws ssm send-command --profile "$profile" --region "$region" \
      --instance-ids "$instance_id" \
      --document-name "AWS-RunShellScript" \
      --parameters commands="[\"echo '$cost_b64' | base64 -d | node - /home/ec2-user/mindcraft-ce/bedrock-usage.json\"]" \
      --output text --query 'Command.CommandId' 2>/dev/null)

    sleep 5
    aws ssm get-command-invocation --profile "$profile" --region "$region" \
      --command-id "$cmd_id" --instance-id "$instance_id" \
      --output json 2>/dev/null | python3 -c "import sys,json; print(json.load(sys.stdin)['StandardOutputContent'])" 2>/dev/null
  else
    echo "$COST_SCRIPT" | node - "$REPO_ROOT/mindcraft-ce/bedrock-usage.json" 2>/dev/null
  fi
}

RAW=$(get_cost_data)

if [ "$RAW" = "NO_DATA" ] || [ -z "$RAW" ]; then
  printf "\n  ${YELLOW}No usage data yet. Agents need to run with Bedrock first.${RESET}\n"
  exit 0
fi

printf "\n${BOLD}${CYAN}"
echo "  ╔══════════════════════════════════════════════════════════════╗"
echo "  ║              BEDROCK USAGE & COST REPORT                    ║"
echo "  ╚══════════════════════════════════════════════════════════════╝"
printf "${RESET}\n"

echo "$RAW" | while IFS= read -r line; do
  case "$line" in
    DAY:*)
      printf "  ${BOLD}${WHITE}${line#DAY:}${RESET}\n"
      printf "  ${DIM}%-40s %10s %10s %6s %10s${RESET}\n" "Model" "Input" "Output" "Reqs" "Cost"
      printf "  ${DIM}────────────────────────────────────────────────────────────────────${RESET}\n"
      ;;
    MODEL:*)
      data="${line#MODEL:}"
      model=$(echo "$data" | cut -d'|' -f1)
      inp=$(echo "$data" | cut -d'|' -f2)
      out=$(echo "$data" | cut -d'|' -f3)
      reqs=$(echo "$data" | cut -d'|' -f4)
      cost=$(echo "$data" | cut -d'|' -f5)
      printf "  ${WHITE}%-40s${RESET} %10s %10s %6s ${GREEN}\$%s${RESET}\n" "$model" "$inp" "$out" "$reqs" "$cost"
      ;;
    TOTAL:*)
      data="${line#TOTAL:}"
      inp=$(echo "$data" | cut -d'|' -f1)
      out=$(echo "$data" | cut -d'|' -f2)
      reqs=$(echo "$data" | cut -d'|' -f3)
      total=$(echo "$data" | cut -d'|' -f4)
      printf "\n  ${BOLD}${DIM}════════════════════════════════════════════════════════════════════${RESET}\n"
      printf "  ${BOLD}TOTAL${RESET}  In: %s  Out: %s  Reqs: %s  ${BOLD}${YELLOW}Cost: \$%s${RESET}\n" "$inp" "$out" "$reqs" "$total"
      ;;
  esac
done

printf "\n"
