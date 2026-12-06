# 28 May 2026: host controls, departures and rejoin

The starting checkout had four host-action routes that couldn't type-check: their database wrappers were missing. The reveal also still called an AI judge after [migration 017](../../../sql/017_drop_scoring_and_elo.sql) had dropped its score table. The changes from `e57cf60` through `523826b` made the controls usable and kept the reveal focused on the players' actual turns.

## What happens to a kicked player's work?

Before a game starts, the host can remove a player from the lobby (`59d2ecb`). During play, the same hard delete would erase turns through the [submission author foreign key](../../../sql/004_submissions_and_phases.sql). It would also change the player count used to rotate seats between chains.

[Migration 023](../../../sql/023_kick_mid_game.sql) (`318968c`) keeps the kicked player's row and seat, marks it inactive, and fills only missing turns with empty submissions. Existing turns win on conflict. All seats still count for chain rotation and round completion, but the room needs a separate count of players who can keep playing. The game screens mark inactive players as kicked; the home session lookup rejects them.

When at most one active player remains, there's nobody else to pass a turn to. [Migration 024](../../../sql/024_auto_end_on_solo.sql) (`d171642`) takes an active game straight to reveal. Its trigger watches deletion and changes to `is_active`, not the initial assignment of seats.

**Gap at handoff:** [voluntary leave](../../../sql/007_leave_room_proc.sql) still deleted the player, even mid-game. To distinguish it from a kick, have four players submit once, remove one, then compare the surviving authors and next-round chain assignments. The [December migration plan](../plans/2026-12-06-rust-backend-vite.md) records the later result of that comparison.

## What the host and returning players see

- **Skip and timing** (`1cb16c6`, `d429f51`). The lobby timer setting changes the room's stored duration. Players count down from the server's phase timestamp. On Skip, the [handler](../../../app/api/rooms/%5Bcode%5D/force-advance/route.ts) rewinds the timer and allows five seconds for open tabs to submit their drafts. Only then does [`flush_phase`](../../../sql/022_force_advance.sql) fill missing turns. It checks the captured round under lock so it won't skip the next round if everyone submitted in the meantime.
- **Refresh and rejoin** (`b7274d8`). The home page asks [`GET /api/me`](../../../app/api/me/route.ts) for the phase associated with the signed cookie. Unsubmitted text is separate: [browser drafts](../../../lib/storage/drafts.js) are keyed by room code, round and phase, saved after 600 ms of inactivity, cleared after submission, and discarded on load after 24 hours. Refresh can recover text in the same browser, not on another device. A game page that loaded with an expired cookie could still leave the player on screen without an identity.
- **End room and screen changes** (`bfeec7d`, `c50665b`). Hosts could end the room from the lobby or during a turn. The language picker and unused error toast were removed; writing remained Python-only. The desktop menu bar and taskbar were unmounted; the windows gained a resize handle and were clamped to the viewport. Bots and spectators were still cosmetic controls at this point.

The four host routes compiled after `a4920ae` supplied the five [RPC wrappers](../../../lib/game/rooms.ts) for kick, terminate, force-advance, flush and settings. The wrappers translate database errors into game errors. When the timing radio subsequently failed with `column reference "prompts_enabled" is ambiguous`, [migration 025](../../../sql/025_fix_update_room_settings_ambiguity.sql) (`523826b`) qualified the table columns so PostgreSQL wouldn't confuse them with the procedure's output parameters.

The separate cleanup in `e57cf60` removed Judge0, the judge endpoint, score subscriptions and the unused FastAPI archive. It did not remove the historical scoring migrations. No score was needed to compare the original turn with the reconstruction.

## Production rollout recorded on 28 May

- The application deployed at `trainee-zeus-26t1.vercel.app` was recorded at `d171642`. Migration 025 was a database-only change; it did not require a new application deployment.
- The original deployment notes credit Claude with applying migrations 023–025 to Supabase via `psql`. Three checks confirmed the `players.is_active` column, the `players_auto_end` trigger, and the four-argument `update_room_settings` procedure. These were schema checks, not a played multiplayer game.
- `ad1f28b` documented the release. The [next handoff](2026-05-28-vercel-deploy-and-no-prompt-mode-handoff.md) distinguishes the subsequent Vercel deployment from the then-local free-write changes.
