# Contributing

## Getting started

You need:

- Android phone
- [Flutter](https://docs.flutter.dev/get-started/install) and the Android SDK
- [Task](https://taskfile.dev/installation/) for the tasks below

`task run` and `task build:apk` need a local signing key. Create one once and keep it backed up:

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

Do not commit either file.

## Running and testing

Connect an Android device, then use the [Taskfile](Taskfile.yaml) tasks:

```sh
task run          # install and launch a release build on the connected device
task analyze      # static analysis
task test         # host tests (fixtures only, no device)
task format
task build:apk    # release APK split per ABI
```

Tests can also be run directly with `flutter test`.

## Pull requests

Before opening a pull request, run:

```sh
task format
task analyze
task test
```

Keep changes focused. Describe what changed and how you tested it.

Read [AGENTS.md](AGENTS.md) before changing code. It has the house rules for this repo.
