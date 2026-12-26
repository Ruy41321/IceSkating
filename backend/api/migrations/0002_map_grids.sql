-- The maps themselves, so that the database alone is enough to play them (they were files in the game
-- server's volume). NULL only in maps created before this migration whose file was not imported: they
-- are never handed out.
ALTER TABLE maps
    ADD COLUMN grid      text CHECK (length(grid) <= 4096),
    ADD COLUMN min_moves smallint CHECK (min_moves > 0),
    ADD CONSTRAINT maps_grid_has_min_moves CHECK ((grid IS NULL) = (min_moves IS NULL));
