# No-Prompt Mode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Surface the existing `rooms.prompts_enabled` backend through a host-controlled "Game mode" banner in the lobby, and adapt the round-1 editor copy so the screen reads correctly when no prompt is seeded.

**Architecture:** Pure frontend wiring. Add one field to the `RoomRow` TypeScript type so realtime updates reach the UI, render two mode cards in the lobby's host settings panel that PATCH `/api/rooms/[code]/settings` with `{ promptsEnabled }`, and branch the editor's seed bar between "YOU'RE THE SEED" copy (prompts on) and "FREE WRITE" copy (prompts off). No DB, RPC, API, or test infrastructure changes — migration `016_prompts_enabled_toggle.sql` already powers the underlying flow.

**Tech Stack:** Next.js 16 (App Router, client components), React 19, TypeScript, CSS Modules, Supabase Realtime.

**Spec:** `docs/superpowers/specs/2026-05-28-no-prompt-mode-design.md`.

---

## File Structure

Files modified by this plan:

| File | Responsibility | Change kind |
| --- | --- | --- |
| `lib/realtime/useRoom.ts` | TypeScript types for realtime row payloads | Add one field |
| `app/waiting-room/[code]/page.module.css` | Lobby styling | Add mode-banner styles |
| `app/waiting-room/[code]/page.jsx` | Lobby UI + host settings handlers | Add mode-banner JSX + PATCH handler |
| `app/editor/[code]/page.jsx` | Round-1 writing screen | Branch seed-bar copy on `prompts_enabled` |

No files are created. No tests are added (the underlying `promptsEnabled` PATCH is already covered by route tests in `app/api/rooms/__tests__`; the new code is presentational and there are no existing page-level frontend unit tests in this codebase).

---

## Task 1: Surface `prompts_enabled` on `RoomRow`

**Files:**
- Modify: `lib/realtime/useRoom.ts:7-17`

- [ ] **Step 1: Add the field to the `RoomRow` type**

Find the `RoomRow` type (currently lines 7-17 of `lib/realtime/useRoom.ts`):

```typescript
export type RoomRow = {
  id: string;
  code: string;
  host_id: string | null;
  status: 'lobby' | 'active' | 'ended';
  phase: 'lobby' | 'writing' | 'describing' | 'reimplementing' | 'reveal' | 'ended';
  current_round: number;
  round_count: number;
  phase_started_at: string | null;
  phase_duration_seconds: number;
};
```

Add `prompts_enabled: boolean;` as the last field:

```typescript
export type RoomRow = {
  id: string;
  code: string;
  host_id: string | null;
  status: 'lobby' | 'active' | 'ended';
  phase: 'lobby' | 'writing' | 'describing' | 'reimplementing' | 'reveal' | 'ended';
  current_round: number;
  round_count: number;
  phase_started_at: string | null;
  phase_duration_seconds: number;
  prompts_enabled: boolean;
};
```

The `select('*')` query in `useRoom` already returns this column from Postgres (it exists since migration 016) — this is purely a type-surface change.

- [ ] **Step 2: Type-check the change**

Run from the repo root:

```bash
npx tsc --noEmit
```

Expected: clean exit (no new errors). If pre-existing errors print, they should be unrelated to `prompts_enabled`.

- [ ] **Step 3: Commit**

```bash
git add lib/realtime/useRoom.ts
git commit -m "Add prompts_enabled to RoomRow type"
```

---

## Task 2: Add lobby CSS for the mode banner

**Files:**
- Modify: `app/waiting-room/[code]/page.module.css` (append a new section)

- [ ] **Step 1: Append the mode-banner styles**

Open `app/waiting-room/[code]/page.module.css`. After the existing `/* ── Settings ──… */` section (which ends around line 224 with `.radioRow`), and before `/* ── Narrow viewports ──… */`, add this block:

