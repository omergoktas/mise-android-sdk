-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Tool versions are user-chosen bundle names (such as "pool"), not SDK or CLI
-- versions; "pool" is the default bundle name.
function PLUGIN:Available(_ctx)
    return { { version = "pool" } }
end
