# 28 May 2026: Vercel deployment and the free-write lobby control

The deployment and the lobby change were separate. Vercel served `ad1f28b`, the [host-controls release](2026-05-28-cleanup-and-host-controls-handoff.md). The two design documents and four frontend commits for free write were still local on `main` when this handoff was written.

## What reached production

The checkout linked to the new Vercel project `trainee-zeus-26t1-fork`, connected to the `0randa/trainee-zeus-26t1` repository. A deployment from `main` without `--prod` still landed on the production alias, `trainee-zeus-26t1-fork.vercel.app`. The previous alias, `trainee-zeus-26t1.vercel.app`, was not rechecked.

Eight environment variables were configured across Production, Preview and Development, including the then-dormant Gemini judging key. Vercel CLI 50.28.0 returned `git_branch_required` when setting a Preview variable; the deployment used Vercel's environment-variable API for that target. The game database already had migrations through 025. There was no migration for the lobby control.

The deployment build reported 6.5 seconds compiling and 4.2 seconds checking TypeScript. `GET /` returned 200 and `GET /api/me` without a session returned 401. Neither request exercised a game or the new toggle.

## What stayed local

The database already supported starting a room without seed prompts. The change let the host choose that mode and told the first writer what to do when no prompt was coming. The [design](../specs/2026-05-28-no-prompt-mode-design.md) and [implementation plan](../plans/2026-05-28-no-prompt-mode.md) preceded four commits: the room type (`b07458f`), lobby styles (`85c1959`), mode buttons (`6d8a03d`) and writing-screen copy (`b85e7a6`). The existing settings endpoint and room subscription were reused.

Each change was reviewed against the design and for code quality. The design and plan commits (`47c1c0a`, `4b951a0`) credit Claude Opus 4.7; the mode-button commit (`6d8a03d`) credits Claude Sonnet 4.6.

## Verification at handoff

- `npx tsc --noEmit` passed. Lint found no new issues in the changed code; existing warnings remained.
- `npm test` could not start Vitest on the local Node 18 installation. No unit-test pass was recorded.
- The [two-session check](../plans/2026-05-28-no-prompt-mode.md#two-session-acceptance-check) was still open: play both modes through reveal and check whether each chain's first entry matches the host's choice.

Two small issues were deferred: the editor header still said “write code that matches the prompt” during free write, and the lobby stylesheet had adjacent narrow-screen media queries. Neither was fixed as part of this release.
