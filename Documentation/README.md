# Ice Skating — Technical Documentation

> **Public edition.** This documentation describes the complete private project. These parts of it are not in this repository: graphics, audio and font files, the scripts that generate them (`srcs/tools/audio/` and most of `srcs/tools/art/`), export presets, some development tools, chapter 11 (sound design) and the deployment material.

Documentation of the project **as it currently is** (last updated 2026-12-26, branch `dev/improvements`).
Read it before making changes: it describes how the code works today, not how it should work.
Keep it up to date when the code changes.


## What it is

Ice Skating is a 2D grid puzzle game (Godot 4.5, GDScript). The player slides on ice until something
stops them and must reach the exit. Maps are generated procedurally and the generator checks that they
are solvable. There are four modes:

| Mode | Network | Notes |
|---|---|---|
| **Training** | Offline | Local generation, easy/medium/hard, no login |
| **Play with a friend** | EOS P2P (no VPS) | Co-op, no login: the host's game runs the room, the friend joins with a 6-character code. Not on Web |
| **Career** | Online (solo or duo co-op) | Server-authoritative, "levels completed" leaderboard |
| **Ranked** | Online (solo) | Difficulty 4–5, 1 bonus life per level, "best streak" leaderboard |

The private project is split into **two repositories**, here in one:

- `IceSkating/`: Godot project (client **and** dedicated server, same code)
- `IceSkatingDedicatedServer/`: Docker infrastructure (headless Godot server, one Node.js API, PostgreSQL 17),
  live at `https://iceskating.luigipennisi.dev`; here in `backend/`


## Index

| # | Document | Content |
|---|---|---|
| 1 | [Architecture](01_Architecture.md) | Overview, components, main flows |
| 2 | [Project structure](02_Project_Structure.md) | Folders, autoloads, scenes, scripts, classes |
| 3 | [Gameplay, tiles and map format](03_Gameplay_Tiles_Maps.md) | Mechanics, tiles, `.map` format, tileset |
| 4 | [Procedural generation](04_Map_Generation.md) | Generation algorithm and pathfinding |
| 5 | [Multiplayer and networking](05_Multiplayer_Networking.md) | RPC protocol, rooms, authority, prediction |
| 6 | [Backend](06_Backend.md) | Docker, API (public and internal listeners), accounts, DB schema |
| 7 | [Support systems](07_Support_Systems.md) | Debug, audio, localization, saves, UI |
| 8 | [Build and deploy](08_Build_Deploy.md) | Export presets, server startup, configuration |
| 9 | [Known issues and tech debt](09_Known_Issues.md) | Bugs found, risks, things to improve |
| 10 | [Art style](10_Art_Style.md) | 2.5D look, day/night palettes, tiles, shaders, particles, how to regenerate |


## Quick glossary

- **Peer ID**: network ID assigned by Godot to the WebSocket connection (the server is always `1`).
- **User ID / player ID**: user ID in the `users` DB table.
- **Access / refresh token**: 15-minute JWT sent to the game server / long-lived rotating token saved for auto-login.
- **Room**: a match instance on the server (`Room` class), with a 6-character code.
- **Strike / win strike**: number of levels won in a row in Ranked (stored as `best_score`).
- **min_moves**: minimum number of *direction changes* needed to solve a map.
