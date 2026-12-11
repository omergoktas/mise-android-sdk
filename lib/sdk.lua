-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Pinned command-line tools courier, structured package resolution, SDK layout,
-- and installation helpers shared by the hooks.

local archiver = require("archiver")
local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local http = require("http")
local log = require("log")

local M = {}

M.repository = "https://dl.google.com/android/repository/"
M.cmdline_tools_version = "23.0"

-- Exact archives and SHA-1 digests published by Google in repository2-3.xml
-- for cmdline-tools;23.0 (Google publishes SHA-1 alone). Windows ARM64 uses
-- the Windows x64 archive, which runs under emulation; Linux has x86-64 alone.
local cmdline_tools_archives = {
    ["linux-amd64"] = {
        name = "commandlinetools-linux-16111833_latest.zip",
        sha1 = "e025545c62a8e64c7559119566a569fb1dec5f60",
    },
    ["darwin-amd64"] = {
        name = "commandlinetools-mac_x86_64-16111833_latest.zip",
        sha1 = "112cf9618794a997ff273537d55bee02c22abffe",
    },
    ["darwin-arm64"] = {
        name = "commandlinetools-mac_arm64-16111833_latest.zip",
        sha1 = "ad03dc49bfacfd52c110b14104ea548b8a07e830",
    },
    ["windows-amd64"] = {
        name = "commandlinetools-win-16111833_latest.zip",
        sha1 = "57d04f2d75eb8e8fffc5000a987e5de4b5a63e9d",
    },
    ["windows-arm64"] = {
        name = "commandlinetools-win-16111833_latest.zip",
        sha1 = "57d04f2d75eb8e8fffc5000a987e5de4b5a63e9d",
    },
}

function M.validate_bundle(name)
    if
        type(name) ~= "string"
        or name == ""
        or name == "."
        or name:find("..", 1, true)
        or not name:match("^[%w%.%-_]+$")
    then
        error("invalid android-sdk bundle name '" .. tostring(name) .. "' (use letters, digits, '.', '-' or '_')", 0)
    end
    return name
end

local function require_non_empty(value, label)
    if type(value) ~= "string" or value == "" then
        error(label .. " must be a non-empty string", 0)
    end
    return value
end

local function api_segment(version, label)
    local v = require_non_empty(version, label)
    if v:sub(1, 8) == "android-" then
        return v
    end
    return "android-" .. v
end

local function default_abi()
    if RUNTIME.archType == "arm64" then
        return "arm64-v8a"
    elseif RUNTIME.archType == "amd64" then
        return "x86_64"
    end
    error("cannot infer Android system-image ABI for architecture '" .. tostring(RUNTIME.archType) .. "'", 0)
end

local function format_system_image(spec, label)
    if type(spec) ~= "table" then
        error(label .. " must be a table with version and tag fields", 0)
    end
    local api = api_segment(spec.version, label .. ".version")
    local tag = require_non_empty(spec.tag, label .. ".tag")
    local abi = spec.abi ~= nil and require_non_empty(spec.abi, label .. ".abi") or default_abi()
    return "system-images;" .. api .. ";" .. tag .. ";" .. abi
end

-- Resolves structured options.packages entries into deduplicated Google SDK
-- package paths, preserving order:
--   { name = "platform", version = "37.0" }               -> "platforms;android-37.0"
--   { name = "build-tools", version = "36.0.0" }          -> "build-tools;36.0.0"
--   { name = "ndk", version = "30.0.16248370" }           -> "ndk;30.0.16248370"
--   { name = "platform-tools" }                           -> "platform-tools"
--   { name = "emulator", images = [{ version, tag, abi }] }
--                                                         -> "emulator", "system-images;..."
--   { name = "system-images", version, tag, abi }         -> "system-images;..."
--   { name = "<other>", version = "<v>" }                 -> "<other>;<v>" (or "<other>")
function M.requested(options)
    local raw = options and options.packages
    if raw == nil then
        return {}
    end
    if type(raw) ~= "table" then
        error('the android-sdk "packages" option must be a list of package tables', 0)
    end
    local result, seen = {}, {}
    local function add(pkg)
        if not seen[pkg] then
            seen[pkg] = true
            table.insert(result, pkg)
        end
    end

    for index, entry in ipairs(raw) do
        local label = "packages[" .. index .. "]"
        if type(entry) ~= "table" or type(entry.name) ~= "string" or entry.name == "" then
            error(label .. ' must be a table with a "name" field', 0)
        end
        local name = entry.name
        if name == "platform" or name == "platforms" then
            add("platforms;" .. api_segment(entry.version, label .. ".version"))
        elseif name == "build-tools" or name == "ndk" then
            add(name .. ";" .. require_non_empty(entry.version, label .. ".version"))
        elseif name == "platform-tools" then
            add("platform-tools")
        elseif name == "emulator" then
            add("emulator")
            if entry.images ~= nil then
                if type(entry.images) ~= "table" then
                    error(label .. ".images must be a list of image tables", 0)
                end
                for img_index, img in ipairs(entry.images) do
                    add(format_system_image(img, label .. ".images[" .. img_index .. "]"))
                end
            end
        elseif name == "system-images" then
            add(format_system_image(entry, label))
        else
            if entry.version ~= nil then
                add(name .. ";" .. require_non_empty(entry.version, label .. ".version"))
            else
                add(name)
            end
        end
    end

    return result
end

