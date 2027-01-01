# AGENTS.md

Binding instructions for every session in this repo.

## Code

- **Libraries:** always search pub.dev before hand-rolling. Prefer a big, popular package when it genuinely fills the need, reduces hand-written code, or improves robustness. If unsure, ask.
- Minimal changes only: every changed line traces to the current task. No drive-by refactors.
- **Brand mark:** `assets/branding/logo_mark.svg` is the only logo SVG. Read `assets/branding/README.md` and `DESIGN.md` before editing it.

## Build and verification

- **Always build for release:** `task build:apk` runs `flutter build apk --release --split-per-abi`, and `task run` runs `flutter run --release`. The owner judges speed on release builds.
- **Always build per ABI.** Never produce or install a fat APK.
- **No emulator, ever.** The agent never launches or connects to an emulator. The user tests on their own Android device. State what to install and check, then wait.
- Agent verification: `task check` runs format check, static analysis and host tests (`task analyze`, `task test`, `task format:check` individually). `task analyze` must be clean before any commit.
- **TDD:** production code only lands with a test that was watched failing first.
- Judge UI with a scratch golden PNG at 2x DPR using real fonts, then read it back. No browser or emulator. `scratch/` is gitignored but still linted by `task analyze`.
- `scratch/` is the local working area. Nothing in it is committed.
- Everything in this repo is written for it. No code, config or assets from elsewhere may be copied in. Read, model and write our own.
- **`.env` is never read by an agent.** It holds local credentials. Source it in scripts, never open or print it.
- `android:allowBackup` is `false`.
- CI calls reusable `ahobsonsayers/github-workflows@main` workflows. The build workflow derives the app version from the checked-out commit or tag. Callers pass only `release-name`, not a version input.

## Git

- **Never commit, push, merge or rebase unless the user asks for it in that message.** Present work done, then ask.

## Reviews

A review in this repo runs under the `review-code` skill. Its rules bind here:

- **Two fix rounds, then stop.** A third round needs the owner to raise the budget.
- **A re-review covers only the files that changed in that round**, never the whole tree.
- **Absence claims need a check.** "X is never called / missing / dead" is not a finding until a grep or a test shows it.
- **Nits are listed once**, in the final message. They never trigger a round.
