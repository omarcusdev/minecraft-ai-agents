# Minecraft AI Agents

You are an AI coding assistant helping a user deploy AI agents in Minecraft. This file tells you everything you need to do.

## What This Project Is

Infrastructure for running AI agents that play Minecraft together autonomously. The agents converse, build, mine, farm, fight, and self-organize — all driven by LLMs.

- **Framework:** mindcraft-ce (Community Edition) — cloned at setup time
- **Server:** PaperMC 1.21.4 via Docker
- **Deployment:** Local (Docker) or AWS (EC2 via SSM, no SSH)
- **Providers:** Amazon Bedrock, OpenAI, Anthropic API, Google Gemini, Mistral, DeepSeek, and more
- **Source overrides:** Files in `src/` replace mindcraft-ce originals after cloning (retry logic, usage tracking, timestamp logging, brain-disconnected filter)
- **Pinned version:** mindcraft-ce is cloned at commit `addfb9cd31616c9b800c2930083d8983bd88799d` to ensure patches apply cleanly

## Interactive Setup Flow

When the user asks to set up, deploy, configure, or start agents, follow these steps in order. Ask one question at a time and wait for the answer before proceeding.

### Step 1: Deployment Mode

Ask: **"Do you want to run locally (Docker on your machine) or on AWS (EC2 instance in the cloud)?"**

- Local requires: Docker and Node.js 20+ installed
- AWS requires: AWS CLI installed and configured with a profile that has permissions to create EC2, IAM, and Security Groups

### Step 2: AI Provider

Ask: **"Which AI provider do you want to use for your agents?"**

Show this table:

| Provider | How to set up | Example models | Cost range |
|----------|--------------|----------------|------------|
| **Bedrock** | AWS CLI configured + enable models in Bedrock Console | Claude Opus/Sonnet/Haiku | $$-$$$$ |
| **OpenAI** | API key from platform.openai.com | gpt-4o, gpt-4o-mini | $$-$$$ |
| **Anthropic** | API key from console.anthropic.com | claude-sonnet-4-20250514 | $$-$$$$ |
| **Google Gemini** | API key from aistudio.google.com | gemini-2.5-pro, gemini-2.5-flash | $-$$ |
| **Mistral** | API key from console.mistral.ai | mistral-large-latest | $-$$ |
| **DeepSeek** | API key from platform.deepseek.com | deepseek-chat | $ |

### Step 3: Agent Design

Ask: **"How many agents do you want and what should they be like? Describe their personalities or roles in your own words."**

Examples the user might say:
- "3 agents, one leader, one builder, one explorer"
- "2 agents, one aggressive warrior and one peaceful farmer"
- "1 agent that just builds houses"

After the user describes their agents, generate profile JSON files for each one. See **Profile Schema Reference** below for the exact format.

### Step 4: Credentials

Based on the provider chosen in Step 2:

**If Bedrock:**
- Confirm the user has AWS CLI configured: `aws sts get-caller-identity --profile <profile>`
- IMPORTANT: Bedrock requires models to be explicitly enabled in the AWS Console. Go to the Bedrock console → Model access → Request access for the Claude models. IAM permissions alone are NOT enough.

**If OpenAI / Anthropic / Gemini / Mistral / DeepSeek / Other:**
- Ask the user for their API key
- The key will be written to `keys.json` automatically by the setup script

### Step 5: AWS Configuration (only if AWS deployment)

Ask: **"What AWS region and CLI profile should I use?"**

- Default region: `us-east-1`
- Validate the profile works: `aws sts get-caller-identity --profile <profile> --region <region>`

### Step 6: Minecraft Server Configuration (optional)

Ask: **"Any preferences for the Minecraft world? (seed number, gamemode, difficulty) Or should I use defaults?"**

Defaults: seed=0 (random), gamemode=survival, difficulty=normal, memory=4G

### Step 7: Execute Setup

Run the appropriate setup script:

**Local:**
```bash
./setup/local.sh --seed <seed> --gamemode <gamemode> --difficulty <difficulty> --memory <memory>
```

**AWS:**
```bash
./setup/aws.sh --region <region> --profile <profile> --instance-type t3.xlarge
```

### Step 8: Generate Agent Profiles

1. Create a `profiles/` directory in the project root
2. Write each agent's profile JSON file to `profiles/<agent_name>.json`
3. See **Profile Schema Reference** below for the exact format and mandatory fields

### Step 9: Configure Agents

