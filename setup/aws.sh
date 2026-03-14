#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MINDCRAFT_REPO="https://github.com/mindcraft-ce/mindcraft-ce.git"
MINDCRAFT_COMMIT="addfb9cd31616c9b800c2930083d8983bd88799d"

parse_args() {
  REGION=""; PROFILE=""; INSTANCE_TYPE="t3.xlarge"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --region) REGION="$2"; shift 2 ;;
      --profile) PROFILE="$2"; shift 2 ;;
      --instance-type) INSTANCE_TYPE="$2"; shift 2 ;;
      *) echo "Unknown option: $1"; exit 1 ;;
    esac
  done
  if [ -z "$REGION" ] || [ -z "$PROFILE" ]; then
    echo "Usage: setup/aws.sh --region <region> --profile <profile> [--instance-type <type>]"
    exit 1
  fi
}
parse_args "$@"

echo "=== Minecraft AI Agents — AWS Setup ==="
echo ""

if ! command -v aws &>/dev/null; then
  echo "ERROR: AWS CLI is not installed."
  echo "Install: https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html"
  exit 1
fi

if ! aws sts get-caller-identity --profile "$PROFILE" --region "$REGION" &>/dev/null; then
  echo "ERROR: AWS credentials not valid for profile '$PROFILE'."
  exit 1
fi

if [ -f "$REPO_ROOT/.aws-config.json" ]; then
  echo "ERROR: .aws-config.json already exists. Run setup/aws-teardown.sh first or delete it."
  exit 1
fi

MY_IP=$(curl -s https://checkip.amazonaws.com)/32
echo "Detected IP: $MY_IP"

echo "--- Creating Security Group ---"
VPC_ID=$(aws ec2 describe-vpcs --profile "$PROFILE" --region "$REGION" \
  --filters "Name=isDefault,Values=true" \
  --query 'Vpcs[0].VpcId' --output text)

SG_ID=$(aws ec2 create-security-group --profile "$PROFILE" --region "$REGION" \
  --group-name "minecraft-ai-agents-$(date +%s)" \
  --description "Minecraft AI Agents" \
  --vpc-id "$VPC_ID" \
  --output text --query 'GroupId')

aws ec2 authorize-security-group-ingress --profile "$PROFILE" --region "$REGION" \
  --group-id "$SG_ID" --protocol tcp --port 25565 --cidr 0.0.0.0/0
aws ec2 authorize-security-group-ingress --profile "$PROFILE" --region "$REGION" \
  --group-id "$SG_ID" --protocol tcp --port 8080 --cidr "$MY_IP"

echo "  Security Group: $SG_ID"

echo "--- Creating IAM Role ---"
ROLE_NAME="MinecraftAIAgents-$(date +%s)"
TRUST_POLICY='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}'

aws iam create-role --profile "$PROFILE" \
  --role-name "$ROLE_NAME" \
  --assume-role-policy-document "$TRUST_POLICY" \
  --output text --query 'Role.Arn' >/dev/null

aws iam attach-role-policy --profile "$PROFILE" \
  --role-name "$ROLE_NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam attach-role-policy --profile "$PROFILE" \
  --role-name "$ROLE_NAME" \
  --policy-arn arn:aws:iam::aws:policy/AmazonBedrockFullAccess

INSTANCE_PROFILE_NAME="$ROLE_NAME"
aws iam create-instance-profile --profile "$PROFILE" \
  --instance-profile-name "$INSTANCE_PROFILE_NAME" >/dev/null
aws iam add-role-to-instance-profile --profile "$PROFILE" \
  --instance-profile-name "$INSTANCE_PROFILE_NAME" \
  --role-name "$ROLE_NAME"

echo "  IAM Role: $ROLE_NAME"

echo "--- Waiting for instance profile propagation (15s) ---"
sleep 15

echo "--- Launching EC2 Instance ---"
AMI_ID=$(aws ssm get-parameters --profile "$PROFILE" --region "$REGION" \
  --names /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query 'Parameters[0].Value' --output text)

INSTANCE_ID=$(aws ec2 run-instances --profile "$PROFILE" --region "$REGION" \
  --image-id "$AMI_ID" \
  --instance-type "$INSTANCE_TYPE" \
  --iam-instance-profile Name="$INSTANCE_PROFILE_NAME" \
  --security-group-ids "$SG_ID" \
  --block-device-mappings '[{"DeviceName":"/dev/xvda","Ebs":{"VolumeSize":30,"VolumeType":"gp3"}}]' \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=minecraft-ai-agents}]" \
  --output text --query 'Instances[0].InstanceId')

