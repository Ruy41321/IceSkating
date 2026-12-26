-- Character chosen by the player in the game, shown next to the name in the leaderboards.
-- NULL = never sent: accounts that have not logged in with a game that sends it.
-- The API only accepts the names it knows (SKINS in src/game.js); the format is checked here too.
ALTER TABLE users
    ADD COLUMN skin text CHECK (skin ~ '^[a-z_]{1,20}$');
