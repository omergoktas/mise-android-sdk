-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands mise no download: PostInstall installs the pinned command-line tools
-- and the requested SDK packages. Validates the bundle name so no path escapes
-- the install root.
function PLUGIN:PreInstall(ctx)
    local sdk = require("sdk")
    sdk.validate_bundle(ctx.version)
    return { version = ctx.version }
end
