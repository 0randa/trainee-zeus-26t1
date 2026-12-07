-- Fresh-database schema for the Rust service: the tables and prompts that
-- sql/001-025 leave in effect, without the Supabase policies, publications,
-- procedures or trigger. Game rules run in Rust. A migration-025 database is
-- upgraded separately; the enum types and column types match it.

CREATE TYPE room_status AS ENUM ('lobby', 'active', 'ended');
CREATE TYPE prompt_category AS ENUM ('algorithm', 'complexity', 'language', 'sysdesign', 'cloud');

CREATE TABLE rooms (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code                   char(6) UNIQUE NOT NULL,
  host_id                uuid,
  status                 room_status NOT NULL DEFAULT 'lobby',
  phase                  text NOT NULL DEFAULT 'lobby'
    CHECK (phase IN ('lobby', 'writing', 'describing', 'reimplementing', 'reveal', 'ended')),
  current_round          integer NOT NULL DEFAULT 0 CHECK (current_round >= 0),
  round_count            smallint NOT NULL DEFAULT 3 CHECK (round_count >= 1),
  prompts_enabled        boolean NOT NULL DEFAULT true,
  phase_duration_seconds integer NOT NULL DEFAULT 180
    CHECK (phase_duration_seconds BETWEEN 30 AND 600),
  phase_started_at       timestamptz NOT NULL DEFAULT now(),
  created_at             timestamptz NOT NULL DEFAULT now()
);

-- A departed player keeps the row and seat_index (is_active = false) until
-- reset, because chain rotation divides by the seated count.
CREATE TABLE players (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id    uuid NOT NULL REFERENCES rooms (id) ON DELETE CASCADE,
  name       varchar(32) NOT NULL,
  is_host    boolean NOT NULL DEFAULT false,
  is_active  boolean NOT NULL DEFAULT true,
  seat_index smallint CHECK (seat_index >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX players_room_id_idx ON players (room_id);

ALTER TABLE rooms
  ADD CONSTRAINT rooms_host_fk FOREIGN KEY (host_id) REFERENCES players (id) ON DELETE SET NULL;

-- round_num 0 holds a seeded prompt (author_id NULL). Deleting an author is
-- refused while their turns exist, so a removal cannot erase a chain;
-- deleting the room still removes both.
CREATE TABLE submissions (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id     uuid NOT NULL REFERENCES rooms (id) ON DELETE CASCADE,
  round_num   smallint NOT NULL CHECK (round_num >= 0),
  chain_index smallint NOT NULL CHECK (chain_index >= 0),
  author_id   uuid REFERENCES players (id),
  round_type  text NOT NULL CHECK (round_type IN ('code', 'describe')),
  content     text NOT NULL,
  language    text CHECK (language IS NULL OR language = 'python'),
  created_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (room_id, round_num, chain_index)
);

CREATE INDEX submissions_author_id_idx ON submissions (author_id);

CREATE TABLE prompts (
  id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  text     text NOT NULL,
  category prompt_category NOT NULL
);

-- The rows seeded by sql/001 and sql/016, verbatim.
INSERT INTO prompts (text, category) VALUES
  ('Write a function that draws a graph using PyTorch.', 'language'),
  ('Write any function that runs in O(n log n) time.', 'complexity'),
  ('Write a function that multiplies two numbers in O(n log n).', 'complexity'),
  ('Add two numbers in MIPSY.', 'language'),
  ('Design an API rate limiter for a distributed system.', 'sysdesign'),
  ('Write a function that reverses a string in place.', 'algorithm'),
  ('Write a function that finds the longest common prefix in a list of strings.', 'algorithm'),
  ('Write a function that flattens a deeply nested array.', 'algorithm'),
  ('Write a function that returns the nth Fibonacci number.', 'algorithm'),
  ('Write a function that detects whether a linked list has a cycle.', 'algorithm'),
  ('Write a function that determines if two strings are anagrams.', 'algorithm'),
  ('Write a function that performs binary search on a sorted array.', 'algorithm'),
  ('Write a function that groups anagrams together from a list of strings.', 'algorithm'),
  ('Write a function that sorts a list using merge sort.', 'complexity'),
  ('Write a function that finds the kth largest element in an unsorted array.', 'complexity'),
  ('Write a function that returns the shortest path in an unweighted graph.', 'algorithm'),
  ('Write a function that throttles a callback so it fires at most once per N ms.', 'language'),
  ('Write a function that memoises another function.', 'language'),
  ('Write a function that validates a balanced-brackets string.', 'algorithm'),
  ('Write a function that returns all permutations of a list.', 'algorithm');
