const { execSync, readdirSync, readFileSync } = (() => {
  const { execSync } = require("child_process");
  const { readdirSync, readFileSync } = require("fs");
  return { execSync, readdirSync, readFileSync };
})();
const { io } = require("socket.io-client");
const path = require("path");

const MINDSERVER_URL = process.env.MINDSERVER_URL || "http://localhost:8080";
const LOG_FILE = process.env.LOG_FILE || path.join(__dirname, "..", "mindcraft-ce", "mindcraft.log");
const PROFILES_DIR = process.env.PROFILES_DIR || path.join(__dirname, "..", "mindcraft-ce", "profiles");
const IDLE_THRESHOLD_LINES = 50;

const discoverAgents = () => {
  try {
    const files = readdirSync(PROFILES_DIR).filter((f) => f.endsWith(".json") && !f.startsWith("_"));
    return files.map((f) => {
      const profile = JSON.parse(readFileSync(path.join(PROFILES_DIR, f), "utf8"));
      return profile.name;
    });
  } catch {
    console.error("Could not read profiles from", PROFILES_DIR);
    process.exit(1);
  }
};

const findIdleAgents = (agentNames) => {
  try {
    const recentLog = execSync(`tail -${IDLE_THRESHOLD_LINES} "${LOG_FILE}"`).toString();
    return agentNames.filter((name) => !recentLog.includes(`${name} full response`));
  } catch {
    return agentNames;
  }
};

const wakeAgents = (idleAgents) => {
  const timestamp = new Date().toLocaleTimeString();

  if (idleAgents.length === 0) {
    console.log(`[${timestamp}] All agents active.`);
    process.exit(0);
  }

  console.log(`[${timestamp}] Idle agents: ${idleAgents.join(", ")}`);

  const socket = io(MINDSERVER_URL);

  socket.on("connect", () => {
    idleAgents.forEach((name) => {
      socket.emit("send-message", name, {
        message: `You have been idle. Look around, check what needs to be done, and take action. Use !nearbyBlocks to see your surroundings.`,
        from: "system",
      });
      console.log(`  Woke up ${name}`);
    });

    setTimeout(() => {
      socket.disconnect();
      process.exit(0);
    }, 2000);
  });

  socket.on("connect_error", (err) => {
    console.error(`Failed to connect to MindServer: ${err.message}`);
    process.exit(1);
  });
};

const agentNames = discoverAgents();
wakeAgents(findIdleAgents(agentNames));
