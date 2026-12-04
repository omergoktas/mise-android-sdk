-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Lists the released versions of Google's command-line tools, newest first.
function PLUGIN:Available(ctx)
    local sdk = require("sdk")
    local result = {}
    for _, version in ipairs(sdk.versions(sdk.index())) do
        table.insert(result, { version = version })
    end
    return result
end