```css
/* ── Mode banner (Game mode) ─────────────────────────────────────────── */
.modeBanner {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 10px;
}

.modeCard {
  text-align: left;
  padding: 10px 12px;
  border-radius: 8px;
  background: rgba(255, 255, 255, 0.4);
  border: 1px solid rgba(0, 0, 0, 0.08);
  cursor: pointer;
  display: flex;
  flex-direction: column;
  gap: 4px;
  font: inherit;
  color: inherit;
  transition: background 120ms ease, border-color 120ms ease, box-shadow 120ms ease;
}

.modeCard:hover:not(:disabled),
.modeCard:focus-visible {
  background: rgba(255, 255, 255, 0.55);
  outline: none;
  box-shadow: 0 0 0 2px rgba(120, 180, 220, 0.45);
}

.modeCardSelected {
  background: rgba(220, 240, 255, 0.7);
  border-color: rgba(120, 180, 220, 0.6);
  box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.85);
}

.modeCard:disabled {
  cursor: not-allowed;
  opacity: 0.6;
}

.modeCardTitle {
  font-size: 13px;
  font-weight: 700;
  color: var(--text-strong);
}

.modeCardSub {
  font-size: 11.5px;
  line-height: 1.35;
  color: var(--text-muted);
}

:global([data-theme="dark"]) .modeCard {
  background: rgba(255, 255, 255, 0.05);
  border-color: rgba(255, 255, 255, 0.1);
}
:global([data-theme="dark"]) .modeCard:hover:not(:disabled),
:global([data-theme="dark"]) .modeCard:focus-visible {
  background: rgba(255, 255, 255, 0.09);
}
:global([data-theme="dark"]) .modeCardSelected {
  background: rgba(120, 180, 220, 0.18);
  border-color: rgba(120, 180, 220, 0.4);
}

@media (max-width: 720px) {
  .modeBanner {
    grid-template-columns: 1fr;
  }
}
```

Notes for the engineer:
- The class names are referenced from JSX in Task 3 — keep the spelling exact.
- Colors / sizing mirror the existing `.playerRow`, `.isHost`, and `.settingNote` styles so it lands visually consistent.

- [ ] **Step 2: Commit**

```bash
git add app/waiting-room/[code]/page.module.css
git commit -m "Add mode-banner CSS for lobby game-mode selector"
```

---

## Task 3: Add the lobby mode banner UI + handler

**Files:**
- Modify: `app/waiting-room/[code]/page.jsx`

- [ ] **Step 1: Add the `savingMode` state alongside `savingTiming`**

Find the section around line 102-103 in `app/waiting-room/[code]/page.jsx`:

```javascript
  const [kickingId, setKickingId] = useState(null);
  const [savingTiming, setSavingTiming] = useState(false);
```

Add `savingMode` underneath:

```javascript
  const [kickingId, setKickingId] = useState(null);
  const [savingTiming, setSavingTiming] = useState(false);
  const [savingMode, setSavingMode] = useState(false);
```

- [ ] **Step 2: Derive `promptsEnabled` from the realtime row**

Just below the existing `timing` derivation (around line 96):

```javascript
  const timing = timingFromSeconds(room?.phase_duration_seconds);
```

Add this line right after it:

```javascript
  const promptsEnabled = room?.prompts_enabled !== false; // undefined while loading → treat as default (true)
```

Rationale: while `room` is loading we want neither card visually selected as "off"; treating `undefined` as the default `true` matches the schema and avoids a brief flash of "no-prompt".

- [ ] **Step 3: Add the `handleModeChange` PATCH handler**

Immediately after the existing `handleTimingChange` function (currently ends around line 125 with the closing `};`), add:

```javascript
  const handleModeChange = async (nextEnabled) => {
    if (!me?.isHost || !code) return;
    if (nextEnabled === promptsEnabled) return;
    setSavingMode(true);
    try {
      const res = await fetch(`/api/rooms/${code}/settings`, {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ promptsEnabled: nextEnabled }),
      });
      if (!res.ok) {
        const err = await res.json().catch(() => ({}));
        alert(`Mode update failed: ${err.error?.message ?? res.status}`);
      }
      // Realtime fans the rooms-row update; the cards re-derive.
    } catch (err) {
      console.error("[lobby] mode update failed:", err);
    } finally {
      setSavingMode(false);
    }
  };
```

This mirrors `handleTimingChange` exactly, including the error-handling shape — keep them parallel for future readers.

- [ ] **Step 4: Render the mode banner inside the settings panel**

Find this block (currently around lines 343-363):

```jsx
              <GlassPanel className={styles.settings}>
                <div className={styles.setting}>
                  <div className={styles.settingLabel}>Round timing</div>
                  <div className={styles.radioRow}>
```

Insert a new `<div className={styles.setting}>` block as the **first** child of `<GlassPanel className={styles.settings}>`, before the existing "Round timing" setting:

