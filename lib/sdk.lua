-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Pinned command-line tools courier, package resolution, SDK layout, and
-- installation helpers shared by the hooks.

local archiver = require("archiver")
local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local http = require("http")
local log = require("log")

local M = {}

M.repository = "https://dl.google.com/android/repository/"
M.cmdline_tools_version = "23.0"

-- math.random may start alike in every process, so a fresh table's address,
-- which differs between processes, keeps two names apart.
function M.unique()
    local address = tostring({}):match("(%x+)$") or ""
    return tostring(os.time()) .. "-" .. address .. "-" .. tostring(math.random(100000, 999999))
end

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

function M.requested(options)
    local value = options and options.packages
    local result, seen = {}, {}
    local function add(name)
        if type(name) ~= "string" then
            error(
                'the android-sdk "packages" option takes package paths, such as "platforms;android-37.0", not '
                    .. type(name)
                    .. "s",
                0
            )
        end
        if name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(result, name)
        end
    end
    if type(value) == "table" then
        for _, name in ipairs(value) do
            add(name)
        end
    elseif type(value) == "string" then
        for name in value:gmatch("[^%s,]+") do
            add(name)
        end
    elseif value ~= nil then
        add(value)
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
        local partial = cached_zip .. "." .. M.unique()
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
    local staging = file.join_path(parent, ".tmp-" .. M.unique())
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
local function exec(program, arguments, env)
    local shell = { program }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    local options = { shell = shell }
    if env then
        options.env = env
    end
    return cmd.exec(arguments[#arguments], options)
end

local function android_binary_name(root)
    if RUNTIME.osType == "windows" then
        local bin = file.join_path(M.tools_dir(root), "bin")
        for _, name in ipairs({ "android.exe", "android.bat" }) do
            if file.exists(file.join_path(bin, name)) then
                return name
            end
        end
    end
    return "android"
end

function M.launcher_dir(root)
    return file.join_path(root, "launcher")
end

function M.launcher_path(root)
    return file.join_path(M.launcher_dir(root), RUNTIME.osType == "windows" and "android.cmd" or "android")
end

-- Expected launcher script for Google's android CLI. Sets BAZEL_TEST=1 for
-- android alone so Android CLI skips its background update banner without
-- polluting the wider shell; explicit `android update` still works.
function M.launcher_content(root)
    if RUNTIME.osType == "windows" then
        local name = android_binary_name(root)
        local call = name:match("%.bat$") and "call " or ""
        return table.concat({
            "@echo off",
            "setlocal",
            'set "BAZEL_TEST=1"',
            call .. '"%~dp0..\\cmdline-tools\\' .. M.cmdline_tools_version .. '\\bin\\' .. name .. '" %*',
            "exit /b %ERRORLEVEL%",
            "",
        }, "\r\n")
    end
    return table.concat({
        "#!/bin/sh",
        'root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)',
        'BAZEL_TEST=1 exec "$root/cmdline-tools/' .. M.cmdline_tools_version .. '/bin/android" "$@"',
        "",
    }, "\n")
end

function M.has_launcher(root)
    local path = M.launcher_path(root)
    if not file.exists(path) then
        return false
    end
    local ok, content = pcall(file.read, path)
    return ok and content == M.launcher_content(root)
end

function M.write_launcher(root)
    local dir = M.launcher_dir(root)
    file.mkdir(dir)
    local target = M.launcher_path(root)
    local partial = file.join_path(dir, ".tmp-" .. M.unique())
    local handle, err = io.open(partial, "wb")
    if not handle then
        error("cannot write android launcher: " .. tostring(err), 0)
    end
    handle:write(M.launcher_content(root))
    handle:close()
    if RUNTIME.osType ~= "windows" then
        cmd.exec(partial, { shell = { "chmod", "755" } })
    end
    if not os.rename(partial, target) then
        os.remove(target)
        assert(os.rename(partial, target))
    end
end

local function android(root, command, list)
    local program = file.join_path(M.tools_dir(root), "bin", android_binary_name(root))
    local arguments = { "--no-metrics", "--sdk=" .. root, "sdk", command }
    for _, package in ipairs(list) do
        table.insert(arguments, package)
    end
    exec(program, arguments, { BAZEL_TEST = "1" })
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

    android(root, "install", list)
    local still = M.missing(root, list)
    if #still > 0 then
        error("android did not install " .. table.concat(still, ", ") .. " into " .. root, 0)
    end
end

function M.remove_packages(root, list)
    android(root, "remove", list)
end

local function marks_dir(root)
    return file.join_path(root, ".mise-android-sdk")
end

local function mark_key(options, list)
    local owner = options and options.owner
    if owner ~= nil and owner ~= "" then
        if type(owner) ~= "string" or not owner:match("^[%w%._%-]+$") or owner:find("..", 1, true) then
            error('the android-sdk "owner" option takes a name of letters, digits, ".", "-" or "_"', 0)
        end
        return "owner-" .. owner, true
    end
    local sorted = {}
    for _, package in ipairs(list) do
        table.insert(sorted, package)
    end
    table.sort(sorted)
    local hash = 5381
    for index = 1, #sorted do
        for position = 1, #sorted[index] do
            hash = (hash * 33 + sorted[index]:byte(position)) % 4294967296
        end
        hash = (hash * 33 + 10) % 4294967296
    end
    return string.format("list-%08x", hash), false
end

-- A mark's lines are the packages its entry names, and, after a "-", those it
-- dropped that a failed removal left in the bundle.
local function read_mark(path)
    local handle = io.open(path, "r")
    if not handle then
        return nil, nil
    end
    local named, pending = {}, {}
    for line in handle:lines() do
        if line:sub(1, 1) == "-" then
            table.insert(pending, line:sub(2))
        elseif line ~= "" then
            table.insert(named, line)
        end
    end
    handle:close()
    return named, pending
end

local function as_set(list)
    local result = {}
    for _, package in ipairs(list or {}) do
        result[package] = true
    end
    return result
end

local function same(a, b)
    local set_a, set_b = as_set(a), as_set(b)
    for package in pairs(set_a) do
        if not set_b[package] then
            return false
        end
    end
    for package in pairs(set_b) do
        if not set_a[package] then
            return false
        end
    end
    return true
end

function M.marked(root, options, list)
    local key = mark_key(options, list)
    local named = read_mark(file.join_path(marks_dir(root), key))
    return named ~= nil and same(named, list)
end

M.retry_after = 3600

-- After a repair mise checks again and fails the install when the check still
-- fails, so a failed retry, which rewrites the mark, must pass it for an hour.
function M.due_removals(root, options, list)
    local path = file.join_path(marks_dir(root), (mark_key(options, list)))
    local _, pending = read_mark(path)
    local stat = file.stat(path)
    if not pending or #pending == 0 or not stat or not stat.modified then
        return {}
    end
    if os.time() - stat.modified < M.retry_after then
        return {}
    end
    return pending
end

local function marked_by_others(root, key)
    local result = {}
    local dir = marks_dir(root)
    if not file.exists(dir) then
        return result
    end
    for _, entry in ipairs(file.list(dir)) do
        local base = entry:match("([^/\\]+)$")
        if base and base ~= key and (base:match("^owner%-") or base:match("^list%-")) then
            for package in pairs(as_set((read_mark(file.join_path(dir, base))))) do
                result[package] = true
            end
        end
    end
    return result
end

local function write_mark(path, named, pending)
    local partial = file.join_path(path:match("^(.*)[/\\]"), ".tmp-" .. M.unique())
    local handle = assert(io.open(partial, "w"))
    for _, package in ipairs(named) do
        handle:write(package, "\n")
    end
    for _, package in ipairs(pending or {}) do
        handle:write("-", package, "\n")
    end
    handle:close()
    -- Windows' rename refuses an existing target, which POSIX replaces atomically.
    if not os.rename(partial, path) then
        os.remove(path)
        assert(os.rename(partial, path))
    end
end

local function union(...)
    local result, seen = {}, {}
    for _, part in ipairs({ ... }) do
        for _, package in ipairs(part) do
            if not seen[package] then
                seen[package] = true
                table.insert(result, package)
            end
        end
    end
    return result
end

-- Marks the earlier and the new packages together before installing, so that
-- another entry's concurrent removal sees both, and a failed install drops
-- nothing; release narrows the mark to the new packages.
function M.claim(root, options, list)
    local key, owned = mark_key(options, list)
    local dir = marks_dir(root)
    local path = file.join_path(dir, key)
    local earlier, pending = read_mark(path)
    file.mkdir(dir)
    write_mark(path, union(earlier or {}, list), pending)
    return { key = key, path = path, owned = owned, earlier = earlier, pending = pending or {}, list = list }
end

-- An entry without an owner whose first install failed leaves no mark.
function M.abandon(claim)
    if not claim.owned and not claim.earlier then
        os.remove(claim.path)
    end
end

local function remove_empty_folders(root, package)
    local parts = {}
    for part in package:gmatch("[^;]+") do
        table.insert(parts, part)
    end
    for depth = #parts, 1, -1 do
        local folder = root
        for index = 1, depth do
            folder = file.join_path(folder, parts[index])
        end
        -- os.remove removes a folder only while it is empty, in one step, on
        -- macOS and Linux; on Windows it removes none and leaves it in place.
        if file.exists(folder) and not os.remove(folder) then
            return
        end
    end
end

-- A failed removal may leave a package's folder without its package.xml, so
-- the folder alone says whether anything is left to remove.
local function present(root, package)
    return package:match("^[%w%._;%-]+$") and not package:find("..", 1, true) and file.exists(M.package_dir(root, package))
end

function M.release(root, claim)
    if not claim.owned or not claim.earlier then
        write_mark(claim.path, claim.list)
        return
    end
    local keep = as_set(claim.list)
    for package in pairs(marked_by_others(root, claim.key)) do
        keep[package] = true
    end
    local obsolete = {}
    for _, package in ipairs(union(claim.earlier, claim.pending)) do
        if not keep[package] and present(root, package) then
            table.insert(obsolete, package)
        end
    end
    if #obsolete > 0 then
        log.info("removing " .. table.concat(obsolete, ", "))
        local ok, err = pcall(M.remove_packages, root, obsolete)
        if not ok then
            log.warn("android sdk remove failed: " .. tostring(err))
        end
        for _, package in ipairs(obsolete) do
            pcall(remove_empty_folders, root, package)
        end
    end
    local left = {}
    for _, package in ipairs(obsolete) do
        if present(root, package) then
            table.insert(left, package)
        end
    end
    if #left > 0 then
        log.warn("could not remove " .. table.concat(left, ", ") .. "; an install check of this owner tries again in an hour or more")
    end
    write_mark(claim.path, claim.list, left)
end

-- A path with forward slashes, which Gradle, CMake and Java take on every
-- system.
function M.plain(path)
    return (path:gsub("\\", "/"))
end

return M