-- The folder a package lies in inside the SDK: its path with each ; as a
-- folder, as Google's tools lay it out, such as ndk/30.0.16248370.
function M.package_dir(root, package)
    local path = root
    for part in package:gmatch("[^;]+") do
        path = file.join_path(path, part)
    end
    return path
end

-- Whether a package is installed whole: Google's tools write its package.xml
-- once it is, so a package cut off half-way does not count.
local function installed(folder)
    return file.exists(file.join_path(folder, "package.xml"))
end

function M.missing(root, list)
    local result = {}
    for _, package in ipairs(list) do
        if not installed(M.package_dir(root, package)) then
            table.insert(result, package)
        end
    end
    return result
end

function M.tools_dir(root)
    return file.join_path(root, "cmdline-tools", M.cmdline_tools_version)
end

function M.has_cmdline_tools(root)
    return file.exists(file.join_path(M.tools_dir(root), "bin"))
end

local function prune_old_cmdline_tools(root)
    local parent = file.join_path(root, "cmdline-tools")
    if not file.exists(parent) then
        return
    end
    for _, entry in ipairs(file.list(parent)) do
        local base = entry:match("([^/\\]+)$")
        if base and base ~= M.cmdline_tools_version then
            file.remove(entry, { recursive = true })
        end
    end
end

-- Ensures the pinned internal command-line tools live in
-- <root>/cmdline-tools/<cmdline_tools_version> and removes any older
-- cmdline-tools versions from the bundle.
function M.ensure_cmdline_tools(root)
    if RUNTIME.osType == "linux" and RUNTIME.archType ~= "amd64" then
        error(
            "Google ships Android's command-line tools and SDK packages for Linux only as x86-64 programs, not Linux "
                .. RUNTIME.archType,
            0
        )
    end

    local target = M.tools_dir(root)
    if M.has_cmdline_tools(root) then
        prune_old_cmdline_tools(root)
        return
    end

    local key = RUNTIME.osType .. "-" .. RUNTIME.archType
    local archive = cmdline_tools_archives[key]
    if not archive then
        error("Android command-line tools " .. M.cmdline_tools_version .. " have no archive for " .. key, 0)
    end

    local cache_dir = file.join_path(RUNTIME.cacheDirPath or root, "cmdline-tools", M.cmdline_tools_version)
    file.mkdir(cache_dir)
    local cached_zip = file.join_path(cache_dir, archive.name)
    if not (file.exists(cached_zip) and pcall(checksum.verify, cached_zip, "sha1:" .. archive.sha1)) then
        local partial = cached_zip .. "." .. tostring(os.time()) .. tostring(math.random(100000, 999999))
        log.info("downloading Android command-line tools " .. M.cmdline_tools_version)
        http.download_file({ url = M.repository .. archive.name }, partial)
        checksum.verify(partial, "sha1:" .. archive.sha1)
        if file.exists(cached_zip) then
            file.remove(cached_zip)
        end
        file.move(partial, cached_zip)
    end

    local parent = file.join_path(root, "cmdline-tools")
    file.mkdir(parent)
    local staging = file.join_path(parent, ".tmp-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)))
    archiver.decompress(cached_zip, staging, { strip_components = 1 })
    if not file.exists(file.join_path(staging, "bin")) then
        file.remove(staging, { recursive = true })
        error("the command-line tools' archive held no bin folder", 0)
    end
    if file.exists(target) then
        file.remove(target, { recursive = true })
    end
    file.move(staging, target)
    prune_old_cmdline_tools(root)
end

-- Runs a program with the arguments given, each passed verbatim without a
-- shell, using mise 2026.12.2+'s cmd.exec shell option.
local function exec(program, arguments)
    local shell = { program }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    return cmd.exec(arguments[#arguments], { shell = shell })
end

-- Installs packages into the SDK with the android program of Google's
-- command-line tools, which accepts licenses automatically and runs with
-- --no-metrics. Verifies package.xml afterwards since android may exit 0 on an
-- unknown package.
function M.install_packages(root, list)
    if RUNTIME.osType == "linux" and RUNTIME.archType ~= "amd64" then
        error(
            "Google ships Android's SDK packages for Linux only as x86-64 programs, so "
                .. table.concat(list, ", ")
                .. " cannot be installed on Linux "
                .. RUNTIME.archType,
            0
        )
    end
    if RUNTIME.osType == "windows" and RUNTIME.archType ~= "amd64" then
        for _, pkg in ipairs(list) do
            if pkg == "emulator" then
                error(
                    "Google ships the Android emulator for Windows only on x86-64, not Windows " .. RUNTIME.archType,
                    0
                )
            end
        end
    end

    local bin = file.join_path(M.tools_dir(root), "bin")
    local program = file.join_path(bin, "android")
    for _, name in ipairs({ "android.exe", "android.bat" }) do
        if RUNTIME.osType == "windows" and file.exists(file.join_path(bin, name)) then
            program = file.join_path(bin, name)
        end
    end
    local arguments = { "--no-metrics", "--sdk=" .. root, "sdk", "install" }
    for _, package in ipairs(list) do
        table.insert(arguments, package)
    end
    exec(program, arguments)
    local still = M.missing(root, list)
    if #still > 0 then
        error("android did not install " .. table.concat(still, ", ") .. " into " .. root, 0)
    end
end

-- A path with forward slashes, which Gradle, CMake and Java take on every
-- system.
function M.plain(path)
    return (path:gsub("\\", "/"))
end

return M
