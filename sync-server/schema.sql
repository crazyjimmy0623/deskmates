-- One row per sync code. `id` is a hash of the pass that has to come with every request (both are
-- worked out from the code on the player's computer); `data` is the save, locked with a key this
-- server never sees. `at` is when it was last written (ms).
CREATE TABLE IF NOT EXISTS saves (
  id   TEXT PRIMARY KEY,
  rev  INTEGER NOT NULL,
  data TEXT NOT NULL,
  at   INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS saves_at ON saves (at);

-- How many new saves an address started today (`who` is a hash of the day and the address).
CREATE TABLE IF NOT EXISTS starts (
  who TEXT PRIMARY KEY,
  n   INTEGER NOT NULL,
  at  INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS starts_at ON starts (at);
