# Who starts a chain? The lobby's free-write mode

Design approved 28 May 2026. A host could start a game, but couldn't choose the free-write mode already supported by the database. If the setting was changed through the API, writers still saw “Waiting for prompt…” for a prompt that would never arrive.

## What the setting changes

- **With prompts** (default for a new room): `start_game` seeds round 0 with a coding prompt for each chain. The first writer sees that prompt; the next player describes the writer's code.
- **Free write**: `start_game` skips round 0. The first writer sees “Write any function you want.” Their code becomes the first entry in the chain. Describing, reimplementing and revealing use the same turns as in a prompted game.

These are two settings of the same game, not separate round sequences. [Migration 016](../../../sql/016_prompts_enabled_toggle.sql) already makes the distinction at game start. The choice belongs to the room, not to the host's next room.

## Which value should the editor trust?

The host gets two buttons above the round timer settings; guests don't get either control. Selecting a mode sends `{ promptsEnabled: true }` or `{ promptsEnabled: false }` to the existing [settings handler](../../../app/api/rooms/%5Bcode%5D/settings/route.ts). The selected button and the writing screen both read `rooms.prompts_enabled`. A browser-only toggle would respond immediately, but could show free write even if the request was rejected or the host refreshed. Waiting for the room update trades that immediate feedback for agreement with `start_game`.

Two edge cases matter:

- **A setting change races Start.** Both [the settings procedure](../../../sql/025_fix_update_room_settings_ambiguity.sql) and `start_game` lock the room row. If the change wins, the game uses the new value. If Start wins, the settings request is rejected with `409 GAME_IN_PROGRESS`. A guest changing settings is rejected with `403 NOT_HOST` in the lobby.
- **The room hasn't loaded.** The original design called for leaving both cards neutral. The implementation instead used the prompted default until it saw an explicit `false`. A missing seed row alone doesn't mean free write; a prompted room may still be loading its seed.

The [two-session acceptance check](../plans/2026-05-28-no-prompt-mode.md#two-session-acceptance-check) compares a seeded chain with a free-write chain through reveal.
