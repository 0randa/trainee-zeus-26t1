# Code Telephone migration to Rust and Vite

## What makes the game worth building?

Three friends can trace how a Python function changes when someone describes it and another person reconstructs it. The technical goal is to deliver a trustworthy reveal even if two people submit together, someone leaves, or a tab loses its connection. These are the three decisions to demonstrate.

### 1. Preserve a chain when a player leaves

The seat assigned at game start determines which chain the player sees each round. Deleting a player makes the roster easy to count, but changes the divisor used for rotation. The foreign key on submissions also deletes their earlier work. Keep the seat through reveal, track active membership separately, and fill the departed player's missing turns. This costs placeholder rows and requires separate checks for turn ownership, host eligibility, and the next game's roster.

**Observed on the existing SQL backend.** In two disposable four-player rooms, every player submitted once before seat 1 departed. The voluntary-leave path retained three originals. In seat order 0, 2, 3, the remaining players drew chains 1, 0, 1 in round two. The existing kick path retained all four originals and assigned chains 2, 0, 1. The Rust acceptance test should make both departures produce the second outcome. Check host transfer and reset as part of the same scenario.

### 2. Decide once when a round is complete

The last submission and the host's skip can arrive together. The existing submit procedure locks the room before recording a turn and advancing the round. Keep that transaction boundary in Rust. A process-local mutex would be cheap, but two server processes could each accept a final turn. A PostgreSQL room-row lock coordinates both writers and lets unrelated rooms advance independently. Writers in a busy room queue behind one another.

Keep the five-second draft grace period outside the transaction. Recheck the game and round under lock before filling missing turns. Race two final submissions, a duplicate request, and a host skip against their intended round. Inspect stored rows and the final phase. Each chain must get one turn for that round and the room must advance exactly once. If lock waits dominate measured turn time, revisit the amount of work inside the transaction.

### 3. Let a returning player catch up

Players already send commands over HTTP. The proposed room stream carries updates in one direction. Send an authenticated, consistent snapshot over SSE on connect and reconnect, then publish committed room changes. This avoids keeping a replay log for short games. A snapshot costs bandwidth as submitted code accumulates. Polling would simplify the server at the cost of repeated reads and a delay of up to a poll interval. WebSockets would be worth revisiting for bidirectional features such as collaborative editing.

Disconnect one of three browsers during a phase change. Reconnect it, verify the phase and assigned turn agree across all three, and finish the reveal. Record the observed catch-up time and snapshot size for that fixture. Only report performance improvements after a like-for-like comparison.

## Delivery order

The guide and Rust readiness service are in the checkout. The three gameplay decisions above still need Rust implementation and acceptance tests. Use the existing three-round Python game as the demo.

| Milestone | Independently reviewed slices | Evidence |
| --- | --- | --- |
| Run one game on Rust | Bootstrap the fresh PostgreSQL schema and prompts. Port signed identity, then create/join, then start, submit and reveal. | Start with three isolated sessions. Check a turn reaches its intended author and each original can be followed through reveal. |
| Keep the game playable under failure | Port leave/kick and host transfer, then reset and force-advance. Exercise the exit fixture and competing writers above. | Compare the surviving submissions and chain assignments. Count accepted turns and phase transitions. |
| Bring returning players back into the room | Add the authenticated stream, wire the shared hook into the existing Next.js screens, then update the Playwright flow for invites, refresh and reconnect. | Finish the same three-player game after an interruption. Verify a session from another room cannot read the stream. |
| Cut over safely | Complete compatibility for all 12 handlers, including settings and termination. Rehearse upgrading a copy of a migration-025 database and resuming a partially played room with its original cookie. | Retain the existing hostname, signing secret, IDs, submissions, settings and phase timestamps. Run the Next.js/Rust multiplayer test before switching frontend tooling. |
| Package the verified game | Move the same screens to Vite and React Router. Serve its assets and API from Rust and rerun the demo on the final Compose stack. | Confirm deep links, browser drafts, missing assets and API errors. |

Rust gives the API and room streams one long-lived process. TypeScript could host the same design, and today's SQL procedures already save database round trips. Use the existing frontend during the comparison so a navigation rewrite cannot disguise a backend regression. The Vite packaging work follows the playable demo.

