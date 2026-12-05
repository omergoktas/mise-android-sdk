# mise-android-sdk

A [mise](https://mise.jdx.dev) tool plugin that installs an Android SDK: Google's command-line tools of a version, and in the same SDK folder the packages its options name, such as a platform, the build-tools and the NDK, since Gradle and the NDK's users expect them all in one SDK. A package is installed when a tool entry first asks for it, and stays: entries that ask for different packages share one SDK, which gains what each lacks.

## Use

```toml
[plugins]
android-sdk = "https://github.com/omergoktas/mise-android-sdk/archive/<full commit SHA>.zip"

[tools]
android-sdk = { version = "23.0", packages = ["platforms;android-37.0", "build-tools;36.0.0", "ndk;30.0.16248370"] }
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force android-sdk <new URL>` on each machine. The version is that of Google's command-line tools; `mise ls-remote android-sdk` lists them. The tool fits a task's own `tools` as well as `[tools]`.

## Options

- **`packages`:** the SDK packages to install, by the paths Google's SDK manager uses, such as `platforms;android-37.0`, `build-tools;36.0.0`, `ndk;30.0.16248370`, `platform-tools` or `cmake;4.1.2`; a list, or one string of paths separated by spaces or commas.

## How It Installs

- **The command-line tools:** the plugin reads Google's list of SDK packages, `repository2-3.xml`, and hands mise the archive of the version for this system with the SHA-1 Google publishes for it, which is all Google publishes. mise downloads it, checks it and records its address and checksum in `mise.lock`, for every platform. The tools then go into `cmdline-tools/<version>`, where they expect to find themselves.
- **The packages:** the command-line tools' own `android` program installs them, with `android --no-metrics --sdk=<SDK> sdk install <packages>`. It accepts the packages' licenses itself and asks nothing, and `--no-metrics` keeps it from reporting its use to Google.
- **Repair:** whenever mise decides whether the tool needs installing, the plugin checks each package's folder, its path with each `;` as a folder, such as `ndk/30.0.16248370`, for the `package.xml` that Google's tools write once a package is whole, with no network. When one is missing, mise runs the install step again on the same SDK, which adds just that. Nothing is ever removed: `mise uninstall android-sdk@<version>` removes the whole SDK.

## What It Hands On

- **`ANDROID_SDK_ROOT` and `ANDROID_HOME`:** the SDK's folder.
- **`ANDROID_NDK_ROOT`:** the first `ndk;<version>` package's folder, when the options name one.
- **`PATH`:** the command-line tools' `bin`, and the SDK's `platform-tools` and `emulator` folders when it has them; name `platform-tools` among the packages to get `adb`, and `emulator` to get the emulator. Google ships the emulator for macOS, and for Linux and Windows on x86-64 alone.

Each path has forward slashes on every system, which Gradle, CMake and Java take on Windows too.

## Limits

Google builds the `android` program, the NDK, the build-tools and the platform-tools for Linux only as x86-64 programs, so on Linux ARM64 the install stops with a message that says so before it tries any package. Each version of the command-line tools has an SDK folder of its own, so moving to another version installs every package again.

## Requirements

mise 2026.12.2 or newer, whose `cmd.exec` takes the `shell` option that the plugin starts its programs with, on Linux, macOS or Windows.

## License

MIT
