-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Exports the bundle directory as ANDROID_SDK_ROOT and ANDROID_HOME, the
-- android launcher as ANDROID_CLI_BIN, the requested NDK as ANDROID_NDK_ROOT,
-- and puts the android launcher plus any installed cmdline-tools,
-- platform-tools and emulator directories on PATH.
function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local sdk = require("sdk")
    local root = sdk.plain(ctx.path)
    local keys = {
        { key = "ANDROID_SDK_ROOT", value = root },
        { key = "ANDROID_HOME", value = root },
        { key = "ANDROID_CLI_BIN", value = sdk.launcher_path(ctx.path) },
    }
    local ok, packages = pcall(sdk.requested, ctx.options)
    local requested = ok and packages or {}
    for _, package in ipairs(requested) do
        if package:match("^ndk;") then
            keys[#keys + 1] = { key = "ANDROID_NDK_ROOT", value = sdk.plain(sdk.package_dir(ctx.path, package)) }
            break
        end
    end
    keys[#keys + 1] = { key = "PATH", value = sdk.launcher_dir(ctx.path) }
    local cmdline_bin = sdk.cmdline_tools_bin(ctx.path, requested)
    if cmdline_bin then
        keys[#keys + 1] = { key = "PATH", value = cmdline_bin }
    end
    for _, folder in ipairs({ "platform-tools", "emulator" }) do
        local path = file.join_path(ctx.path, folder)
        if file.exists(path) then
            keys[#keys + 1] = { key = "PATH", value = path }
        end
    end
    return keys
end
