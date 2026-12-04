-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Hands on the SDK as ANDROID_SDK_ROOT and ANDROID_HOME, the NDK the
-- options name as ANDROID_NDK_ROOT, each with forward slashes, and puts the
-- command-line tools' programs on PATH, and, when the SDK has them, those of
-- platform-tools, such as adb, and of the emulator.
function PLUGIN:EnvKeys(ctx)
    local file = require("file")
    local sdk = require("sdk")
    local root = sdk.plain(ctx.path)
    local keys = {
        { key = "ANDROID_SDK_ROOT", value = root },
        { key = "ANDROID_HOME", value = root },
    }
    for _, package in ipairs(sdk.requested(ctx.options)) do
        if package:match("^ndk;") then
            keys[#keys + 1] = { key = "ANDROID_NDK_ROOT", value = sdk.plain(sdk.package_dir(ctx.path, package)) }
            break
        end
    end
    keys[#keys + 1] = { key = "PATH", value = file.join_path(sdk.tools_dir(ctx.path, ctx.version), "bin") }
    for _, folder in ipairs({ "platform-tools", "emulator" }) do
        local path = file.join_path(ctx.path, folder)
        if file.exists(path) then
            keys[#keys + 1] = { key = "PATH", value = path }
        end
    end
    return keys
end
