-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands mise the command-line tools' archive for the system it describes,
-- with the SHA-1 Google publishes for it: mise downloads it, checks it,
-- unpacks it into the install folder and records both in mise.lock. mise
-- also calls this hook for every other system while it locks.
function PLUGIN:PreInstall(ctx)
    local sdk = require("sdk")
    local archive = sdk.archive(sdk.index(), ctx.version)
    return { version = ctx.version, url = archive.url, sha1 = archive.sha1 }
end
