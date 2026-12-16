-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Ensures the pinned command-line tools are installed in the bundle (removing
-- any older courier version) and installs every package requested in
-- options.packages that the bundle currently lacks.
function PLUGIN:PostInstall(ctx)
    local log = require("log")
    local sdk = require("sdk")
    local root = ctx.rootPath
    sdk.ensure_cmdline_tools(root)
    sdk.write_launcher(root)
    local requested = sdk.requested(ctx.options)
    local claim = sdk.claim(root, ctx.options, requested)
    local missing = sdk.missing(root, requested)
    if #missing > 0 then
        log.info("installing " .. table.concat(missing, ", "))
        local ok, err = pcall(sdk.install_packages, root, missing)
        if not ok then
            sdk.abandon(claim)
            error(err, 0)
        end
    end
    sdk.release(root, claim)
end
