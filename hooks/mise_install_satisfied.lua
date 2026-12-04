-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Reports whether the SDK holds the command-line tools and every package the
-- options name, whole, from their folders alone, with no network. When it does not,
-- mise runs PostInstall again on the same SDK, which adds just what is
-- missing.
function PLUGIN:MiseInstallSatisfied(ctx)
    local file = require("file")
    local sdk = require("sdk")
    if not file.exists(file.join_path(sdk.tools_dir(ctx.path, ctx.version), "bin")) then
        return { satisfied = false, reason = "the command-line tools are not in cmdline-tools/" .. ctx.version }
    end
    local missing = sdk.missing(ctx.path, sdk.requested(ctx.options))
    if #missing > 0 then
        return { satisfied = false, reason = "missing " .. table.concat(missing, ", ") }
    end
    return { satisfied = true }
end
