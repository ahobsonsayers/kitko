# AGENTS.md

Binding instructions for every session in this repo.

## Code

- **Brand mark:** `assets/branding/logo_mark.svg` is the only logo SVG. Read `assets/branding/README.md` and `DESIGN.md` before editing it.
- **Project docs:** `DESIGN.md` is the design system and `PRODUCT.md` holds the hard product constraints.

## Build and verification

- **Always build for release:** `task build:apk` runs `flutter build apk --release --split-per-abi`, and `task run` runs `flutter run --release`. Release builds need the local signing files (setup in `CONTRIBUTING.md`). The owner judges speed on release builds.
- **Always build per ABI.** Never produce or install a fat APK.
- Agent verification: `task check` runs format check, static analysis and host tests. Run `task analyze`, `task test` or `task format:check` on their own. One test: `flutter test test/<name>_test.dart`. `task analyze` must be clean before any commit.
- Judge UI with a scratch golden PNG at 2x DPR using real fonts, then read it back. No browser. `scratch/` is still linted by `task analyze`.
- Tests run on the host with fixtures and fakes only, never the live site or a device.
- `scratch/` and `docs/` are gitignored local working areas. Nothing in them is committed.
- **Never read or print `.env` or `android/key.properties`.** They hold local credentials. Source `.env` in scripts.
- `android:allowBackup` is `false`.
- CI calls reusable `ahobsonsayers/github-workflows@main` workflows. The build workflow derives the app version from the checked-out commit or tag. Callers pass only `release-name`, not a version input.
