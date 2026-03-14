import * as Mindcraft from './src/mindcraft/mindcraft.js';
import settings from './settings.js';
import yargs from 'yargs';
import { hideBin } from 'yargs/helpers';
import { readFileSync } from 'fs';

const originalLog = console.log;
const originalError = console.error;
const originalWarn = console.warn;
const timestamp = () => new Date().toISOString().split('T')[1].slice(0, 8);
console.log = (...args) => originalLog(`[${timestamp()}]`, ...args);
console.error = (...args) => originalError(`[${timestamp()}]`, ...args);
console.warn = (...args) => originalWarn(`[${timestamp()}]`, ...args);

function parseArguments() {
    return yargs(hideBin(process.argv))
        .option('profiles', {
            type: 'array',
            describe: 'List of agent profile paths',
        })
        .option('task_path', {
            type: 'string',
            describe: 'Path to task file to execute'
        })
        .option('task_id', {
            type: 'string',
            describe: 'Task ID to execute'
        })
        .help()
        .alias('help', 'h')
        .parse();
}
const args = parseArguments();
if (args.profiles) {
    settings.profiles = args.profiles;
}
if (args.task_path) {
    let tasks = JSON.parse(readFileSync(args.task_path, 'utf8'));
    if (args.task_id) {
        settings.task = tasks[args.task_id];
        settings.task.task_id = args.task_id;
    }
    else {
        throw new Error('task_id is required when task_path is provided');
    }
}

// these environment variables override certain settings
if (process.env.MINECRAFT_PORT) {
    settings.port = process.env.MINECRAFT_PORT;
}
if (process.env.MINDSERVER_PORT) {
    settings.mindserver_port = process.env.MINDSERVER_PORT;
}
if (process.env.PROFILES && JSON.parse(process.env.PROFILES).length > 0) {
    settings.profiles = JSON.parse(process.env.PROFILES);
}
if (process.env.INSECURE_CODING) {
    settings.allow_insecure_coding = true;
}
if (process.env.BLOCKED_ACTIONS) {
    settings.blocked_actions = JSON.parse(process.env.BLOCKED_ACTIONS);
}
if (process.env.MAX_MESSAGES) {
    settings.max_messages = process.env.MAX_MESSAGES;
}
if (process.env.NUM_EXAMPLES) {
    settings.num_examples = process.env.NUM_EXAMPLES;
}
if (process.env.LOG_ALL) {
    settings.log_all_prompts = process.env.LOG_ALL;
}

const AGENT_SPAWN_DELAY_MS = 5000;

const delay = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

const spawnAgentsWithStagger = async () => {
    Mindcraft.init(false, settings.mindserver_port, settings.auto_open_ui);

    for (let i = 0; i < settings.profiles.length; i++) {
        const profile_json = JSON.parse(readFileSync(settings.profiles[i], 'utf8'));
        settings.profile = profile_json;
        console.log(`Spawning agent ${profile_json.name} (${i + 1}/${settings.profiles.length})...`);
        await Mindcraft.createAgent(settings);

        if (i < settings.profiles.length - 1) {
            console.log(`Waiting ${AGENT_SPAWN_DELAY_MS / 1000}s before next agent...`);
            await delay(AGENT_SPAWN_DELAY_MS);
        }
    }
    console.log('All agents spawned.');
};

spawnAgentsWithStagger();