Public matchmaking, bots, spectators, AI scoring, code execution, rankings, additional languages, animated replays and cross-device drafts are outside this roadmap. Keep the original-versus-reconstruction reveal and local draft recovery.

## Fresh schema decisions

[`backend/migrations/0001_fresh_schema.sql`](../../../backend/migrations/0001_fresh_schema.sql) creates the tables and 20 prompts left in effect by `sql/001`–`025` on an empty PostgreSQL 17 database. The service embeds the migrations and runs them before serving HTTP so requests cannot reach a partially initialized database. Running migrations as a separate deploy step would let the service start with fewer database privileges. Startup currently needs schema-change privileges and waits for migration completion. Revisit the separate step if production needs a restricted runtime role. SQLx records each applied version and checksum, so append new migration files after application.

It deliberately differs from a migration-025 database. Each difference must be applied or tolerated when upgrading that database:

- **Retired objects.** The schema omits the procedures, the `players_auto_end` trigger, row-level security, the Realtime publication and replica identity. Rust owns those rules and live updates. The dead columns `rooms.game_mode`, `rooms.phase_ends_at`, `players.role` and `players.user_id` are also omitted. The redundant `submissions (room_id, round_num)` index is covered by the unique index.
- **Tightened constraints.** `players.room_id` is `NOT NULL`. Range checks require `round_num`, `chain_index`, `seat_index` and `current_round` to be non-negative. `round_count` must be at least 1, and `phase_duration_seconds` must be from 30 to 600 seconds. The 025 procedures already keep their data within these ranges.
- **Author foreign key.** `submissions.author_id` uses `NO ACTION` instead of `ON DELETE CASCADE`, with an index on that column. *Player problem:* deleting a departed player silently erased their turns from the reveal. *Alternative:* `ON DELETE SET NULL` keeps the turn but loses who wrote it. *Cost:* Rust must soft-remove seated players and clear submissions before deleting players at reset; deleting a room still cascades. *Would change it:* a requirement to erase a player mid-game, such as a privacy request, would favour `SET NULL`.
- **Prompts copied verbatim.** The prompt set matches `sql/001` and `sql/016`. No migration deactivated a prompt; `sql/010_no_prompt_seeding.sql` only stopped seeding until `sql/016` restored it. Two prompts don't ask for a Python function: "Add two numbers in MIPSY." and the distributed rate-limiter design. Changing the set is a content decision for a separate slice.

**Fixture result (Docker, `postgres:17-alpine`).** With no migration file, the schema test failed at its first assertion. With the migration, it passed. Mutating the author key to `CASCADE`, or one prompt's punctuation, made the corresponding check fail.

**Startup fixture (Docker, `postgres:17-alpine`).** The Rust service started against an empty database and passed the schema checks. After restarting against the same database, all 20 prompt IDs and the single successful migration record matched. Readiness returned 503 while PostgreSQL was paused and recovered to 200 after it resumed.

## Compatibility requirements

- Preserve all 12 [HTTP handlers](../../../app/api/) at their existing methods and URLs. Capture client-visible JSON, HTTP statuses, and cookie behaviour before removing the TypeScript implementation. Every protected route must bind the URL room to the signed session. Only joined, active players may read room state or receive live updates.
- Preserve the [session wire format](../../../lib/auth/session.ts), public hostname, and signing secret at cutover. Preserve existing rows and browser storage keys so returning players can resume their room and drafts.
- Implement game rules in Rust, with a PostgreSQL transaction and a room-row lock for competing mutations. Retire the legacy procedures and player-removal trigger at cutover. Verify the new rules run exactly once on both a fresh database and an upgraded one.
- An active-game exit retains the seat, authored submissions, and chain rotation. Fill missing turns, promote the earliest remaining active player if the host leaves, and enter reveal when at most one active player remains. Reset with the active roster.
- Keep setup instructions and CI runnable at each stage. Check off browser acceptance on Next.js/Rust before replacing Next.js. The final Rust service serves known client routes via the SPA entry point and handles API paths and static assets separately.
