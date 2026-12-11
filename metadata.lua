-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- A mise tool plugin that installs Android SDK packages into user-named
-- bundles using a pinned internal version of Google's command-line tools.
PLUGIN = {
    name = "android-sdk",
    version = "2.0.0",
    description = "Install Android SDK packages in user-named bundles",
    homepage = "https://github.com/omergoktas/mise-android-sdk",
    license = "MIT",
    -- PreInstall returns no URL: PostInstall downloads and verifies the pinned
    -- command-line tools and SDK packages itself, so `mise install --locked`
    -- needs no URL in mise.lock.
    downloads = false,
}
