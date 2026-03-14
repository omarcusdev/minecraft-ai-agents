#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MINDCRAFT_REPO="https://github.com/mindcraft-ce/mindcraft-ce.git"
MINDCRAFT_COMMIT="addfb9cd31616c9b800c2930083d8983bd88799d"

parse_args() {
  SEED="0"; GAMEMODE="survival"; DIFFICULTY="normal"; MEMORY="4G"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --seed) SEED="$2"; shift 2 ;;
      --gamemode) GAMEMODE="$2"; shift 2 ;;
      --difficulty) DIFFICULTY="$2"; shift 2 ;;
      --memory) MEMORY="$2"; shift 2 ;;
      *) echo "Unknown option: $1"; exit 1 ;;
    esac
  done
}
parse_args "$@"

echo "=== Minecraft AI Agents — Local Setup ==="
echo ""

if ! command -v docker &>/dev/null; then
  echo "ERROR: Docker is not installed."
  echo "Install Docker Desktop: https://www.docker.com/products/docker-desktop/"
  exit 1
fi

if ! command -v node &>/dev/null; then
  echo "ERROR: Node.js is not installed."
  echo "Install Node.js 20+: https://nodejs.org/"
  exit 1
fi

NODE_MAJOR=$(node -v | sed 's/v//' | cut -d. -f1)
if [ "$NODE_MAJOR" -lt 20 ]; then
  echo "ERROR: Node.js 20+ required. Found: $(node -v)"
  exit 1
fi

echo "--- Cloning mindcraft-ce (pinned commit) ---"
if [ -d "$REPO_ROOT/mindcraft-ce" ]; then
  echo "mindcraft-ce already exists, skipping clone."
else
  git clone "$MINDCRAFT_REPO" "$REPO_ROOT/mindcraft-ce"
  cd "$REPO_ROOT/mindcraft-ce"
  git checkout "$MINDCRAFT_COMMIT"
  cd "$REPO_ROOT"
fi

echo "--- Applying source overrides ---"
cp "$REPO_ROOT/src/models/bedrock.js" "$REPO_ROOT/mindcraft-ce/src/models/bedrock.js"
cp "$REPO_ROOT/src/agent/agent.js" "$REPO_ROOT/mindcraft-ce/src/agent/agent.js"
cp "$REPO_ROOT/src/process/init_agent.js" "$REPO_ROOT/mindcraft-ce/src/process/init_agent.js"
cp "$REPO_ROOT/src/main.js" "$REPO_ROOT/mindcraft-ce/main.js"

echo "--- Applying patches ---"
cp -r "$REPO_ROOT/patches" "$REPO_ROOT/mindcraft-ce/patches"

echo "--- Installing dependencies ---"
cd "$REPO_ROOT/mindcraft-ce"
npm install --ignore-scripts
npx patch-package
npm rebuild canvas 2>/dev/null || echo "WARN: canvas rebuild failed (non-critical)"
npm rebuild gl 2>/dev/null || echo "WARN: gl rebuild failed (non-critical)"
cd "$REPO_ROOT"

echo "--- Generating docker-compose.yml ---"
cat > "$REPO_ROOT/docker-compose.yml" <<YAML
services:
  minecraft:
    image: itzg/minecraft-server
    ports:
      - "25565:25565"
    environment:
      EULA: "TRUE"
      TYPE: "PAPER"
      VERSION: "1.21.4"
      ONLINE_MODE: "FALSE"
      SEED: "$SEED"
      DIFFICULTY: "$DIFFICULTY"
      MODE: "$GAMEMODE"
      MAX_PLAYERS: "10"
      VIEW_DISTANCE: "10"
      SPAWN_PROTECTION: "0"
      ALLOW_FLIGHT: "TRUE"
      MEMORY: "$MEMORY"
    volumes:
      - ./server-data:/data
    restart: unless-stopped
YAML

echo "--- Starting Minecraft server ---"
docker compose -f "$REPO_ROOT/docker-compose.yml" up -d

echo "--- Waiting for server to be ready (up to 120s) ---"
TIMEOUT=120
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT ]; do
  if docker compose -f "$REPO_ROOT/docker-compose.yml" logs 2>&1 | grep -q "Done"; then
    echo "Server is ready!"
    break
  fi
  sleep 5
  ELAPSED=$((ELAPSED + 5))
  echo "  Waiting... (${ELAPSED}s)"
done

if [ $ELAPSED -ge $TIMEOUT ]; then
  echo "WARN: Server may not be fully ready yet. Check: docker compose logs"
fi

echo "--- Setting keepInventory ---"
CONTAINER=$(docker compose -f "$REPO_ROOT/docker-compose.yml" ps -q minecraft)
docker exec "$CONTAINER" rcon-cli gamerule keepInventory true 2>/dev/null || echo "WARN: Could not set gamerule (server may still be starting)"

echo ""
echo "=== Local setup complete! ==="
echo ""
echo "Next: run setup/agents.sh to configure your agents, then scripts/start.sh to launch."