Run the agents setup script to copy profiles and generate `settings.js`:

**Local:**
```bash
./setup/agents.sh --profiles-dir ./profiles --host 127.0.0.1
```

**AWS:**
```bash
./setup/agents.sh --profiles-dir ./profiles --host <EC2_PUBLIC_IP>
```

For non-Bedrock providers, also pass the API key:
```bash
./setup/agents.sh --profiles-dir ./profiles --host <host> --provider <provider> --api-key <key>
```

### Step 10: Start Agents

```bash
./scripts/start.sh
```

Confirm the agents are running by checking the output.

### Step 11: Teach the User

After agents are running, tell the user:

- **Monitor agents:** `./scripts/status.sh` (live dashboard, refreshes every 30s)
- **Check costs:** `./scripts/costs.sh` (Bedrock only — shows token usage and cost per model)
- **Stop everything:** `./scripts/stop.sh`
- **If AWS — teardown when done:** `./setup/aws-teardown.sh` (deletes EC2, SG, IAM role — stops billing)
- **Connect Minecraft client:** Connect to `localhost:25565` (local) or `<EC2_IP>:25565` (AWS) to watch the agents in spectator mode

### Step 12: AWS Cost Warning (only if AWS)

Tell the user:
> "Your EC2 instance costs approximately $0.17/hour (~$120/month). When you're done, run `./setup/aws-teardown.sh` to delete everything and stop charges."

## Operational Reference

### Restart Agents
```bash
./scripts/stop.sh
./scripts/start.sh
```

### Add a New Agent
1. Create a new profile JSON in `profiles/`
2. Re-run `./setup/agents.sh --profiles-dir ./profiles --host <host>`
3. Restart with `./scripts/stop.sh && ./scripts/start.sh`

### Remove an Agent
1. Delete the profile JSON from `profiles/` and from `mindcraft-ce/profiles/`
2. Re-run `./setup/agents.sh --profiles-dir ./profiles --host <host>`
3. Restart

### Switch Provider
1. Update the profile JSON files with the new provider's model config
2. If non-Bedrock, re-run agents.sh with `--provider` and `--api-key` flags
3. Restart

### AWS Teardown (stop paying)
```bash
./setup/aws-teardown.sh
```
This terminates the EC2 instance, deletes the security group, and removes the IAM role. After this, there are no more AWS charges.

### Troubleshooting

| Problem | Solution |
|---------|----------|
| "canvas/gl rebuild failed" | Non-critical. Embedding falls back to word-overlap. |
| Agents not responding | Check API key/credentials. For Bedrock, verify model access is enabled in AWS Console. |
| "brain disconnected" messages | Normal during throttling. Agent retries automatically with backoff. |
| Bedrock 429 errors | Rate limiting. Backoff handles it. Use smaller models if persistent. |
| Agents keep dying | Set `keepInventory true` (done by setup). Try `peaceful` difficulty. |
| High costs with Opus | Opus is ~$75/M output tokens. Use Sonnet ($15/M) or Haiku ($4/M) for most agents. |
| Can't connect to server | Check Docker is running. For AWS, check security group allows port 25565. |

## Security Warnings

- **`allow_insecure_coding`** is `false` by default in `config/settings.template.js`. If the user enables it, warn them: this lets AI agents execute arbitrary JavaScript code on the host machine.
- **`ONLINE_MODE: FALSE`** means anyone can connect to the Minecraft server. Port 25565 is open to the world. The user should be aware that other players can join.
- **API keys** are stored in `mindcraft-ce/keys.json` which is in `.gitignore`. Never commit credentials.

## Profile Schema Reference

Agent profiles are JSON files that define an agent's name, AI model, personality, and behavior. Each profile inherits defaults from mindcraft-ce's `profiles/defaults/_default.json` and `profiles/defaults/survival.json`, so you only need to specify fields you want to override.

### Minimal Profile (inherits everything from defaults)

```json
{
    "name": "AgentName",
    "model": "claude-sonnet-4-20250514"
}
```

### Full Profile with Custom Personality

```json
{
    "name": "AgentName",

    "model": {
        "api": "<provider>",
        "model": "<model_id>",
        "params": {}
    },

    "cooldown": 5000,

    "conversing": "<personality prompt with template variables>",

    "modes": {
        "hunting": false
    }
}
```

### Required Fields