```jsx
              <GlassPanel className={styles.settings}>
                <div className={styles.setting}>
                  <div className={styles.settingLabel}>Game mode</div>
                  <div className={styles.modeBanner}>
                    <button
                      type="button"
                      className={`${styles.modeCard} ${promptsEnabled ? styles.modeCardSelected : ""}`}
                      onClick={() => handleModeChange(true)}
                      disabled={savingMode}
                      aria-pressed={promptsEnabled}
                    >
                      <span className={styles.modeCardTitle}>With prompts</span>
                      <span className={styles.modeCardSub}>
                        Each chain starts from a random coding prompt.
                      </span>
                    </button>
                    <button
                      type="button"
                      className={`${styles.modeCard} ${!promptsEnabled ? styles.modeCardSelected : ""}`}
                      onClick={() => handleModeChange(false)}
                      disabled={savingMode}
                      aria-pressed={!promptsEnabled}
                    >
                      <span className={styles.modeCardTitle}>No prompt — free write</span>
                      <span className={styles.modeCardSub}>
                        Players write any function they want. Chains start from their code.
                      </span>
                    </button>
                  </div>
                </div>

                <div className={styles.setting}>
                  <div className={styles.settingLabel}>Round timing</div>
                  <div className={styles.radioRow}>
```

(Everything below "Round timing" stays exactly as it was.)

The cards are `<button>`s — keyboard-focusable, screen-reader-friendly via `aria-pressed`, and click-handlers are wired to the same PATCH path used by Round timing.

- [ ] **Step 5: Type-check and lint**

```bash
npx tsc --noEmit
npx eslint app/waiting-room/[code]/page.jsx
```

