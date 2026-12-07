# Code Telephone contributor guide

Code Telephone is a multiplayer game. Players write Python, describe another player's code, then reconstruct code from a description. At reveal, the room can trace each chain through the rounds.

## Working in this repository

- Run `git status --short --branch` before editing. Use a `codex/<short-description>` branch and preserve unrelated changes. The team reviews changes through GitHub pull requests.
- For a substantial feature, agree on a plan and save it in [the plans directory](docs/superpowers/plans/). List the slices in implementation order. Identify any new dependencies, API contracts, or migrations before changing them.
- Work on one independently verifiable slice at a time. Aim for 100–200 changed source lines, excluding tests, documentation, and lockfiles. Explain a larger slice up front if splitting it would leave a broken build or a partially applied data change.
- After **each slice**, stage its changes for the user. Stage individual hunks when a file also contains unrelated edits. Verify the staged diff, report the checks and user-visible effect, give the suggested commit command, and pause for review.
- Commit, push, or deploy only when the user explicitly requests that action. Deployment authorization applies to the named environment.
- Use the user's configured Git identity for requested commits. Never add assistant co-author attribution, including a `Co-authored-by` trailer, to commits or suggested commit messages.

## Priorities and handoffs

- Focus feature work on chain integrity, concurrent turns, and reconnecting players. For each significant decision, record the player problem, the alternative considered, the cost of the choice, and a test or observation that would change the decision. Label fixture results and production measurements separately.
- Check the account's five-hour Codex usage before substantial work, during long slices, and at review. At 10% remaining or lower, write a handoff and a separate copy-ready prompt in [the handoffs directory](docs/superpowers/handoffs/). Use the five-hour window's reset timestamp in both filenames so later checks reuse the pair.
- In the handoff, record the branch, staged and unstaged changes, design tradeoffs, checks actually run, unresolved issues, and the next review slice. In the prompt, link the handoff and tell the next agent which task and verification to start with. Stage both files and share their paths with the user.

## Where to look

| Question | Start here |
| --- | --- |
| How do I run the app and set up the database? | [README](README.md), [environment template](.env.example), [Compose configuration](docker-compose.yml) |
| What are the game rules and implemented features? | [Project briefing](docs/project-briefing.md), [build status](docs/build-status.md), [game code](lib/game/), [SQL migrations](sql/) |
| What does a browser request and what does the server return? | [API handlers and route tests](app/api/), [session implementation](lib/auth/session.ts), [live room hook](lib/realtime/useRoom.ts) |
| How should a game screen look and behave? | [UI design guide](docs/ui-design.md), [theme tokens](app/globals.css), [components](components/) |
| How do I verify multiplayer behaviour? | [Three-player browser test](tests/e2e/full-chain.spec.ts), [Playwright configuration](playwright.config.ts) |

Use the code, applied migrations, and tests to check descriptions in older docs. Update the affected guide when a contract, setup step, or user-visible rule changes. Record planned work in the feature plan.

## Current stack and commands

Next.js 16 serves the React screens and 12 HTTP handlers. Supabase PostgreSQL holds rooms, players, submissions, and prompts. The browser reads room data and subscribes through Supabase Realtime. Game writes run through server-side handlers and database procedures. The signed `ct_player` cookie carries the player and room IDs.

Run these commands from the repository root. Use the Node version supported by the lockfile dependencies. For local Next.js development, copy the environment template to `.env.local` and fill in a development database and signing secret. The current Compose setup reads `.env`.

| Task | Command |
| --- | --- |
| Install locked dependencies | `npm ci` |
| Start the local app | `npm run dev` |
| Run the Vitest suite | `npm test` |
| Lint and build | `npm run lint` then `npm run build` |
| Install the Playwright browser | `npm run test:e2e:install` |
| Run the multiplayer smoke test against a configured development database | `npm run test:e2e` |
| Start the Rust service with an exported `DATABASE_URL` | `cargo run --locked --manifest-path backend/Cargo.toml` |
| Check Rust formatting and lint | `cargo fmt --manifest-path backend/Cargo.toml --check` then `cargo clippy --manifest-path backend/Cargo.toml --locked --all-targets -- -D warnings` |
| Test Rust migration startup, restart, and database recovery with Docker | `bash backend/tests/readiness.sh` |
| Check the Rust fresh schema and prompt seeds with Docker | `bash backend/tests/schema.sh` |

The [approved migration plan](docs/superpowers/plans/2026-12-06-rust-backend-vite.md) moves the API, game rules, and live updates to Rust and retains PostgreSQL. Verify the existing screens against Rust before switching the frontend to Vite. Update this command table as the toolchains land.

## Editing and verification

- Match the surrounding JS, JSX, or TypeScript. Use game terms such as `seatIndex` and `chainIndex` consistently. Document decisions that are easy to reverse by accident, such as counting inactive seats when rotating a chain.
- Reuse the existing components, CSS Modules, and theme tokens. Keep drafts local to the browser and treat persisted room state as authoritative for gameplay and navigation.
- Validate request input at the HTTP boundary. Use the signed session for identity, enforce room membership and host permissions on the server, and keep signing secrets and database credentials out of browser code and logs.
- Append a migration when the schema or a deployed procedure changes. Use bound parameters, keep related writes atomic, and publish changes after commit. Preserve previously submitted turns when changing how players leave an active game.
- Run focused tests first. For an API change, check the handler, its screen callers, and the multiplayer path it affects. Run the relevant lint and build checks, inspect the diff, and run `git diff --check`. For a documentation-only slice, verify links, commands, and claims against the repository.
