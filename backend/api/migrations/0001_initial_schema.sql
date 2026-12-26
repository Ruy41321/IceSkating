-- Ice Skating: initial schema (accounts with email verification, sessions, maps, completions).

CREATE TABLE users (
    id                integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username          text        NOT NULL CHECK (username ~ '^[A-Za-z0-9_]{3,20}$'),
    -- Stored lowercased: the unique index below is then also case-insensitive.
    email             text        NOT NULL CHECK (email = lower(email) AND length(email) BETWEEN 3 AND 254),
    -- Argon2id encoded hash (PHC string).
    password_hash     text        NOT NULL,
    email_verified_at timestamptz,
    created_at        timestamptz NOT NULL DEFAULT now(),
    last_login_at     timestamptz,
    map_completed     integer     NOT NULL DEFAULT 0 CHECK (map_completed >= 0),
    best_score        integer     NOT NULL DEFAULT 0 CHECK (best_score >= 0)
);
CREATE UNIQUE INDEX users_username_key ON users (lower(username));
CREATE UNIQUE INDEX users_email_key ON users (email);
CREATE INDEX users_best_score_idx ON users (best_score DESC);
CREATE INDEX users_map_completed_idx ON users (map_completed DESC);

-- Single-use links sent by email. Only the SHA-256 of the token is stored.
CREATE TABLE user_tokens (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    integer     NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    purpose    text        NOT NULL CHECK (purpose IN ('verify_email', 'password_reset')),
    token_hash bytea       NOT NULL UNIQUE,
    expires_at timestamptz NOT NULL,
    used_at    timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX user_tokens_user_purpose_idx ON user_tokens (user_id, purpose);

-- Refresh tokens, rotated on every use. Tokens descending from one login share family_id:
-- presenting an already rotated token revokes the whole family. Only the SHA-256 is stored.
CREATE TABLE refresh_tokens (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id     integer     NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    family_id   uuid        NOT NULL,
    token_hash  bytea       NOT NULL UNIQUE,
    expires_at  timestamptz NOT NULL,
    revoked_at  timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX refresh_tokens_family_idx ON refresh_tokens (family_id);
CREATE INDEX refresh_tokens_user_idx ON refresh_tokens (user_id);

-- Generated maps. The .map files live in the game server's volume; this is their index.
CREATE TABLE maps (
    id              integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    map_name        text        NOT NULL UNIQUE CHECK (length(map_name) BETWEEN 3 AND 100),
    difficulty      smallint    NOT NULL CHECK (difficulty BETWEEN 1 AND 5),
    completed_times integer     NOT NULL DEFAULT 0,
    played_times    integer     NOT NULL DEFAULT 0,
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX maps_difficulty_idx ON maps (difficulty, id);

CREATE TABLE user_completed_maps (
    user_id      integer     NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    map_id       integer     NOT NULL REFERENCES maps (id) ON DELETE CASCADE,
    completed_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, map_id)
);
CREATE INDEX user_completed_maps_map_idx ON user_completed_maps (map_id);
