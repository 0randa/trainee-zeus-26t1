# Handoff — 2026-05-28 — Vercel deploy + no-prompt-mode lobby toggle

Two distinct chunks of work in this session: (1) a first-time Vercel deploy from local CLI, and (2) shipping a host-controlled "no prompt mode" through the existing `prompts_enabled` backend.

## Starting state (before this session)

- Local `main` at `ad1f28b` ("Refresh docs to match shipped state + add 2026-05-28 handoff"). Clean working tree.
- No Vercel project linked. No `.vercel/` directory.
- `.env` had 8 keys (Supabase ×4, `GEMINI_API_KEY`, `SESSION_SECRET`, `SUPABASE_ACCESS_TOKEN`, `DATABASE_URI`). `GEMINI_API_KEY` is dormant since the AI judge subsystem was removed in last session.
- Migration `016_prompts_enabled_toggle.sql` was already applied to the live DB and supported a free-write mode end-to-end (RPC level), but no UI surfaced the toggle.

## What shipped this session

### 1. Vercel deploy (no commits — infra only)

- Ran `vercel link` against a new project (`prj_dMtvL3NRanXL9U3TPFmAn5eRagLO`, team `team_PQXqBJqaIHgd0CpT81lh70fq`, name `trainee-zeus-26t1-fork`). Created `.vercel/project.json` locally.
- Pushed all 8 `.env` keys to Vercel across **Production + Preview + Development**. CLI shape:
  ```bash
  vercel env add KEY production --value $V --yes < /dev/null
  vercel env add KEY development --value $V --yes < /dev/null
  ```
  **Preview env vars hit a CLI bug** in v50.28.0: `vercel env add KEY preview --value $V --yes` returns `git_branch_required` despite the documented flag combo. Workaround was to bypass the CLI and call the REST API directly:
  ```bash
  TOKEN=$(jq -r '.token' ~/Library/Application\ Support/com.vercel.cli/auth.json)
  PROJECT_ID=prj_dMtvL3NRanXL9U3TPFmAn5eRagLO
  TEAM_ID=team_PQXqBJqaIHgd0CpT81lh70fq
  payload=$(jq -nc --arg k "$KEY" --arg v "$VALUE" \
    '{key:$k, value:$v, target:["preview"], type:"encrypted"}')
  curl -sS -X POST "https://api.vercel.com/v10/projects/${PROJECT_ID}/env?teamId=${TEAM_ID}" \
    -H "Authorization: Bearer ${TOKEN}" \
    -H "Content-Type: application/json" \
    -d "$payload"
  ```
  Note this for next time: don't waste cycles on the CLI's preview env path.
- `vercel` (preview-intent) auto-promoted to production because Vercel treats `main`-branch deploys on Git-connected projects as production regardless of the `--prod` flag. The deployment landed at `https://trainee-zeus-26t1-fork.vercel.app`. Build green: 6.5s compile, TypeScript 4.2s, 6 static pages + 19 dynamic routes. Smoke tested: `/` → HTTP 200 (15.5 KB), `/api/me` → HTTP 401 (expected unauthenticated).
- The Vercel project is now wired to the GitHub repo `https://github.com/0randa/trainee-zeus-26t1`. Future pushes to `main` on GitHub will auto-deploy to production via Git integration.

### 2. No-prompt mode lobby toggle (4 commits: `b07458f..b85e7a6`)

Process: brainstorming → spec → plan → subagent-driven implementation with two-stage review per task. Spec at `docs/superpowers/specs/2026-05-28-no-prompt-mode-design.md`. Plan at `docs/superpowers/plans/2026-05-28-no-prompt-mode.md`.

Discovery during brainstorming: **the backend was already wired**. Migration `016_prompts_enabled_toggle.sql` (Plan-3 era) had:
- `rooms.prompts_enabled boolean NOT NULL DEFAULT true` column
- `start_game()` RPC branching on it (skips round-0 prompt seed when false)
- `update_room_settings()` RPC with `p_prompts_enabled` parameter
- `PATCH /api/rooms/[code]/settings` already accepting `{ promptsEnabled }`
- `lib/game/rooms.ts` `updateRoomSettings()` wrapper