Expected: both exit clean. (If `tsc` emits pre-existing errors unrelated to this change, that's fine — but no new errors should appear in either file.)

- [ ] **Step 6: Commit**

```bash
git add app/waiting-room/[code]/page.jsx
git commit -m "Add Game mode banner to lobby settings"
```

---

## Task 4: Branch the editor seed bar on `prompts_enabled`

**Files:**
- Modify: `app/editor/[code]/page.jsx`

- [ ] **Step 1: Replace the seed-bar JSX with a `prompts_enabled` branch**

Find this block in `app/editor/[code]/page.jsx` (currently around lines 277-292):

```jsx
        <div className={styles.write}>
          <div className={styles.seedBar}>
            <div className={styles.seedLeft}>
              <span className={styles.seedTag}>YOU&apos;RE THE SEED</span>
              <h3 className={styles.seedTitle}>{promptText}</h3>
              <p className={styles.seedSub}>
                Write a function that matches the prompt above. The next player will
                see <b>only your code</b> — make it readable.
              </p>
              <div className={styles.seedTips}>
                <span className={styles.seedTip}>✦ Keep it under ~20 lines</span>
                <span className={styles.seedTip}>✦ Variable names matter</span>
                <span className={styles.seedTip}>✦ No external libraries</span>
              </div>
            </div>
          </div>
```

Replace it with this:

```jsx
        <div className={styles.write}>
          <div className={styles.seedBar}>
            <div className={styles.seedLeft}>
              {room?.prompts_enabled === false ? (
                <>
                  <span className={styles.seedTag}>FREE WRITE</span>
                  <h3 className={styles.seedTitle}>Write any function you want.</h3>
                  <p className={styles.seedSub}>
                    Your code seeds this chain. The next player will see{" "}
                    <b>only your code</b> — make it readable.
                  </p>
                </>
              ) : (
                <>
                  <span className={styles.seedTag}>YOU&apos;RE THE SEED</span>
                  <h3 className={styles.seedTitle}>{promptText}</h3>
                  <p className={styles.seedSub}>
                    Write a function that matches the prompt above. The next player will
                    see <b>only your code</b> — make it readable.
                  </p>
                </>
              )}
              <div className={styles.seedTips}>
                <span className={styles.seedTip}>✦ Keep it under ~20 lines</span>
                <span className={styles.seedTip}>✦ Variable names matter</span>
                <span className={styles.seedTip}>✦ No external libraries</span>
              </div>
            </div>
          </div>
```

Notes:
- The check is `room?.prompts_enabled === false` (not `!room?.prompts_enabled`) so that the loading state (`room` null) renders the existing "YOU'RE THE SEED" path — that matches the prior behaviour and avoids a flash of "FREE WRITE" while loading.
- The 3 tips block is shared between both branches; pulled out of the ternary so it isn't duplicated.
- `promptText` is still computed above (`seedRow?.content ?? FALLBACK_PROMPT`); we just don't render it in the free-write branch.

- [ ] **Step 2: Type-check and lint**

```bash
npx tsc --noEmit
npx eslint app/editor/[code]/page.jsx
```

Expected: clean (no new errors).

- [ ] **Step 3: Commit**

```bash
git add app/editor/[code]/page.jsx
git commit -m "Branch editor seed bar copy on prompts_enabled"
```

---

## Task 5: Manual smoke test + final commit

**Files:** (no edits — verification only)

- [ ] **Step 1: Start the dev server**

```bash
npm run dev
```

Expected: Next.js starts on `http://localhost:3000`.

- [ ] **Step 2: Verify the lobby banner end-to-end**

In a browser:
1. Open `http://localhost:3000` and create a new room. Note the room code.
2. Open the same code in a second browser window (incognito or different profile) and join as a second player.
3. In the host window, confirm the lobby shows a new "Game mode" section above "Round timing" with two cards. Confirm "With prompts" is selected by default.
4. Click "No prompt — free write". Confirm:
   - The selected highlight moves to the right card within ~1s.
   - The non-host window also sees the change reflected in `room.prompts_enabled` (no banner in their UI since they're not the host, but no errors in their console).
5. Click "With prompts" again — selected highlight moves back. Cards briefly disable during the PATCH.

If steps 3-5 all hold, the banner is correctly wired.

- [ ] **Step 3: Verify the editor copy in both modes**

Still in the dev session:
1. In the host's lobby, set mode to "With prompts" and press "Start game →".
2. Confirm the editor shows the "YOU'RE THE SEED" tag and a real coding prompt as the heading.
3. End the room (host actions → End room) and return to home.
4. Create a fresh room, set mode to "No prompt — free write", invite the second player, and start.
5. Confirm the editor shows "FREE WRITE" as the tag and "Write any function you want." as the heading.
6. Both players submit code; advance through `describing` / `reimplementing` / `reveal` and confirm the rest of the chain renders correctly (the chain just starts from round-1 code instead of a round-0 prompt; downstream phases are unchanged).

If both runs play through cleanly, the editor branch works.

- [ ] **Step 4: Final integration check**

Run from the repo root:

```bash
npx tsc --noEmit
npm run lint
npm run test
```

Expected: all three clean. (`npm run test` runs Vitest; no new tests were added but existing tests should still pass — including `app/api/rooms/__tests__/settings.test.ts` if it exists, which covers the `promptsEnabled` PATCH path.)

- [ ] **Step 5: No additional commit needed**

If steps 1-4 all passed, this task adds no code; the four prior commits are the deliverable. If a manual fix was required during the smoke test, commit it as a follow-up here:

```bash
git add <changed files>
git commit -m "Fix <issue surfaced by smoke test>"
```

---

## Self-Review

**Spec coverage:** Every spec requirement maps to a task.

| Spec requirement | Task |
| --- | --- |
| `prompts_enabled` on `RoomRow` (type surfacing) | Task 1 |
| Mode banner above Round timing in host settings panel | Task 3, Step 4 |
| Two cards: "With prompts" + "No prompt — free write" | Task 3, Step 4 |
| Card click → PATCH `/api/rooms/[code]/settings` with `{ promptsEnabled }` | Task 3, Step 3 |
| Disabled-while-saving + alert on failure | Task 3, Steps 1, 3, 4 |
| Host-only visibility (no separate guard — lives inside existing `me?.isHost &&` block) | Task 3, Step 4 (insert inside the host gate) |
| `prompts_enabled === undefined` treated as `true` (no flicker) | Task 3, Step 2 + Task 4, Step 1 |
| Editor seed bar branches on `room.prompts_enabled` | Task 4, Step 1 |
| Tips block (3 bullets) shared between branches | Task 4, Step 1 |
| Acceptance criteria 1-5 from spec | Task 5 covers via manual smoke test |

**Placeholder scan:** No "TBD" / "TODO" / "add appropriate" / "handle edge cases" — every step shows the actual code or command.

**Type consistency:** Property names match across tasks:
- `prompts_enabled` (snake_case) is the DB column and type field (Task 1) and is consulted in the editor (Task 4) and lobby (Task 3).
- `promptsEnabled` (camelCase) is the API body field (Task 3, Step 3) and the local UI derivation name (Task 3, Step 2) — matches the existing `PATCH /api/rooms/[code]/settings` body shape in `app/api/rooms/[code]/settings/route.ts:44`.
- CSS classes (`modeBanner`, `modeCard`, `modeCardSelected`, `modeCardTitle`, `modeCardSub`) defined in Task 2 are referenced by exactly those names in Task 3, Step 4.
- `savingMode` is declared in Task 3, Step 1 and used in Steps 3 + 4 of the same task.
- `handleModeChange` is defined in Task 3, Step 3 and called from Task 3, Step 4.
