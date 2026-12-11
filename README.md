# mise-android-sdk

A [mise](https://mise.jdx.dev) tool plugin that installs Android SDK packages into user-named bundles using a pinned internal version of Google's command-line tools. Configurations that name the same bundle (such as `version = "pool"`) share one SDK directory and accumulate packages on demand; naming a separate bundle isolates its SDK so `mise prune` can reclaim it as a unit.

## Use

```toml
[plugins]
android-sdk = "https://github.com/omergoktas/mise-android-sdk/archive/<full commit SHA>.zip"

[tools.android-sdk]
version = "pool"
packages = [
  { name = "platform", version = "37.0" },
  { name = "build-tools", version = "36.0.0" },
  { name = "ndk", version = "30.0.16248370" },
  { name = "platform-tools" },
  { name = "emulator", images = [{ version = "37.0", tag = "google_apis" }] },
]
```

Pin the plugin by a full commit SHA, as above, so every machine runs the same plugin code; `mise.lock` records the bundle name alone. The archive URL needs no git on the machine, which a `#<commit>` git URL does. mise keeps an installed plugin when its URL changes, so after moving the pin, run `mise plugins install --force android-sdk <new URL>` on each machine.

The tool fits a task's own `tools` as well as `[tools]`. Because every configuration uses the same `packages` option key, a task's `packages` replaces an outer `[tools.android-sdk]`'s `packages` cleanly instead of merging with it.

## Version (Bundle Name)

`version` is any safe bundle name you choose (letters, digits, `.`, `-`, `_`; default `"pool"`). Same bundle name shares one directory (`$ANDROID_SDK_ROOT`); different bundle names get separate directories that `mise prune` removes when no project references them.

## Options

- **`packages`:** list of package tables:
  - `{ name = "platform", version = "37.0" }` -> `platforms;android-37.0`
  - `{ name = "build-tools", version = "36.0.0" }` -> `build-tools;36.0.0`
  - `{ name = "ndk", version = "30.0.16248370" }` -> `ndk;30.0.16248370`
  - `{ name = "platform-tools" }` -> `platform-tools`
  - `{ name = "emulator", images = [{ version = "37.0", tag = "google_apis", abi = "<optional>" }] }` -> `emulator` plus each `system-images;android-<version>;<tag>;<abi>`. When `abi` is omitted, it defaults to the host CPU (`arm64-v8a` on ARM64, `x86_64` on AMD64).
  - `{ name = "system-images", version = "37.0", tag = "google_apis", abi = "<optional>" }` -> standalone system image without `emulator`.
  - Generic fallback: `{ name = "<pkg>", version = "<v>" }` -> `<pkg>;<v>`, or `{ name = "<pkg>" }` -> `<pkg>`.

## How It Installs

- **Command-line tools:** the plugin embeds a pinned version of Google's command-line tools (`23.0`) with the exact archive URLs and SHA-1 digests from `repository2-3.xml`, installs it into `<bundle>/cmdline-tools/<ver>`, and automatically removes older `cmdline-tools/<old-ver>` folders when the plugin updates its pin without disturbing installed SDK packages.
- **SDK packages:** the command-line tools' `android` program installs missing packages with `android --no-metrics --sdk=<bundle> sdk install <packages>`, accepting licenses automatically.
- **Repair:** whenever mise checks whether the bundle satisfies a config, the plugin verifies the pinned command-line tools and every requested package's `package.xml` from disk with no network. Anything missing is added in place; existing SDK packages are never deleted. `mise uninstall android-sdk@<bundle>` removes the whole bundle.

## What It Hands On

- **`ANDROID_SDK_ROOT` and `ANDROID_HOME`:** the bundle directory.
- **`ANDROID_NDK_ROOT`:** the first `ndk;<version>` package's folder when requested in `packages`.
- **`PATH`:** `cmdline-tools/<ver>/bin`, plus `platform-tools` and `emulator` when present in the bundle.

All environment paths use forward slashes on every system.

## Platform Limits

- Linux: Google ships the Android command-line tools and SDK packages for x86-64 only; Linux ARM64 fails with an error before downloading.
- Windows ARM64: `platform-tools`, `platforms`, `build-tools`, and `ndk` install and run under emulation, while `emulator` is x86-64 only and fails with an error if requested on Windows ARM64. Use disjoint `[[tools.android-sdk]]` entries with mise's `os` filter to request `emulator` only on `["macos", "linux/x64", "windows/x64"]`.

## Requirements

mise 2026.12.2 or newer, on Linux, macOS or Windows.

## License

MIT
