# No-prompt mode: implementation plan

28 May 2026. The [design](../specs/2026-05-28-no-prompt-mode-design.md) exposed an existing database setting to the host. The work changed four frontend files; it needed no new dependency, endpoint, migration or change to chain rotation.

## Implementation order

1. **Room data (`b07458f`).** Add `prompts_enabled` to [`RoomRow`](../../../lib/realtime/useRoom.ts). The room fetch and Realtime subscription already receive this column. The type change doesn't add another query.
2. **Lobby layout (`85c1959`).** Put two mode cards side by side, stacking them on narrow screens. The [lobby styles](../../../app/waiting-room/%5Bcode%5D/page.module.css) distinguish selected, focused and disabled states in both themes.
3. **Host control (`6d8a03d`).** In the [waiting room](../../../app/waiting-room/%5Bcode%5D/page.jsx), select the mode from the room row and expose it with `aria-pressed`. Send `PATCH /api/rooms/[code]/settings` with the boolean `promptsEnabled`, disable both buttons while saving, and show the server error on a rejected request. Guests don't see the buttons.
4. **First turn (`b85e7a6`).** In the [writing screen](../../../app/editor/%5Bcode%5D/page.jsx), only an explicit `false` selects “FREE WRITE”. Otherwise show the seeded prompt or its loading text. The writing tips and later rounds stay the same.

## Two-session acceptance check

Use the [local app setup](../../../README.md#setup) and a development database with the game migrations applied. From the repository root, run `npm run dev`. Use separate browser profiles so the host and guest have different player cookies.

1. Create a room and join it as the guest. Only the host should see the two mode buttons; “With prompts” should be selected. Select free write, reload the host tab, and confirm it's still selected. Switch back to prompts before starting.
2. Start the prompted game. Each writer should see a coding prompt. Submit distinct first turns, descriptions and reconstructions, then check at reveal that each chain starts with a prompt followed by player code.
3. Use two fresh browser sessions for a second room. Select free write and start. Both writers should see “Write any function you want.” At reveal the first entry should be a player's submitted code, with no round-0 prompt.

These are acceptance steps, not results. No settings-handler test was added or present at this revision. The [May release note](../handoffs/2026-05-28-vercel-deploy-and-no-prompt-mode-handoff.md) records which checks ran and which remained open.
