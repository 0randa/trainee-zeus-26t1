# No-Prompt Mode — Design

**Date:** 2026-05-28
**Status:** Design approved by user; ready for implementation plan.

## Goal

Give the lobby host a toggle between two game modes:

- **With prompts** (default, existing behaviour): each chain seeds with a random coding prompt from the `prompts` table.
- **No prompt — free write** (new UI surface for existing backend): no prompts are seeded. Round 1 is a blank-canvas free-write; each player's code becomes the seed for their chain.

The host can flip the toggle at any time while in the lobby. The selection is per-room and visible to every client.

## What already exists in the codebase

The backend has supported this mode since migration `016_prompts_enabled_toggle.sql`. There are no DB or API changes in scope:

| Layer | Surface | Status |
| --- | --- | --- |
| Schema | `rooms.prompts_enabled boolean NOT NULL DEFAULT true` | Exists |
| RPC | `start_game()` branches on `prompts_enabled`; skips round-0 seed insert when false | Exists |
| RPC | `update_room_settings(p_host_id, p_room_id, p_prompts_enabled, p_phase_duration_seconds)` — host-only, lobby-only | Exists (latest in migration `025`) |
| API | `PATCH /api/rooms/[code]/settings` accepts `{ promptsEnabled: boolean }` | Exists |
| Lib | `updateRoomSettings()` in `lib/game/rooms.ts` | Exists |
| Realtime | `rooms` table is subscribed via `useRoom`; column updates fan out automatically | Exists |

## Scope of changes

Four files. All frontend / presentation.

### 1. `lib/realtime/useRoom.ts`

Add `prompts_enabled: boolean` to the `RoomRow` type. The realtime payload already includes the column; the type just needs to surface it so consumers can read `room.prompts_enabled`.

### 2. `app/waiting-room/[code]/page.jsx`

Add a "Game mode" banner inside the existing host settings panel, above "Round timing". The banner contains two selectable cards laid out side-by-side:

| Card | Title | Sub |
| --- | --- | --- |
| Left (prompts on) | **With prompts** | "Each chain starts from a random coding prompt." |
| Right (prompts off) | **No prompt — free write** | "Players write any function they want. Chains start from their code." |

Behaviour:

- Selection state is derived from `room.prompts_enabled` (realtime, never local-only).
- Clicking the unselected card calls `PATCH /api/rooms/[code]/settings` with `{ promptsEnabled: <bool> }`.
- While a PATCH is in flight, both cards are disabled and show a saving indicator (matches the existing `savingTiming` pattern).
- The banner is rendered only for hosts (same gate as the rest of the settings panel — `me?.isHost`).
- Selected card has a distinct highlighted style; unselected card is dim and clickable.
- On PATCH failure, surface `alert()` with the error message (matches the existing settings-PATCH error handling).

### 3. `app/waiting-room/[code]/page.module.css`

Add styles:

- `.modeBanner` — container that holds the two cards (flex row, gap, full-width inside the GlassPanel).
- `.modeCard` — the per-mode card. Glass/translucent, padding, hover state, focus ring for keyboard nav.
- `.modeCardSelected` — accent border / fill for the active mode.
- `.modeCardDisabled` — dimmed appearance while saving.

Visual tone matches existing radio rows and GlassPanel.

### 4. `app/editor/[code]/page.jsx`

The seed-bar copy currently assumes a prompt always exists. Branch its content on `room?.prompts_enabled`:

**Prompts on (current behaviour, no change):**
- Tag: "YOU'RE THE SEED"
- Heading: `promptText` (from the round-0 submission row, or "Waiting for prompt…" fallback)
- Subtitle: "Write a function that matches the prompt above…"
- Tips: existing 3 bullets

**Prompts off (new):**
- Tag: "FREE WRITE"
- Heading: "Write any function you want."
- Subtitle: "Your code seeds this chain. The next player will see **only your code** — make it readable."
- Tips: existing 3 bullets

Round 2+ are unaffected — `myChain` always points at a real previous-round submission once the chain is rolling.

The existing `FALLBACK_PROMPT = "Waiting for prompt…"` only matters when `prompts_enabled === true` and the seed row hasn't loaded yet. That fallback stays.

## Out of scope

- No backend / DB / RPC / API changes.
- No new realtime channels.
- No new automated tests (the settings PATCH already has route tests covering `promptsEnabled`; the new code is presentational).
- No changes to round count, timing, kick, terminate, or any other lobby setting.
- No persistence of "default mode" across room creations — every new room defaults to `prompts_enabled = true` as the schema dictates.
- Visual companion / animation polish — out of scope; standard glass styling is enough.

## Constraints and invariants

- `update_room_settings` already rejects flips outside of lobby status with `GAME_IN_PROGRESS` (409). The UI relies on this; we don't add a client-side guard.
- Realtime propagation means a co-host (none currently, but the code shouldn't assume single-host) or a fast retoggle will be consistent across clients within one RTT.
- Non-host clients should not see the mode banner at all — same visibility model as the rest of the settings panel.

## Edge cases

- **Host flips mid-discussion**: realtime fans the update to all clients; the editor only consults `prompts_enabled` once it loads, so a flip in lobby → start → editor flow is consistent.
- **Host starts before settings PATCH returns**: the existing `Start game` button doesn't disable on `savingTiming` either; the user-visible effect is at most a single in-flight write that the server orders deterministically.
- **`prompts_enabled` undefined on initial render**: treat `undefined` as "still loading" — render no banner highlight yet (cards in neutral state). Avoid flicker between selected states.

## Acceptance criteria

1. Host sees a "Game mode" banner with two cards in the lobby; selected card reflects `room.prompts_enabled`.
2. Clicking the unselected card calls the existing settings PATCH and the highlight updates after realtime echoes back.
3. Non-hosts do not see the banner.
4. Round 1 editor:
   - With `prompts_enabled = true`: unchanged copy.
   - With `prompts_enabled = false`: shows "FREE WRITE" tag, "Write any function you want." heading, and the free-write subtitle.
5. `start_game` works in both modes (already true at the DB layer; tested by manual play-through).

## Files touched (summary)

- `lib/realtime/useRoom.ts` (type only)
- `app/waiting-room/[code]/page.jsx`
- `app/waiting-room/[code]/page.module.css`
- `app/editor/[code]/page.jsx`
