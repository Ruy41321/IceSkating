-- Acceptance of the EULA and acknowledgement of the privacy policy: which version, and when.
-- NULL = never given: accounts created before this migration, or by a game that does not ask for it
-- (these give it on the page of the emailed link, before the account becomes active).
ALTER TABLE users
    ADD COLUMN terms_version     text,
    ADD COLUMN terms_accepted_at timestamptz,
    ADD CONSTRAINT users_terms_check CHECK ((terms_version IS NULL) = (terms_accepted_at IS NULL));
