# Troubleshooting

## canvas/gl rebuild failed

Non-critical warning during `npm install`. The embedding system falls back to word-overlap matching, which works fine. You can safely ignore this.

## Agents not responding

1. Check your API key/credentials are correct
2. For Bedrock: verify model access is enabled in the AWS Bedrock Console (IAM permissions alone are not enough — you must explicitly request model access per region)
3. Check the agent log for errors: `./scripts/status.sh`
4. Try restarting: `./scripts/stop.sh && ./scripts/start.sh`

## "My brain disconnected" messages

This is normal behavior during API throttling. The agent's bedrock.js has retry logic with exponential backoff (up to 5 retries). These responses are automatically filtered from the agent's conversation history to prevent memory contamination.

## Bedrock 429 (rate limit) errors

AWS Bedrock throttles requests when you exceed your account's rate limit. The retry logic handles this automatically. If it's persistent:
- Use smaller/cheaper models (Haiku instead of Opus)
- Increase the agent's `cooldown` value (default 3000ms, try 5000-10000ms)
- Request a rate limit increase from AWS

## Agents keep dying

- The setup script enables `keepInventory true` so items are preserved on death
- For a gentler experience, change difficulty to `peaceful` or `easy`
- Disable hunting mode in agent profiles: `"modes": { "hunting": false }`

## High costs with Opus

Claude Opus 4.6 costs ~$75 per million output tokens. A single Opus agent can cost $10-20+/hour with active conversation. Recommendations:
- Use Opus for at most 1 "leader" agent
- Use Sonnet ($15/M output) or Haiku ($4/M output) for other agents
- Monitor costs with `./scripts/costs.sh`

## Can't connect to Minecraft server

**Local:**
- Check Docker is running: `docker ps`
- Check the server container: `docker compose logs minecraft`
- Wait 60-90 seconds after starting — PaperMC takes time to initialize

**AWS:**
- Check the instance is running: `aws ec2 describe-instances --instance-ids <id> --profile <profile>`
- Check security group allows port 25565 from your IP
- Verify with: `nc -zv <public_ip> 25565`

## npm install fails on EC2

Ensure native build dependencies are installed:
```bash
sudo yum install -y gcc make python3 cairo-devel pango-devel libjpeg-turbo-devel giflib-devel mesa-libGL-devel libXi-devel
```

Then rebuild:
```bash
npm install --ignore-scripts
npx patch-package
npm rebuild canvas
npm rebuild gl
```

## SSM commands timing out

- Check the instance is running and SSM agent is online
- Increase wait times in the setup script
- Check SSM connectivity: `aws ssm describe-instance-information --filters Key=InstanceIds,Values=<id>`

## Port 8080 not accessible

Port 8080 (MindServer UI) is restricted to your IP address in the AWS security group. For local deployment, it's accessible on localhost. If your IP changed since setup, update the security group rule in the AWS Console.

## Embedding not working

mindcraft-ce uses embeddings for retrieving relevant examples. If you see "word overlap" fallback messages, this is expected when the embedding model is not available. It works fine without dedicated embeddings — the system uses a simpler text matching approach.

## macOS-specific issues

- macOS ships with bash 3.2 which doesn't support associative arrays. The scripts use compatible syntax.
- Docker Desktop for Mac may need increased memory allocation (Settings → Resources → Memory → 6GB+)