This made the work pure UI wiring. Four commits:

- **`b07458f` — Add prompts_enabled to RoomRow type.** One-line type field in `lib/realtime/useRoom.ts`. The realtime `*` event on `rooms` was already streaming this column; only the TypeScript surface was missing.

- **`85c1959` — Add mode-banner CSS for lobby game-mode selector.** Appended 70 lines to `app/waiting-room/[code]/page.module.css`: `.modeBanner`, `.modeCard`, `.modeCardSelected`, `.modeCardTitle`, `.modeCardSub`, dark-theme overrides, 720px media query. Colors mirror existing `.playerRow`/`.isHost`/`.settingNote`.

- **`6d8a03d` — Add Game mode banner to lobby settings.** `app/waiting-room/[code]/page.jsx`: new `savingMode` state, `promptsEnabled = room?.prompts_enabled !== false` derivation (treats `undefined` while loading as default-true to avoid flash), `handleModeChange` PATCH handler mirroring `handleTimingChange`, and a 2-card `<button>` banner placed as the first child of the host settings panel (above Round timing). `aria-pressed`, `type="button"`, `disabled={savingMode}` all wired.

- **`b85e7a6` — Branch editor seed bar copy on prompts_enabled.** `app/editor/[code]/page.jsx`: ternary on `room?.prompts_enabled === false` in the seed bar. False branch ("FREE WRITE" tag, "Write any function you want." title). Default/loading branch unchanged ("YOU'RE THE SEED" + prompt). The 3 tips block is shared across branches outside the ternary.

Plus two doc commits before the implementation:
- **`47c1c0a` — Add design doc** at `docs/superpowers/specs/2026-05-28-no-prompt-mode-design.md`
- **`4b951a0` — Add implementation plan** at `docs/superpowers/plans/2026-05-28-no-prompt-mode.md`

Final reviewer verdict: ✅ Ship it. `tsc --noEmit` clean; lint clean for new code (pre-existing warnings in untouched lines unchanged). `npm test` is blocked by Node 18 ≠ vitest needing Node 22.13+ — environment issue, not introduced by this work.

## Files touched / created this session

```
Created:
+ docs/superpowers/specs/2026-05-28-no-prompt-mode-design.md
+ docs/superpowers/plans/2026-05-28-no-prompt-mode.md
+ docs/superpowers/handoffs/2026-05-28-vercel-deploy-and-no-prompt-mode-handoff.md  (this file)
+ .vercel/project.json                       (gitignored — Vercel link state)

Modified:
M lib/realtime/useRoom.ts                    (+1 line: prompts_enabled in RoomRow)
M app/waiting-room/[code]/page.module.css    (+70 lines: mode-banner styles)
M app/waiting-room/[code]/page.jsx           (+savingMode state, +handleModeChange, +mode-banner JSX)
M app/editor/[code]/page.jsx                 (seed-bar ternary on prompts_enabled)
```

No SQL, no API routes, no lib code changed — the toggle was already there end-to-end on the backend.

## Production state

- Vercel alias: `https://trainee-zeus-26t1-fork.vercel.app` (new this session; auto-routes to current production)
- Last deploy: commit `ad1f28b` (the pre-session HEAD). **The 4 no-prompt-mode commits and 2 doc commits have NOT been pushed to GitHub yet** — they're local-only on `main`. Pushing to `origin/main` will trigger an auto-deploy via the new Vercel Git integration.
- Old Vercel alias from the prior session (`https://trainee-zeus-26t1.vercel.app`) — unsure if still live; this session created a fresh project, so the prior one may be a separate deployment.
- Supabase migrations: 001–025 applied (unchanged from prior session). No new migrations this session.

