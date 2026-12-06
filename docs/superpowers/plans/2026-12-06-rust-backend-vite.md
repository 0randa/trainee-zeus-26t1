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

## Compatibility requirements

- Preserve all 12 [HTTP handlers](../../../app/api/) at their existing methods and URLs. Capture client-visible JSON, HTTP statuses, and cookie behaviour before removing the TypeScript implementation. Every protected route must bind the URL room to the signed session. Only joined, active players may read room state or receive live updates.
- Preserve the [session wire format](../../../lib/auth/session.ts), public hostname, and signing secret at cutover. Preserve existing rows and browser storage keys so returning players can resume their room and drafts.
- Implement game rules in Rust, with a PostgreSQL transaction and a room-row lock for competing mutations. Retire the legacy procedures and player-removal trigger at cutover. Verify the new rules run exactly once on both a fresh database and an upgraded one.
- An active-game exit retains the seat, authored submissions, and chain rotation. Fill missing turns, promote the earliest remaining active player if the host leaves, and enter reveal when at most one active player remains. Reset with the active roster.
- Keep setup instructions and CI runnable at each stage. Check off browser acceptance on Next.js/Rust before replacing Next.js. The final Rust service serves known client routes via the SPA entry point and handles API paths and static assets separately.