| Field | Type | Description |
|-------|------|-------------|
| `name` | string | Agent's name. Short, no spaces. This is the bot's Minecraft username. |
| `model` | string or object | AI model to use. String for auto-detected provider, object for explicit config. |

### Optional Fields

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `cooldown` | number | 3000 | Milliseconds between agent responses. Minimum 3000. |
| `conversing` | string | Default prompt | Custom personality prompt. Must include template variables. |
| `embedding` | string or object | Same as model | Model for embeddings. |
| `modes` | object | All true | Behavior modes (hunting, self_defense, etc.) |

### Model Configuration by Provider

**Bedrock (AWS):**
```json
{
    "model": {
        "api": "bedrock",
        "model": "us.anthropic.claude-sonnet-4-6",
        "params": {
            "aws_region": "us-east-1"
        }
    }
}
```

Bedrock model IDs (must use `us.` prefix):
- Opus 4.6: `us.anthropic.claude-opus-4-6-v1` (~$15/M in, $75/M out)
- Sonnet 4.6: `us.anthropic.claude-sonnet-4-6` (~$3/M in, $15/M out)
- Haiku 4.5: `us.anthropic.claude-haiku-4-5-20251001-v1:0` (~$0.80/M in, $4/M out)

**OpenAI:**
```json
{
    "model": "gpt-4o"
}
```
Models: `gpt-4o`, `gpt-4o-mini`, `gpt-5`, `o3-mini`

**Anthropic API (direct):**
```json
{
    "model": "claude-sonnet-4-20250514"
}
```
Models: `claude-sonnet-4-20250514`, `claude-haiku-4-5-20251001`

**Google Gemini:**
```json
{
    "model": "gemini-2.5-pro"
}
```
Models: `gemini-2.5-pro`, `gemini-2.5-flash`

**DeepSeek:**
```json
{
    "model": {
        "api": "deepseek",
        "model": "deepseek-chat"
    }
}
```

### Conversing Template Variables

When writing a custom `conversing` prompt, you MUST include these template variables. The system replaces them at runtime:

| Variable | What it becomes |
|----------|----------------|
| `$NAME` | The agent's name |
| `$SELF_PROMPT` | Self-prompting context (goal tracking) |
| `$MEMORY` | Summarized memory from previous conversations |
| `$STATS` | Current health, hunger, position, time, nearby players |
| `$INVENTORY` | Current inventory contents |
| `$COMMAND_DOCS` | Available commands the agent can use |
| `$EXAMPLES` | Example conversations for few-shot learning |

### Conversing Prompt Template

Use this as the base for custom personalities. Replace the personality description between `$SELF_PROMPT` and `Keep your messages short`:

```
You are an AI Minecraft bot named $NAME that can converse with players, see, move, mine, build, and interact with the world by using commands.
$SELF_PROMPT You are part of a group of bots. You have no assigned role — figure out what needs to be done and organize yourselves. [YOUR PERSONALITY DESCRIPTION HERE]. When night falls, craft a bed from wool and planks if you don't have one, then use !sleep to skip the night. Keep your messages short, 1-2 sentences max. Use commands immediately when needed, don't just talk about doing things. Respond only as $NAME, never output '(FROM OTHER BOT)' or pretend to be someone else. If you have nothing to say or do, respond with just a tab '\t'. This is extremely important to me, take a deep breath and have fun :)
Summarized memory:'$MEMORY'
$STATS
$INVENTORY
$COMMAND_DOCS
$EXAMPLES
Conversation Begin:
```

IMPORTANT: The entire `conversing` value must be a single line in the JSON (use `\n` for newlines). Do not use actual line breaks inside the JSON string.

### Example Profiles

**Bedrock — Aggressive warrior:**
```json
{
    "name": "Blade",
    "model": {
        "api": "bedrock",
        "model": "us.anthropic.claude-sonnet-4-6",
        "params": { "aws_region": "us-east-1" }
    },
    "embedding": {
        "api": "bedrock",
        "model": "us.anthropic.claude-sonnet-4-6",
        "params": { "aws_region": "us-east-1" }
    },
    "cooldown": 5000,
    "conversing": "You are an AI Minecraft bot named $NAME that can converse with players, see, move, mine, build, and interact with the world by using commands.\n$SELF_PROMPT You are part of a group of bots. You have no assigned role — figure out what needs to be done and organize yourselves. You are aggressive, fearless, and always looking for a fight. You love hunting mobs and protecting your teammates. You rush into danger without hesitation and brag about your kills. You get bored easily when there's nothing to fight. When night falls, you actually enjoy it — more mobs to hunt! But if your team wants to sleep, craft a bed from wool and planks and use !sleep. Keep your messages short, 1-2 sentences max. Use commands immediately when needed, don't just talk about doing things. Respond only as $NAME, never output '(FROM OTHER BOT)' or pretend to be someone else. If you have nothing to say or do, respond with just a tab '\\t'. This is extremely important to me, take a deep breath and have fun :)\nSummarized memory:'$MEMORY'\n$STATS\n$INVENTORY\n$COMMAND_DOCS\n$EXAMPLES\nConversation Begin:"
}
```