echo "  Instance: $INSTANCE_ID"

echo "--- Waiting for instance to be running ---"
aws ec2 wait instance-running --profile "$PROFILE" --region "$REGION" \
  --instance-ids "$INSTANCE_ID"

PUBLIC_IP=$(aws ec2 describe-instances --profile "$PROFILE" --region "$REGION" \
  --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)

echo "  Public IP: $PUBLIC_IP"

echo "--- Waiting for SSM readiness (up to 120s) ---"
TIMEOUT=120
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT ]; do
  SSM_STATUS=$(aws ssm describe-instance-information --profile "$PROFILE" --region "$REGION" \
    --filters "Key=InstanceIds,Values=$INSTANCE_ID" \
    --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || echo "None")
  if [ "$SSM_STATUS" = "Online" ]; then
    echo "  SSM is online!"
    break
  fi
  sleep 10
  ELAPSED=$((ELAPSED + 10))
  echo "  Waiting for SSM... (${ELAPSED}s)"
done

if [ "$SSM_STATUS" != "Online" ]; then
  echo "ERROR: SSM not ready after ${TIMEOUT}s."
  exit 1
fi

run_ssm_command() {
  local cmd_b64
  cmd_b64=$(echo "$1" | base64)
  local cmd_id
  cmd_id=$(aws ssm send-command --profile "$PROFILE" --region "$REGION" \
    --instance-ids "$INSTANCE_ID" \
    --document-name "AWS-RunShellScript" \
    --parameters commands="[\"echo '$cmd_b64' | base64 -d | bash\"]" \
    --output text --query 'Command.CommandId')

  local wait_time="${2:-60}"
  sleep "$wait_time"

  local retries=0
  while [ $retries -lt 10 ]; do
    local result
    result=$(aws ssm get-command-invocation --profile "$PROFILE" --region "$REGION" \
      --command-id "$cmd_id" --instance-id "$INSTANCE_ID" --output json 2>/dev/null)
    local status
    status=$(echo "$result" | python3 -c "import sys,json; print(json.load(sys.stdin)['Status'])" 2>/dev/null || echo "Pending")
    if [ "$status" = "Success" ]; then
      echo "$result" | python3 -c "import sys,json; print(json.load(sys.stdin)['StandardOutputContent'])" 2>/dev/null
      return 0
    elif [ "$status" = "Failed" ]; then
      echo "$result" | python3 -c "import sys,json; print(json.load(sys.stdin)['StandardErrorContent'])" 2>/dev/null >&2
      return 1
    fi
    sleep 10
    retries=$((retries + 1))
  done
  echo "ERROR: SSM command timed out" >&2
  return 1
}

echo "--- Installing system dependencies on EC2 ---"
run_ssm_command '
sudo yum update -y
sudo yum install -y docker git gcc make python3 \
  cairo-devel pango-devel libjpeg-turbo-devel giflib-devel \
  mesa-libGL-devel libXi-devel
sudo systemctl start docker
sudo systemctl enable docker
sudo usermod -aG docker ec2-user
sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
sudo chmod +x /usr/local/bin/docker-compose
curl -fsSL https://rpm.nodesource.com/setup_20.x | sudo bash -
sudo yum install -y nodejs
echo "System deps installed"
' 90

echo "--- Setting up mindcraft-ce on EC2 ---"
run_ssm_command "
cd /home/ec2-user
git clone $MINDCRAFT_REPO mindcraft-ce
cd mindcraft-ce
git checkout $MINDCRAFT_COMMIT
echo 'mindcraft-ce cloned'
" 30

echo "--- Uploading source overrides and patches ---"
for src_file in src/models/bedrock.js src/agent/agent.js src/process/init_agent.js; do
  CONTENT_B64=$(base64 < "$REPO_ROOT/$src_file")
  run_ssm_command "echo '$CONTENT_B64' | base64 -d > /home/ec2-user/mindcraft-ce/$src_file" 5
done

