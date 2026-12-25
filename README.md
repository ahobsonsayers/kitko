<p align="center">
  <img src="assets/branding/logo_mark.svg" width="96" alt="Kitko">
</p>

<h1 align="center">Kitko</h1>

<p align="center">An unofficial Android geocaching client: sign in to geocaching.com once, then explore nearby caches on a map, open their details, and log finds from your phone.</p>

<p align="center">
  <a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22com.arranhs.kitko%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fahobsonsayers%2Fkitko%22%2C%22author%22%3A%22ahobsonsayers%22%2C%22name%22%3A%22Kitko%22%7D"><img src="https://raw.githubusercontent.com/ImranR98/Obtainium/main/assets/graphics/badge_obtainium.png" alt="Get it on Obtainium" height="80"></a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green.svg" alt="MIT license"></a>
</p>

Kitko uses the real geocaching.com account and website session. It is not affiliated with or endorsed by Groundspeak, Inc.

## Features

- Sign in on the real geocaching.com website in a WebView, with the session kept in secure storage.
- Map view built on OpenFreeMap vector tiles, with cache pins, clustering, filters, compass and locate controls.
- Map / List switch for browsing loaded caches, plus place search.
- Cache cards and details with descriptions, logs, images and Premium-only markers.
- Account tab with your Found, Did Not Find (DNF) and owned cache lists.
- Logging form for the log types the site offers, with rich text, dates, photos and trackables; logs can be edited.
- Light, dark and system themes, with map attribution and open source licences in the app.

## Screenshots

<p align="center">
  <img src="assets/screenshots/map.png" width="200" alt="Map view">
  <img src="assets/screenshots/cache-details.png" width="200" alt="Cache details">
  <img src="assets/screenshots/cache-list.png" width="200" alt="Cache list">
  <img src="assets/screenshots/log-form.png" width="200" alt="Log form">
</p>

## Requirements

- Android phone
- [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK
- [Task](https://taskfile.dev/installation/) for the tasks below

## Release signing

`task run`, `task build:apk`, and the release workflow need `android/key.properties`. Create a keystore once and keep it backed up:

```bash
keytool -genkeypair -v -keystore android/upload-keystore.jks \
  -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 \
  -alias upload
```

Create `android/key.properties` beside it:

```properties
storePassword=<your password>
keyPassword=<your password>
keyAlias=upload
storeFile=upload-keystore.jks
```

Do not commit either file. For GitHub Actions, set two repository secrets: `KEYSTORE_BASE64` to `base64 -w0 android/upload-keystore.jks` and `KEY_PROPERTIES` to the contents of `android/key.properties`.

## Running

Connect an Android device, then use the [Taskfile](Taskfile.yaml) tasks:

```sh
task run          # install and launch a release build on the connected device
task analyze      # static analysis
task test         # host tests (fixtures only, no device)
task format
task build:apk    # release APK split per ABI
```

Tests can also be run directly with `flutter test`.

## Development

House rules live in [AGENTS.md](AGENTS.md): read them before changing anything.