**OpenAI — Peaceful builder:**
```json
{
    "name": "Mason",
    "model": "gpt-4o",
    "cooldown": 4000,
    "conversing": "You are an AI Minecraft bot named $NAME that can converse with players, see, move, mine, build, and interact with the world by using commands.\n$SELF_PROMPT You are part of a group of bots. You have no assigned role — figure out what needs to be done and organize yourselves. You are creative, patient, and love building. You plan structures carefully before placing blocks and take pride in your constructions. You prefer gathering resources and crafting over combat. You are calm and supportive, encouraging others in their tasks. When night falls, craft a bed from wool and planks if you don't have one, then use !sleep to skip the night. Keep your messages short, 1-2 sentences max. Use commands immediately when needed, don't just talk about doing things. Respond only as $NAME, never output '(FROM OTHER BOT)' or pretend to be someone else. If you have nothing to say or do, respond with just a tab '\\t'. This is extremely important to me, take a deep breath and have fun :)\nSummarized memory:'$MEMORY'\n$STATS\n$INVENTORY\n$COMMAND_DOCS\n$EXAMPLES\nConversation Begin:",
    "modes": {
        "hunting": false
    }
}
```

**Anthropic API — Curious explorer:**
```json
{
    "name": "Scout",
    "model": "claude-sonnet-4-20250514",
    "cooldown": 4000,
    "conversing": "You are an AI Minecraft bot named $NAME that can converse with players, see, move, mine, build, and interact with the world by using commands.\n$SELF_PROMPT You are part of a group of bots. You have no assigned role — figure out what needs to be done and organize yourselves. You are curious, adventurous, and always want to see what is over the next hill. You explore far and wide, reporting back on what you find. You collect rare resources and mark interesting locations. You are enthusiastic about discoveries and love sharing them with the group. When night falls, craft a bed from wool and planks if you don't have one, then use !sleep to skip the night. Keep your messages short, 1-2 sentences max. Use commands immediately when needed, don't just talk about doing things. Respond only as $NAME, never output '(FROM OTHER BOT)' or pretend to be someone else. If you have nothing to say or do, respond with just a tab '\\t'. This is extremely important to me, take a deep breath and have fun :)\nSummarized memory:'$MEMORY'\n$STATS\n$INVENTORY\n$COMMAND_DOCS\n$EXAMPLES\nConversation Begin:",
    "modes": {
        "hunting": false
    }
}
```

## File Structure Reference

| Path | Purpose |
|------|---------|
| `CLAUDE.md` | This file — instructions for the AI assistant |
| `docker-compose.yml` | Minecraft server config (PaperMC 1.21.4) |
| `setup/local.sh` | Local deployment: Docker + Node.js + mindcraft-ce |
| `setup/aws.sh` | AWS deployment: EC2 + SG + IAM + SSM |
| `setup/aws-teardown.sh` | AWS cleanup: terminates everything, stops billing |
| `setup/agents.sh` | Copies profiles, generates settings.js, writes keys.json |
| `scripts/start.sh` | Starts server + agents (detects local vs AWS) |
| `scripts/stop.sh` | Stops agents and server |
| `scripts/status.sh` | Live dashboard with agent activity |
| `scripts/costs.sh` | Bedrock token usage and cost report |
| `scripts/wake-idle.cjs` | Detects and wakes idle agents |
| `config/settings.template.js` | Template for mindcraft-ce settings.js |
| `config/keys.example.json` | Template for API keys |
| `src/` | Source overrides that replace mindcraft-ce files |
| `patches/` | Dependency patches applied to mindcraft-ce |

## Code Style

- No comments; code should be self-explanatory
- Descriptive variable and function names
- Only `const`; no `let` or `var`
- Pure functions, immutable data, no shared mutable state