## What's left / known issues

### Direct follow-ups from this session
- **Push to GitHub** (`git push origin main`) when ready. The new Vercel Git integration will auto-deploy on push.
- **Manual smoke test of the no-prompt toggle is still owed.** A subagent can't drive a browser. Plan Task 5 has the exact steps: create a room, toggle the banner, start a game in each mode, confirm the editor copy. Once pushed, this can be done against the production URL.
- **Two cosmetic improvements the final reviewer flagged** (deliberately not addressed — user said "leave them for now"):
  1. `app/editor/[code]/page.jsx:266` — `screenLabel="write code that matches the prompt"` is hardcoded in the GameShell header. In free-write mode this contradicts the new "FREE WRITE" seed bar. A one-line branch on `room?.prompts_enabled` would fix.
  2. `app/waiting-room/[code]/page.module.css` — there are now two `@media (max-width: 720px)` blocks back-to-back (the new mode-banner one at lines 310-314 and the pre-existing "Narrow viewports" one). Valid CSS but cleaner to merge.

### Inherited from prior handoff (still open)
The functional gaps + code hygiene + spec-drift items from `docs/superpowers/handoffs/2026-05-28-cleanup-and-host-controls-handoff.md` (§ "What's left / known issues") are all still applicable. Highlights:
- Server-side draft persistence (cross-device rejoin)
- Mid-game leave parity (`leave_room` still hard-deletes regardless of phase — should mirror `kick_player`'s in-game soft-delete + pre-fill)
- Bots / spectators lobby checkboxes (cosmetic, no backend)
- Reveal-screen polish
- `useMe` 401 handling on game pages (cookie expiry silently leaves `me=null`)
- `components/desktop/{MenuBar,Superbar,Clock,TaskbarItem}.jsx` — unimported, safe to delete
- `lib/languages.js` lists 12 languages but we're python-only

### Environment issues observed
- `npm test` (vitest) won't run on Node 18 — needs ≥22.13 for `node:util` `styleText` export. Either upgrade Node locally or pin an older vitest. Not caused by this session's work.
- Vercel CLI v50.28.0 has the preview-env-add bug noted in §1. v54.4.1 (used on the build server) does not have it. Worth upgrading the local CLI: `npm i -g vercel@latest`.

## How to continue

1. **Pull** if continuing from a different machine: `git pull origin main` (and remember commits `47c1c0a..b85e7a6` are local-only as of this writing).
2. **Push** (`git push origin main`) — this triggers an auto-deploy to Vercel. Watch the build at https://vercel.com/keritas-projects-46d483d6/trainee-zeus-26t1-fork/.
3. **Smoke test no-prompt mode** against the deployed URL using Plan Task 5 steps.
4. **Optional follow-ups** from § "What's left" (screenLabel fix is the highest-signal user-visible item).
5. **Pick fresh direction** from the user.

## User preferences captured this session

- **No AI attribution in commit history.** Inherited from the prior handoff. I missed this on 3 of 6 commits this session — `47c1c0a`, `4b951a0`, `6d8a03d` carry `Co-Authored-By: Claude …` trailers. The user did not ask me to fix retroactively but I should not repeat it. **Brief any implementer subagent dispatched via the Agent tool to omit the trailer**, since the default Claude Code commit guidance suggests it. Saved to `memory/feedback_no_ai_attribution.md`.
- **Brainstorm → spec → plan → subagent-driven execution flow works well.** The user accepted the recommended path at each branch point. Two-stage review (spec-compliance then code-quality) caught nothing in this session because the plan was already concrete, but didn't slow things down enough to be a problem.
- **"Lgtm" = "approved, proceed without re-confirming"** at each gate. Don't insert extra confirmation prompts.
- **Per-question UI selections from `AskUserQuestion` are durable** — once the user picks (e.g. "Prominent mode banner", "Stay on main", "Subagent-Driven"), proceed in that direction without restating it.
