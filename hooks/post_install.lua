-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Moves the command-line tools into cmdline-tools/<version>, where they
-- expect to be, and installs the packages the options name that the SDK
-- lacks. mise runs this hook for a new install, and again on an existing one
-- whenever MiseInstallSatisfied finds a package missing.
function PLUGIN:PostInstall(ctx)
    local log = require("log")
    local sdk = require("sdk")
    local root, version = ctx.rootPath, ctx.runtimeVersion
    sdk.place_tools(root, version)
    local missing = sdk.missing(root, sdk.requested(ctx.options))
    if #missing > 0 then
        log.info("installing " .. table.concat(missing, ", "))
        sdk.install_packages(root, version, missing)
    end
end
