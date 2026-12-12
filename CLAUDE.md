# Workspace rules
- Write and edit all scripts as `.luau` files under `src/server`, `src/client`, or `src/shared`.
- File suffixes: `.server.luau` = Script, `.client.luau` = LocalScript, `.luau` = ModuleScript.
- Never create or edit scripts via Roblox Studio MCP; Rojo owns code.
- Use Roblox Studio MCP only to inspect instances, tweak non-script properties, run playtests, and read Output.
- Keep `Workspace` builds, UI, and rigs intact unless asked to modify them.

# Architecture & workflow
- One entry point per side: `src/server/Boot.server.luau` and `src/client/Boot.client.luau` initialise modules in order.
- Start every new module with `--!strict`.
- Put tuning tables in `src/shared/Config/` and remote definitions/validation in `src/shared/Net.luau`.
- Server owns currency, inventory, cooldowns, hits, and purchases; rate-limit remotes and never trust client amounts.
- Use `CollectionService` tags and instance attributes instead of deep path lookups or `ValueBase` trees.
- Return a cleanup function for per-player, per-round, and per-entity connections, tasks, and instances.
- Split modules around 300–400 lines by responsibility.
- Keep `Workspace` builds and `StarterGui` layouts in Studio; bind behaviour in `src/client/`.