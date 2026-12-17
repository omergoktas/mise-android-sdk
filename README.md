# mise-android-sdk

A [mise](https://mise.jdx.dev) tool plugin that installs Android SDK packages into user-named bundles using a pinned standalone copy of Google's Android CLI. Configurations that name the same bundle (such as `version = "pool"`) share one SDK directory and accumulate packages on demand; naming a separate bundle isolates its SDK so `mise prune` can reclaim it as a unit.

## Use

```toml
[plugins]
android-sdk = "https://github.com/omergoktas/mise-android-sdk/archive/<full commit SHA>.zip"

[tools.android-sdk]
version = "pool"
owner = "myapp"
packages = [
  "platforms;android-37.0",
  "build-tools;36.0.0",
  "ndk;30.0.16248370",
  "cmdline-tools;23.0",
  "platform-tools",
  "emulator",
  "system-images;android-37.0;google_apis;arm64-v8a",
]
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records the bundle name alone. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force android-sdk <new URL>` on each machine.

The tool fits a task's own `tools` as well as `[tools]`. Because every configuration uses the same `packages` option key, a task's `packages` replaces an outer `[tools.android-sdk]`'s `packages` cleanly instead of merging with it.

## Version (Bundle Name)

`version` is any safe bundle name you choose (letters, digits, `.`, `-`, `_`; default `"pool"`). Same bundle name shares one directory (`$ANDROID_SDK_ROOT`); different bundle names get separate directories that `mise prune` removes when no project references them.

## Options

- **`packages`:** the SDK packages to install, by the paths Google's SDK manager uses, such as `platforms;android-37.0`, `build-tools;36.0.0`, `ndk;30.0.16248370`, `cmdline-tools;23.0`, `platform-tools`, `emulator`, `system-images;android-37.0;google_apis;arm64-v8a` or `cmake;4.1.2`; a list, or one string of paths separated by spaces or commas. `cmdline-tools;<version>` is optional — request it only when you need its legacy tools (`sdkmanager`, `avdmanager`, `apkanalyzer`) or an IDE expects `<sdk>/cmdline-tools/<version>`. A system image's path names its ABI, so give each CPU its own entry with mise's `os` filter, such as `os = ["macos/arm64"]` for `arm64-v8a`.
- **`owner`:** a name for the config, such as `"yastik"`, of letters, digits, `.`, `-` or `_`, which lets the plugin remove the packages the config stops naming ("Removal" below). mise tells a plugin nothing about which config asks, so give each config its own owner; entries that share an owner on one machine must name the same packages, or each would remove the other's. `owner = ""` means no owner. A task's `tools` entry takes the options it does not set from an outer `[tools.android-sdk]` entry, `owner` included, so a task under an entry with an owner, such as one in the global mise file, needs an `owner` of its own, or `owner = ""`; without one it would replace that owner's mark and remove its packages.

## How It Installs

- **Android CLI:** the plugin pins a standalone version of Google's Android CLI (`1.1.17205650`) by exact URL and SHA-256 digest per platform, installs it into `<bundle>/cli/<ver>`, and removes older `cli/<old-ver>` folders when the pin moves without disturbing installed SDK packages. It never installs `cmdline-tools` on its own and never downloads Google's unpinned Android CLI into `~/.android/bin/`.
- **SDK packages:** the pinned Android CLI installs missing packages with `android-cli --no-metrics --sdk=<bundle> sdk install <packages>` (with `BAZEL_TEST=1` set for `android-cli` alone to suppress its background update banner), accepting licenses automatically.
- **Launcher:** writes `launcher/android` on macOS and Linux, and both `launcher/android.cmd` (for `cmd.exe`, PowerShell, `niubash`, and mise shims) and `launcher/android` (for Git Bash / MSYS2) on Windows. The launcher runs the pinned CLI with `BAZEL_TEST=1` and refuses `android update` so the pinned binary is not overwritten in place.
- **Repair:** whenever mise checks whether the bundle satisfies a config, the plugin verifies the pinned Android CLI's SHA-256, the launcher scripts, and every requested package's `package.xml` from disk with no network. Anything missing or modified is restored in place. `mise uninstall android-sdk@<bundle>` removes the whole bundle.
- **Removal:** the plugin keeps a mark for each entry in `<bundle>/.mise-android-sdk/`, the packages it names. When an entry with an `owner` names other packages than its mark, the plugin installs what is new, then removes with `android sdk remove` each package the old mark named and no mark names any more. A package it could not remove, such as one whose files another program holds open on Windows, stays in the mark as pending, and the first install check of that owner an hour or more later tries again; a retry that fails waits another hour, and never fails the install. An entry without an `owner` never removes anything, and its mark keeps its packages for good, unless its first install failed, which leaves no mark. A package no mark ever named, such as one Gradle installed, is never removed. mise runs this check for `mise install`, `mise exec` and `mise run` of a task whose `tools` name the SDK, never for an activated shell, a shim or `mise env`.

## What It Hands On

- **`ANDROID_SDK_ROOT` and `ANDROID_HOME`:** the bundle directory (with forward slashes on every system).
- **`ANDROID_CLI_BIN`:** the bundle's `launcher/android` (`launcher\android.cmd` on Windows), so Google's opt-in `sdkmanager` script delegates to the pinned CLI launcher instead of Google's unpinned starter.
- **`ANDROID_NDK_ROOT`:** the first `ndk;<version>` package's folder when requested in `packages` (with forward slashes on every system).
- **`PATH`:** `launcher` (wrapping `android`), plus `cmdline-tools/<ver>/bin`, `platform-tools`, and `emulator` when present in the bundle.

## Platform Limits

- Linux: Google ships Android's SDK packages for x86-64 only; Linux ARM64 fails with an error before downloading.
- Windows ARM64: the Android CLI, `cmdline-tools`, `platform-tools`, `platforms`, `build-tools`, and `ndk` install and run under x86-64 emulation, while `emulator` is x86-64 only and fails with an error if requested on Windows ARM64. Use disjoint `[[tools.android-sdk]]` entries with mise's `os` filter to request `emulator` only on `["macos", "linux/x64", "windows/x64"]`.

## Requirements

mise 2026.12.2 or newer, on Linux, macOS or Windows.

## License

MIT
