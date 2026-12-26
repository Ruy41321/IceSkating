# Backend

Accounts, leaderboards, the store of generated levels and the container of the dedicated game server. In the private
development this is a separate repository; here it comes without its deployment material.

```
backend/
├── docker-compose.yml       db, api, game_server
├── docker-compose.dev.yml   development overlay: Mailpit for the emails, relaxed limits, ports for the tests
├── .env.example             configuration
├── api/                     Node.js 22, Express 5, pg, argon2, nodemailer
│   ├── src/                 server.js (the two listeners), auth.js, game.js, mailer.js, config.js, db.js
│   ├── migrations/          numbered SQL files, applied in order at start
│   ├── public/              pages of the email links, privacy policy, EULA
│   └── test/                end-to-end tests
└── game_server/             container of the headless Godot server
```

## Architecture

```mermaid
flowchart LR
    I(("Internet")) --> P["TLS reverse proxy"]
    P -- "/" --> A1
    P -- "/ws" --> G["game_server<br/>headless Godot :7001"]
    subgraph api["api (one process)"]
        A1["public listener :3000<br/>accounts, leaderboards, pages"]
        A2["internal listener :3001<br/>maps, completions, player check"]
    end
    G -- "X-Internal-Token" --> A2
    A1 --> D[("PostgreSQL 17")]
    A2 --> D
```

- **Two listeners in one process.** What writes progress is only on the internal one, which is never published and also
  requires a shared secret. Clients cannot report a win: only the game server can.
- **Everything is on the loopback interface** of the host: only the reverse proxy is reachable from outside.
- **The API refuses to start** with short secrets, plain `http` links in production or missing mail settings, and names
  the variable at fault (`api/src/config.js`).
- **Small by design**: memory limits per container, few database connections, rate limits in memory. It serves one node; to
  scale out, the limits would need a shared store.

Routes, database schema and security rules: [chapter 6 of the documentation](../Documentation/06_Backend.md).

## Running the API and its tests

The game server needs an exported build of the game, which is not published; database and API work alone. The code is
here to be read ([license](../LICENSE)); these commands show how it is developed.

```bash
cp .env.example .env    # NODE_ENV=development, PUBLIC_BASE_URL=http://localhost:8080, two different secrets of 32+ characters
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d --build db mailpit api
cd api && npm ci
INTERNAL_API_SECRET=<from .env> POSTGRES_PASSWORD=<from .env> npm test
```

The tests go through the real HTTP API and read the emails from Mailpit (`http://localhost:8025`).
