-- Assertions for a database bootstrapped from backend/migrations. Any failure stops psql.
\o /dev/null
BEGIN;

CREATE FUNCTION pg_temp.expect_sqlstate(stmt text, expected text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE stmt;
  RAISE EXCEPTION 'statement succeeded' USING ERRCODE = 'XX000';
EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE <> expected THEN
    RAISE EXCEPTION 'expected SQLSTATE %, got % (%) from: %', expected, SQLSTATE, SQLERRM, stmt;
  END IF;
END $$;

CREATE FUNCTION pg_temp.expect(ok boolean, what text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF ok IS NOT TRUE THEN
    RAISE EXCEPTION 'check failed: %', what;
  END IF;
END $$;

-- Only the columns the game reads; dropped-era columns stay out of a fresh database.
SELECT pg_temp.expect(
  (SELECT string_agg(table_name || '.' || column_name, ',' ORDER BY table_name, column_name)
     FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name <> '_sqlx_migrations')
  = 'players.created_at,players.id,players.is_active,players.is_host,players.name,'
    'players.room_id,players.seat_index,'
    'prompts.category,prompts.id,prompts.text,'
    'rooms.code,rooms.created_at,rooms.current_round,rooms.host_id,rooms.id,rooms.phase,'
    'rooms.phase_duration_seconds,rooms.phase_started_at,rooms.prompts_enabled,'
    'rooms.round_count,rooms.status,'
    'submissions.author_id,submissions.chain_index,submissions.content,submissions.created_at,'
    'submissions.id,submissions.language,submissions.room_id,submissions.round_num,'
    'submissions.round_type',
  'public columns match the fresh schema');

-- Game rules live in Rust, so the legacy procedures and auto-end trigger are absent.
SELECT pg_temp.expect(
  NOT EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace = 'public'::regnamespace),
  'no functions in public');
SELECT pg_temp.expect(
  NOT EXISTS (SELECT 1 FROM pg_trigger WHERE NOT tgisinternal),
  'no user triggers');

-- Defaults.
INSERT INTO rooms (code) VALUES ('AAAAAA'), ('BBBBBB');
SELECT pg_temp.expect(
  (SELECT status = 'lobby' AND phase = 'lobby' AND current_round = 0 AND round_count = 3
          AND prompts_enabled AND phase_duration_seconds = 180 AND host_id IS NULL
          AND phase_started_at IS NOT NULL AND created_at IS NOT NULL AND id IS NOT NULL
     FROM rooms WHERE code = 'AAAAAA'),
  'room defaults');

INSERT INTO players (room_id, name)
  SELECT id, n FROM rooms, (VALUES ('host'), ('guest')) AS v (n) WHERE code = 'AAAAAA';
INSERT INTO players (room_id, name) SELECT id, 'other' FROM rooms WHERE code = 'BBBBBB';
SELECT pg_temp.expect(
  (SELECT bool_and(NOT is_host AND is_active AND seat_index IS NULL AND created_at IS NOT NULL)
     FROM players),
  'player defaults');
UPDATE rooms SET host_id = (SELECT id FROM players WHERE name = 'host') WHERE code = 'AAAAAA';

INSERT INTO submissions (room_id, round_num, chain_index, author_id, round_type, content, language)
  SELECT r.id, 1, 0, p.id, 'code', 'pass', 'python'
    FROM rooms r JOIN players p ON p.room_id = r.id WHERE p.name = 'guest';
INSERT INTO submissions (room_id, round_num, chain_index, round_type, content)
  SELECT id, 0, 0, 'describe', 'prompt' FROM rooms WHERE code = 'BBBBBB';

-- Rooms.
SELECT pg_temp.expect_sqlstate($$INSERT INTO rooms (code) VALUES ('AAAAAA')$$, '23505');
SELECT pg_temp.expect_sqlstate($$INSERT INTO rooms (code) VALUES (NULL)$$, '23502');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET status = 'paused'$$, '22P02');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET phase = 'judging'$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET current_round = -1$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET round_count = 0$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET phase_duration_seconds = 29$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE rooms SET phase_duration_seconds = 601$$, '23514');
SELECT pg_temp.expect_sqlstate(
  $$UPDATE rooms SET host_id = gen_random_uuid()$$, '23503');

-- Players.
SELECT pg_temp.expect_sqlstate($$INSERT INTO players (name) VALUES ('roomless')$$, '23502');
SELECT pg_temp.expect_sqlstate(
  $$INSERT INTO players (room_id, name) VALUES (gen_random_uuid(), 'ghost')$$, '23503');
SELECT pg_temp.expect_sqlstate(
  $$UPDATE players SET name = repeat('x', 33) WHERE name = 'host'$$, '22001');
SELECT pg_temp.expect_sqlstate($$UPDATE players SET seat_index = -1$$, '23514');

-- Submissions.
SELECT pg_temp.expect_sqlstate($$UPDATE submissions SET round_num = -1$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE submissions SET chain_index = -1$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE submissions SET round_type = 'prompt'$$, '23514');
SELECT pg_temp.expect_sqlstate(
  $$UPDATE submissions SET language = 'java' WHERE round_num = 1$$, '23514');
SELECT pg_temp.expect_sqlstate($$UPDATE submissions SET content = NULL$$, '23502');
SELECT pg_temp.expect_sqlstate(
  $$INSERT INTO submissions (room_id, round_num, chain_index, round_type, content)
    SELECT room_id, 1, 0, 'code', 'dup' FROM submissions WHERE round_num = 1$$, '23505');
SELECT pg_temp.expect_sqlstate(
  $$INSERT INTO submissions (room_id, round_num, chain_index, round_type, content)
    VALUES (gen_random_uuid(), 1, 0, 'code', 'orphan')$$, '23503');

-- A seated author cannot be deleted while their turn exists.
SELECT pg_temp.expect_sqlstate($$DELETE FROM players WHERE name = 'guest'$$, '23503');

-- Deleting a host player clears rooms.host_id.
DELETE FROM players WHERE name = 'host';
SELECT pg_temp.expect(
  (SELECT host_id IS NULL FROM rooms WHERE code = 'AAAAAA'), 'host_id set null on player delete');

-- Deleting a room removes its players and submissions, and nothing else.
DELETE FROM rooms WHERE code = 'AAAAAA';
SELECT pg_temp.expect(
  (SELECT count(*) FROM players) = 1 AND (SELECT count(*) FROM submissions) = 1
    AND (SELECT count(*) FROM rooms) = 1,
  'room delete cascades to its own players and submissions only');

-- Prompts: the 20 rows seeded by sql/001 and sql/016, verbatim.
CREATE TEMP TABLE expected_prompts (text text, category text);
INSERT INTO expected_prompts VALUES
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
SELECT pg_temp.expect((SELECT count(*) FROM prompts) = 20, 'exactly 20 prompts');
SELECT pg_temp.expect(
  NOT EXISTS (SELECT text, category::text FROM prompts EXCEPT SELECT * FROM expected_prompts)
    AND NOT EXISTS (SELECT * FROM expected_prompts EXCEPT SELECT text, category::text FROM prompts),
  'prompt text and categories match');
SELECT pg_temp.expect_sqlstate(
  $$INSERT INTO prompts (text, category) VALUES ('x', 'trivia')$$, '22P02');
ROLLBACK;
