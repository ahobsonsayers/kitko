# geocache

An unofficial Android geocaching client: sign in to geocaching.com once, then see the caches around you as pins on a map.

Early milestone (M1): web login + nearby-caches map. Not affiliated with or endorsed by Groundspeak, Inc.

## What it does

- Logs you in on the real geocaching.com website in a WebView (the session cookies and the WebView's User-Agent are captured into secure storage as soon as the site confirms the sign-in, and the login screen closes itself).
- Shows a map (`flutter_map` vector tiles with OpenFreeMap) with a pin for each cache the site returns for the visible area.
- Tapping a pin shows the cache's name, type and distance.
- When your session expires, the app routes back to the welcome screen, where the "Log in to Geocaching" button opens the login screen with the website WebView.

No premium membership is required; premium-only caches appear like any other cache, without a marker.

## Running

Android only. Connect a device, then use the [Taskfile](Taskfile.yaml) tasks:

```sh
task run          # install and launch on the connected device
task analyze      # static analysis
task test         # host tests (fixtures only, no device)
task format
task build:apk
```

Tests can also be run directly with `flutter test`.

## Development

House rules live in [AGENTS.md](AGENTS.md) — read them before changing anything.
