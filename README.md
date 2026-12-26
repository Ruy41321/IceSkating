# Ice Skating

**A sliding-ice puzzle game with procedurally generated levels, online co-op and ranked play. Made with Godot 4.5, with a
Node.js and PostgreSQL backend.**

You climb out of an ice cave one floor at a time. On ice you slide until something stops you, so every move has to be
planned: walls and snow stop you, cracked ice breaks behind you, conveyors push you, holes end the run.

[![A co-op match of "Play with a friend": two players stop against each other on the ice until one of them reaches the exit](extra/gameplay.gif)](https://youtu.be/lFYpxGR_o3Y)

*"Play with a friend": two copies of the game in the same match. The players use each other as walls: together they need 11
moves, a player alone at least 15. Click it for the [video with sound](https://youtu.be/lFYpxGR_o3Y): two levels, by day and by night.*

## Play it

Ice Skating runs on **Windows, Linux, Android and the web**.

| | |
|---|---|
| **Windows, Linux and Android** | With the [Spaghetti Launcher](https://www.luigipennisi.dev/launcher), which installs the game and keeps it updated |
| **Browser** | On [itch.io](https://spaghettistudioroma.itch.io/ice-skating), nothing to install |

## Screenshots

| | |
|---|---|
| ![A small level, day theme](extra/screenshots/level_day.jpg) | ![A larger level, night theme](extra/screenshots/level_night.jpg) |
| ![The lobby, with a playable tutorial rink](extra/screenshots/lobby.jpg) | ![Hosting a room for a friend](extra/screenshots/friends.jpg) |
| ![Ranked leaderboard, invented players](extra/screenshots/leaderboard.jpg) | ![End of a Ranked level](extra/screenshots/win.jpg) |

*Everything here is the real game, captured by the tools in `srcs/tools/art/`. The names in the leaderboard are invented; the
matches are played by scripts that follow a computed solution.*

> **This is a portfolio repository.** The public version contains the code, tests and documentation, but **not the
> graphics, music, sounds, logos and font**, so the game cannot be opened and run from it as is.
> The source is visible, not open: see [License](#license).

**Status:** complete and entering a playtest. It was born as a project of the
SpaghettiStudio-42Roma gaming club.

## Game modes

| Mode | Players | How it works |
|---|---|---|
| **Quick play** | 1 | Offline. Levels are generated on the device; the next one is prepared while you play |
| **Play with a friend** | 2 | Co-op with a 6-character room code, no account. Peer to peer: one player's game hosts the room |
| **Career** | 1 or 2 | Online, with an account. Difficulty grows with the levels completed; quick join or private rooms |
| **Ranked** | 1 | Online. The hardest levels, one bonus life per level, leaderboard of the best winning streak |

It is played with keyboard, gamepad or touch, in six languages, with day and night themes, four characters and a
high-contrast option. "Play with a friend" is not available in the browser.

## Engineering highlights

**Levels that are proven solvable.** The generator builds random candidates and keeps one only if a search finds a path
to the exit within the range of its difficulty. The search is a 0-1 BFS over position, direction and broken ice that
simulates real slides, and gives each level its `min_moves`: the fewest *changes of direction* needed. The value is exact
on levels without fragile ice; with it, it can be overestimated, a trade-off documented in the known issues.
→ [`map_gen/`](srcs/scene/levels/levelOffline/map_gen), [chapter 4](Documentation/04_Map_Generation.md)

![A small example: a candidate map, the search with the cost of every cell, and the path found](extra/diagrams/generation.svg)

**Authoritative rooms without a scene.** The dedicated server is the same Godot project running headless, but it never
loads a level: a match is a grid of characters plus a few dictionaries, and slides are computed on it. One process hosts
many rooms, and clients send only a direction, never a position.
→ [`server_manager.gd`](srcs/global_script/server_manager.gd), [`room.gd`](srcs/global_script/utils/room.gd)

![The client draws the level, the server keeps it as a grid of characters](extra/diagrams/rooms.svg)

**Client prediction.** The client computes the whole slide and starts moving at once; the server simulates the same move
and sends the final position. The delicate case is co-op: a player stopped against the partner starts again if the
partner moves away in time.
→ [`player_online.gd`](srcs/scene/player/playerOnline/player_online.gd), [chapter 5](Documentation/05_Multiplayer_Networking.md)

![Timeline of a move: the client starts at once, the server confirms the final position](extra/diagrams/prediction.svg)

**Peer-to-peer co-op on Epic Online Services.** The host's game runs the same room logic as the dedicated server, so the
rules of a match have a single server-side implementation. EOS provides anonymous login, lobbies for the room codes, NAT
traversal and relays. If the connection drops, the match waits up to 120 seconds and the friend finds it as it was.
→ [`friends_session.gd`](srcs/global_script/friends_session.gd), [`p2p/`](srcs/global_script/p2p)

![The same room logic on the dedicated server and inside the host's game, and what happens when the connection drops](extra/diagrams/friends.svg)

**Accounts built with care.** Email verification, Argon2id, 15-minute access tokens, rotating refresh tokens with reuse
detection, single-use email links stored only as hashes, rate limits, answers that do not reveal which accounts exist
(registration is the deliberate exception), and account deletion. The game server uses a separate internal listener,
never published and protected by a shared secret.
→ [`backend/`](backend/README.md), [chapter 6](Documentation/06_Backend.md)

![Refresh tokens work once: reusing an old one revokes the whole session](extra/diagrams/tokens.svg)

**Tests that run the real thing.** Headless unit tests cover path finding (checked against an independent reference),
match rules, interface and settings with real input events. Integration tests start several processes: server and
clients, host and friend, reconnection, real EOS. The API has its own end-to-end tests, emails included.
→ [`srcs/tests/`](srcs/tests), [`backend/api/test/`](backend/api/test)

![What runs in the unit, integration and API tests](extra/diagrams/tests.svg)

**Graphics and sound from code.** Tiles are painted by scripts, characters are 3D models built in code and rendered to
sprites, music is written and synthesized in Python, and effects are processed from CC0 recordings. The generators are
not published, except [`cave_painter.gd`](srcs/tools/art/cave_painter.gd), kept as an example.

![How tiles, characters, music and effects go from code to the game](extra/diagrams/generated.svg)

## Architecture

```mermaid
flowchart LR
    C["Game client<br/>Godot"] -- "HTTPS: accounts, leaderboards" --> A["API<br/>Node.js, Express"]
    C -- "WebSocket: rooms, moves" --> G["Game server<br/>headless Godot, same project"]
    G -- "internal listener + secret" --> A
    A --> D[("PostgreSQL")]
    C <-. "EOS peer to peer: friends mode, no server" .-> F["Friend's client"]
```

| Area | Technology |
|---|---|
| Game and dedicated server | Godot 4.5, GDScript, Compatibility renderer, canvas-item shaders |
| Networking | WebSocket with Godot RPCs; Epic Online Services through the EOSG extension |
| API | Node.js 22, Express 5, PostgreSQL 17, versioned SQL migrations |
| Infrastructure | Docker Compose on a Linux server, behind a TLS reverse proxy |

## Where to look

| Folder | Content |
|---|---|
| [`srcs/`](srcs) | The Godot project: autoloads in `global_script/`, scenes in `scene/`, shaders in `art/shader/`, `tests/` |
| [`backend/`](backend/README.md) | API, database migrations, API tests and containers. In the private development it is a separate repository |
| [`Documentation/`](Documentation/README.md) | How everything works, chapter by chapter, with the known issues |

## Credits

- **Luigi Pennisi** ([GitHub](https://github.com/Ruy41321)): concept, game design, programming, multiplayer architecture and map
  generation.
- **Claude** (Anthropic's AI), used as a tool for improvements to the game and the backend, tests, documentation, and the
  code that makes the graphics, music and sounds.
- **Gemini** (Google's AI): source pictures of the logo, the title, the cave backgrounds and the objects around the levels.
- **Giuseppe Vigilante** ([GitHub](https://github.com/GiuseppeVig)): contributed to the graphics of the first prototype.
- **Freesound** recordings, all CC0, by splodge123, Nox_Sound, humanoide9000, timbreknight, Euphrosyyn, jakubp.jp,
  bruno.auzet and Sclolex ([details](srcs/assets/audio/SOURCES.md)).
- **[Godot Engine](https://godotengine.org)** (MIT), **[EOSG](https://github.com/3ddelano/epic-online-services-godot)** by
  3ddelano (MIT), Epic Online Services SDK (Epic's terms), **[Fredoka](https://github.com/hafontia/Fredoka-One)** font (SIL OFL 1.1).

## License

Copyright © 2025-2026 Luigi Pennisi. All rights reserved. You may read this source to study or evaluate it; reuse,
redistribution and derivative works need written permission. Third-party components keep their own licenses. Full text:
[LICENSE](LICENSE). Contact: iceskating@luigipennisi.dev
