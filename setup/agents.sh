#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

parse_args() {
  PROFILES_DIR="$REPO_ROOT/profiles"
  HOST="127.0.0.1"
  API_KEY=""
  PROVIDER=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --profiles-dir) PROFILES_DIR="$2"; shift 2 ;;
      --host) HOST="$2"; shift 2 ;;
      --api-key) API_KEY="$2"; shift 2 ;;
      --provider) PROVIDER="$2"; shift 2 ;;
      *) echo "Unknown option: $1"; exit 1 ;;
    esac
  done
}
parse_args "$@"

if [ ! -d "$PROFILES_DIR" ]; then
  echo "ERROR: Profiles directory not found: $PROFILES_DIR"
  exit 1
fi

PROFILE_FILES=$(find "$PROFILES_DIR" -name "*.json" -type f | sort)
PROFILE_COUNT=$(echo "$PROFILE_FILES" | grep -c . || echo 0)

if [ "$PROFILE_COUNT" -eq 0 ]; then
  echo "ERROR: No .json profile files found in $PROFILES_DIR"
  exit 1
fi

echo "=== Configuring Agents ==="
echo "  Found $PROFILE_COUNT profile(s)"

echo "--- Copying profiles to mindcraft-ce ---"
mkdir -p "$REPO_ROOT/mindcraft-ce/profiles"

PROFILE_PATHS=""
while IFS= read -r pfile; do
  BASENAME=$(basename "$pfile")
  cp "$pfile" "$REPO_ROOT/mindcraft-ce/profiles/$BASENAME"
  echo "  Copied: $BASENAME"

  if [ -n "$PROFILE_PATHS" ]; then
    PROFILE_PATHS="$PROFILE_PATHS, "
  fi
  PROFILE_PATHS="$PROFILE_PATHS\"./profiles/$BASENAME\""
done <<< "$PROFILE_FILES"

echo "--- Generating settings.js ---"
SETTINGS_TEMPLATE="$REPO_ROOT/config/settings.template.js"
SETTINGS_TARGET="$REPO_ROOT/mindcraft-ce/settings.js"

sed -e "s|__HOST__|$HOST|g" \
    -e "s|__PROFILES__|[$PROFILE_PATHS]|g" \
    "$SETTINGS_TEMPLATE" > "$SETTINGS_TARGET"

echo "  Generated: mindcraft-ce/settings.js"
echo "  Host: $HOST"
echo "  Profiles: [$PROFILE_PATHS]"

if [ -n "$API_KEY" ] && [ -n "$PROVIDER" ] && [ "$PROVIDER" != "bedrock" ]; then
  echo "--- Generating keys.json ---"
  KEYS_FILE="$REPO_ROOT/mindcraft-ce/keys.json"
  cp "$REPO_ROOT/config/keys.example.json" "$KEYS_FILE"

  KEY_FIELD=""
  case "$PROVIDER" in
    openai) KEY_FIELD="OPENAI_API_KEY" ;;
    anthropic) KEY_FIELD="ANTHROPIC_API_KEY" ;;
    gemini) KEY_FIELD="GEMINI_API_KEY" ;;
    mistral) KEY_FIELD="MISTRAL_API_KEY" ;;
    deepseek) KEY_FIELD="DEEPSEEK_API_KEY" ;;
    groq) KEY_FIELD="GROQCLOUD_API_KEY" ;;
    replicate) KEY_FIELD="REPLICATE_API_KEY" ;;
    openrouter) KEY_FIELD="OPENROUTER_API_KEY" ;;
    *) echo "WARN: Unknown provider '$PROVIDER', skipping keys.json" ;;
  esac

  if [ -n "$KEY_FIELD" ]; then
    python3 -c "
import json
with open('$KEYS_FILE') as f: keys = json.load(f)
keys['$KEY_FIELD'] = '$API_KEY'
with open('$KEYS_FILE', 'w') as f: json.dump(keys, f, indent=4)
"
    echo "  Set $KEY_FIELD in keys.json"
  fi
fi

echo ""
echo "=== Agents configured! Run scripts/start.sh to launch. ==="
