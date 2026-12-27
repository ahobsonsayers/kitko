<p align="center">
  <img src="assets/branding/logo_mark.svg" width="240" alt="Kitko">
</p>

<h1>Kitko</h1>

<p>An unofficial Android geocaching client: sign in to geocaching.com once, then explore nearby caches on a map, open their details, and log finds from your phone.</p>

Kitko uses the real geocaching.com account and website session. It is not affiliated with or endorsed by Groundspeak, Inc.

<p align="center">
  <a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22com.arranhs.kitko%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fahobsonsayers%2Fkitko%22%2C%22author%22%3A%22ahobsonsayers%22%2C%22name%22%3A%22Kitko%22%7D"><img src="https://raw.githubusercontent.com/ImranR98/Obtainium/main/assets/graphics/badge_obtainium.png" alt="Get it on Obtainium" height="80"></a>
</p>

## Features

- **Find caches around you.** Browse nearby caches on a map with type-coloured pins and clustering, or switch to a list of what is loaded.
- **Narrow the search.** Filter by cache type, difficulty, terrain, status, found state and Premium-only, then search for a cache name, a place name or a GC or trackable code.
- **See what you are walking into.** Open a cache for its size, difficulty, terrain, owner, description, hint, recent logs, photos, waypoints, trackables and attributes.
- **Log finds in the field.** Post Found it, Didn't find it, Write note or Report a problem with rich text, a date, photos, a favourite point and trackables. Edit your logs later from the cache.
- **Keep track of your caching.** See your Found, Did Not Find and Owned caches in one place, and spot found caches on the map by their badge.
- **Use your existing account.** Sign in with geocaching.com and keep using the same account for browsing and logging.
- **Free and private.** No Premium membership is required. Premium-only caches stay clearly marked and locked for Basic accounts, and Kitko has no separate account, ads, analytics or tracking.

## Screenshots

<p align="center">
  <img src="assets/screenshots/map.png" width="240" alt="Map view">
  <img src="assets/screenshots/cache-details.png" width="240" alt="Cache details">
</p>
<p align="center">
  <img src="assets/screenshots/cache-list.png" width="240" alt="Cache list">
  <img src="assets/screenshots/log-form.png" width="240" alt="Log form">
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
