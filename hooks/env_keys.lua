-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Exports the bundle directory as ANDROID_SDK_ROOT and ANDROID_HOME, the
-- requested NDK as ANDROID_NDK_ROOT (all with forward slashes), and puts the
-- command-line tools' bin directory plus existing platform-tools and emulator
-- directories on PATH.
function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local sdk = require("sdk")
    local root = sdk.plain(ctx.path)
    local keys = {
        { key = "ANDROID_SDK_ROOT", value = root },
        { key = "ANDROID_HOME", value = root },
    }
    local ok, packages = pcall(sdk.requested, ctx.options)
    for _, package in ipairs(ok and packages or {}) do
        if package:match("^ndk;") then
            keys[#keys + 1] = { key = "ANDROID_NDK_ROOT", value = sdk.plain(sdk.package_dir(ctx.path, package)) }
            break
        end
    end
    keys[#keys + 1] = { key = "PATH", value = sdk.launcher_dir(ctx.path) }
    keys[#keys + 1] = { key = "PATH", value = file.join_path(sdk.tools_dir(ctx.path), "bin") }
    for _, folder in ipairs({ "platform-tools", "emulator" }) do
        local path = file.join_path(ctx.path, folder)
        if file.exists(path) then
            keys[#keys + 1] = { key = "PATH", value = path }
        end
    end
    return keys
end
