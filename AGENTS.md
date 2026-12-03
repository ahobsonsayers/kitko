# AGENTS.md

Agent rules for this repo. Binding on every session working in it.

## Code

- **Libraries over hand-rolling, always.** If a pub.dev package does it, use it.
- Minimal changes only: every changed line traces to the current task. No drive-by refactors.

## Build

- **Always build per ABI**: `task build:apk` uses `--split-per-abi` (one APK per device
  architecture — ~85 MB arm64, ~65 MB armv7, ~72 MB x86_64 — instead of a ~190 MB fat
  APK). Never produce or install a fat APK.
- Debug builds only until the owner asks for a release build; `android:allowBackup` is
  `false` and the release signing config is not set up yet.

## Working area

- `scratch/` (gitignored) is a local working area for tests and experiments —
  **nothing in it is committed**.
- **Everything in this repo is written for it.** No code, config or assets from
  elsewhere may be copied in; read, model, and write our own.
- **`.env` is never read by an agent.** It holds local credentials; source it
  in scripts, never open or print it.

## Testing

- **No emulator, ever.** The agent never launches or connects to an emulator.
- All manual testing is done by the user on their own Android device. The agent states what to install and what to check, then waits for the result.
- Agent verification is limited to: `task analyze`, `task test` (host, fixtures only), `task format`.
- **Judge the UI yourself, not through the owner:** render the widget to a PNG from a scratch golden test (2× DPR, real fonts loaded) and read it back. No browser and no emulator; `scratch/` is gitignored but still linted by `task analyze`.
- TDD: production code only lands with a test that was watched failing first.
- `task analyze` must be clean before anything is committed.

## Git

- **Never commit, push, merge, or rebase unless the user asks for it in that message.** Present work done, then ask.

## Reviews

A review in this repo runs under the `review-code` skill. Its rules bind here:

- **Two fix rounds, then stop.** A third round needs the owner to raise the budget.
- **A re-review covers only the files that changed in that round**, never the whole tree.
- **Absence claims need a check.** "X is never called / missing / dead" is not a finding until a grep or a test shows it.
- **Nits are listed once**, in the final message. They never trigger a round.
- **Decisions here are settled.** The rulings below and the ones in the plan ledger are not re-raised by a reviewer.

The ledger for this milestone is `.superpowers/sdd/2026-11-02-geocache-map-mvp/progress.md`. It records what was already ruled on, including the `.gitignore` and the working-area rulings. Read it before reviewing.

## Task commands

- `task run` — run on the user's connected device
- `task analyze` / `task test` / `task format`
- `task build:apk`
