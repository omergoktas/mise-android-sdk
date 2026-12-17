-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Reports whether the bundle holds the pinned standalone Android CLI (with
-- intact SHA-256), its launcher, and every package requested in
-- options.packages, from disk alone with no network. When not, mise runs
-- PostInstall again on the same bundle to repair or add only what lacks.
function PLUGIN:MiseInstallSatisfied(ctx)
    local sdk = require("sdk")
    local ok, result = pcall(function()
        if not sdk.has_cli(ctx.path) then
            return {
                satisfied = false,
                reason = "Android CLI " .. sdk.cli_version .. " is missing or modified",
            }
        end
        if not sdk.has_launcher(ctx.path) then
            return {
                satisfied = false,
                reason = "android launcher is missing or out of date",
            }
        end
        local requested = sdk.requested(ctx.options)
        local missing = sdk.missing(ctx.path, requested)
        if #missing > 0 then
            return { satisfied = false, reason = "missing " .. table.concat(missing, ", ") }
        end
        if not sdk.marked(ctx.path, ctx.options, requested) then
            return { satisfied = false, reason = "the packages this entry names have changed" }
        end
        local due = sdk.due_removals(ctx.path, ctx.options, requested)
        if #due > 0 then
            return { satisfied = false, reason = "retrying the removal of " .. table.concat(due, ", ") }
        end
        return { satisfied = true }
    end)
    if not ok then
        -- mise treats a throwing MiseInstallSatisfied hook as satisfied, so
        -- hand invalid options to PostInstall to fail the install cleanly.
        return { satisfied = false, reason = tostring(result) }
    end
    return result
end
