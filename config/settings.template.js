const settings = {
    "minecraft_version": "1.21.4",
    "host": "__HOST__",
    "port": 25565,
    "auth": "offline",

    "mindserver_port": 8080,
    "auto_open_ui": false,

    "base_profile": "survival",
    "profiles": __PROFILES__,

    "load_memory": true,
    "init_message": "You just spawned in a new world with your fellow bots. Look around, introduce yourself, and start working together.",
    "only_chat_with": [],

    "speak": false,

    "chat_ingame": true,
    "language": "en",
    "render_bot_view": false,

    "allow_insecure_coding": false,
    "allow_vision": false,
    "blocked_actions": ["!checkBlueprint", "!checkBlueprintLevel", "!getBlueprint", "!getBlueprintLevel"],
    "code_timeout_mins": 5,
    "relevant_docs_count": 5,

    "max_messages": 15,
    "num_examples": 2,
    "max_commands": -1,
    "show_command_syntax": "full",
    "narrate_behavior": true,
    "chat_bot_messages": true,

    "block_place_delay": 50,

    "log_all_prompts": true,
}

export default settings;