MAIN_B64=$(base64 < "$REPO_ROOT/src/main.js")
run_ssm_command "echo '$MAIN_B64' | base64 -d > /home/ec2-user/mindcraft-ce/main.js" 5

for patch_file in "$REPO_ROOT"/patches/*.patch; do
  PATCH_NAME=$(basename "$patch_file")
  PATCH_B64=$(base64 < "$patch_file")
  run_ssm_command "mkdir -p /home/ec2-user/mindcraft-ce/patches && echo '$PATCH_B64' | base64 -d > /home/ec2-user/mindcraft-ce/patches/$PATCH_NAME" 5
done

echo "--- Installing Node.js dependencies on EC2 ---"
run_ssm_command '
cd /home/ec2-user/mindcraft-ce
npm install --ignore-scripts
npx patch-package
npm rebuild canvas 2>/dev/null || echo "WARN: canvas rebuild failed"
npm rebuild gl 2>/dev/null || echo "WARN: gl rebuild failed"
echo "{}" > keys.json
echo "Dependencies installed"
' 120

echo "--- Starting Minecraft server on EC2 ---"
COMPOSE_B64=$(base64 < "$REPO_ROOT/docker-compose.yml")
run_ssm_command "
echo '$COMPOSE_B64' | base64 -d > /home/ec2-user/docker-compose.yml
cd /home/ec2-user
docker compose up -d
echo 'Minecraft server starting'
" 15

echo "--- Waiting for Minecraft server readiness ---"
run_ssm_command '
TIMEOUT=120
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT ]; do
  if docker compose -f /home/ec2-user/docker-compose.yml logs 2>&1 | grep -q "Done"; then
    echo "Server ready"
    CONTAINER=$(docker compose -f /home/ec2-user/docker-compose.yml ps -q minecraft)
    docker exec $CONTAINER rcon-cli gamerule keepInventory true 2>/dev/null || true
    exit 0
  fi
  sleep 5
  ELAPSED=$((ELAPSED + 5))
done
echo "WARN: Server may not be ready yet"
' 120

echo "--- Deploying wake-idle script ---"
WAKE_B64=$(base64 < "$REPO_ROOT/scripts/wake-idle.cjs")
run_ssm_command "
echo '$WAKE_B64' | base64 -d > /home/ec2-user/wake-idle.cjs
cat > /etc/systemd/system/wake-idle.service <<'SVC'
[Unit]
Description=Wake idle Minecraft AI agents

[Service]
Type=oneshot
User=ec2-user
WorkingDirectory=/home/ec2-user/mindcraft-ce
ExecStart=/usr/bin/node /home/ec2-user/wake-idle.cjs
Environment=MINDSERVER_URL=http://localhost:8080
Environment=LOG_FILE=/home/ec2-user/mindcraft.log
Environment=PROFILES_DIR=/home/ec2-user/mindcraft-ce/profiles
SVC
cat > /etc/systemd/system/wake-idle.timer <<'TMR'
[Unit]
Description=Run wake-idle every 2 minutes

[Timer]
OnBootSec=120
OnUnitActiveSec=120

[Install]
WantedBy=timers.target
TMR
systemctl daemon-reload
systemctl enable --now wake-idle.timer
echo 'wake-idle timer deployed'
" 10

echo "--- Saving AWS config ---"
cat > "$REPO_ROOT/.aws-config.json" <<JSON
{
  "region": "$REGION",
  "profile": "$PROFILE",
  "instanceId": "$INSTANCE_ID",
  "securityGroupId": "$SG_ID",
  "publicIp": "$PUBLIC_IP",
  "iamRoleName": "$ROLE_NAME",
  "instanceProfileName": "$INSTANCE_PROFILE_NAME"
}
JSON

echo ""
echo "=== AWS Setup Complete ==="
echo ""
echo "  Instance ID: $INSTANCE_ID"
echo "  Public IP:   $PUBLIC_IP"
echo "  Region:      $REGION"
echo ""
echo "  Minecraft server: $PUBLIC_IP:25565"
echo "  MindServer UI:    http://$PUBLIC_IP:8080 (only from your IP)"
echo ""
echo "Next: run setup/agents.sh to configure your agents, then scripts/start.sh to launch."
echo ""
echo "WARNING: This EC2 instance costs ~\$0.17/hour (~\$120/month)."
echo "Run setup/aws-teardown.sh when done to avoid charges."
