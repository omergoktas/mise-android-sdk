-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Pinned standalone Android CLI, package resolution, SDK layout, and
-- installation helpers shared by the hooks.

local checksum = require("checksum")
local cmd = require("cmd")
local file = require("file")
local http = require("http")
local log = require("log")

local M = {}

M.cli_base_url = "https://dl.google.com/android/cli/"
M.cli_version = "1.1.17205650"

-- math.random may start alike in every process, so a fresh table's address,
-- which differs between processes, keeps two names apart.
function M.unique()
    local address = tostring({}):match("(%x+)$") or ""
    return tostring(os.time()) .. "-" .. address .. "-" .. tostring(math.random(100000, 999999))
end

-- Exact standalone Android CLI binaries and SHA-256 digests for cli_version.
-- Google publishes no checksums for these binaries, so each platform's SHA-256
-- is verified and pinned here. Windows ARM64 uses the Windows x86-64 binary,
-- which runs under emulation; Linux SDK packages are x86-64 only.
local cli_binaries = {
    ["linux-amd64"] = {
        path = "linux_x86_64/android-cli",
        name = "android-cli",
        sha256 = "b212fd14721f4d8eb384da72901230546bc67277a211eb1f41ef32f964896981",
    },
    ["darwin-amd64"] = {
        path = "darwin_x86_64/android-cli",
        name = "android-cli",
        sha256 = "09960a7623e002e259445c4fda5c17fa61cec2875f635869b5f225ba61597575",
    },
    ["darwin-arm64"] = {
        path = "darwin_arm64/android-cli",
        name = "android-cli",
        sha256 = "7e0dd284b4f0e61d715d87e33905f77ab9a04a2b2567cf12f0f56a99e48aa9f6",
    },
    ["windows-amd64"] = {
        path = "windows_x86_64/android-cli.exe",
        name = "android-cli.exe",
        sha256 = "9ee3c5314655b8b52b4f3599be63a46ba84f8d5aa0f11c768178415c052378f1",
    },
    ["windows-arm64"] = {
        path = "windows_x86_64/android-cli.exe",
        name = "android-cli.exe",
        sha256 = "9ee3c5314655b8b52b4f3599be63a46ba84f8d5aa0f11c768178415c052378f1",
    },
}

local function move_replace(src, dst)
    if os.rename(src, dst) then
        return
    end
    os.remove(dst)
    assert(os.rename(src, dst))
end

local function copy_atomic(src, dst, executable)
    local reader, rerr = io.open(src, "rb")
    if not reader then
        error("cannot read " .. src .. ": " .. tostring(rerr), 0)
    end
    local data = reader:read("*a")
    reader:close()

    local partial = dst .. ".tmp-" .. M.unique()
    local ok, err = pcall(function()
        local writer, werr = io.open(partial, "wb")
        if not writer then
            error("cannot write " .. partial .. ": " .. tostring(werr), 0)
        end
        writer:write(data)
        writer:close()
        if executable and RUNTIME.osType ~= "windows" then
            cmd.exec(partial, { shell = { "chmod", "755" } })
        end
        move_replace(partial, dst)
    end)
    if not ok then
        os.remove(partial)
        error(err, 0)
    end
end

local function write_atomic(target, content, executable)
    local dir = target:match("^(.*)[/\\]")
    local partial = file.join_path(dir, ".tmp-" .. M.unique())
    local ok, err = pcall(function()
        local handle, oerr = io.open(partial, "wb")
        if not handle then
            error("cannot write " .. target .. ": " .. tostring(oerr), 0)
        end
        handle:write(content)
        handle:close()
        if executable and RUNTIME.osType ~= "windows" then
            cmd.exec(partial, { shell = { "chmod", "755" } })
        end
        move_replace(partial, target)
    end)
    if not ok then
        os.remove(partial)
        error(err, 0)
    end
end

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

local function current_cli_spec()
    local key = RUNTIME.osType .. "-" .. RUNTIME.archType
    return cli_binaries[key], key
end

function M.cli_dir(root)
    return file.join_path(root, "cli", M.cli_version)
end

function M.cli_binary(root)
    local name = RUNTIME.osType == "windows" and "android-cli.exe" or "android-cli"
    return file.join_path(M.cli_dir(root), name)
end

function M.has_cli(root)
    local spec = current_cli_spec()
    if not spec then
        return false
    end
    local target = M.cli_binary(root)
    return file.exists(target) and pcall(checksum.verify, target, "sha256:" .. spec.sha256)
end

local function prune_old_cli(root)
    local parent = file.join_path(root, "cli")
    if not file.exists(parent) then
        return
    end
    for _, entry in ipairs(file.list(parent)) do
        local base = entry:match("([^/\\]+)$")
        if base and base ~= M.cli_version then
            local ok, err = pcall(file.remove, entry, { recursive = true })
            if not ok then
                log.warn("could not remove " .. entry .. ": " .. tostring(err) .. "; a later install tries again")
            end
        end
    end
end

-- Removes legacy cmdline-tools folders extracted directly by 2.x (which lack
-- package.xml), so an opt-in cmdline-tools;<ver> installs cleanly and bundles
-- that do not ask for cmdline-tools drop the stale courier copy.
local function remove_legacy_cmdline_tools(root)
    local parent = file.join_path(root, "cmdline-tools")
    if not file.exists(parent) then
        return
    end
    local remaining = 0
    for _, entry in ipairs(file.list(parent)) do
        if file.exists(file.join_path(entry, "bin")) and not file.exists(file.join_path(entry, "package.xml")) then
            local ok, err = pcall(file.remove, entry, { recursive = true })
            if not ok then
                log.warn("could not remove the legacy " .. entry .. ": " .. tostring(err) .. "; remove it by hand")
                remaining = remaining + 1
            end
        else
            remaining = remaining + 1
        end
    end
    if remaining == 0 then
        os.remove(parent)
    end
end

-- Ensures the pinned standalone Android CLI binary lives in
-- <root>/cli/<cli_version> with a verified SHA-256 digest and removes any older
-- cli versions from the bundle.
function M.ensure_cli(root)
    if RUNTIME.osType == "linux" and RUNTIME.archType ~= "amd64" then
        error(
            "Google ships Android's SDK packages for Linux only as x86-64 programs, not Linux "
                .. RUNTIME.archType,
            0
        )
    end

    local spec, key = current_cli_spec()
    if not spec then
        error("Android CLI " .. M.cli_version .. " has no binary for " .. key, 0)
    end

    if not file.exists(file.join_path(root, "cli")) then
        remove_legacy_cmdline_tools(root)
    end

    if M.has_cli(root) then
        prune_old_cli(root)
        return
    end

    local cache_dir = file.join_path(RUNTIME.cacheDirPath or root, "cli", M.cli_version, key)
    file.mkdir(cache_dir)
    local cached = file.join_path(cache_dir, spec.name)
    if not (file.exists(cached) and pcall(checksum.verify, cached, "sha256:" .. spec.sha256)) then
        local url = M.cli_base_url .. M.cli_version .. "/" .. spec.path
        local partial = cached .. ".tmp-" .. M.unique()
        log.info("downloading Android CLI " .. M.cli_version)
        local ok_dl, err_dl = pcall(http.download_file, { url = url }, partial)
        if not ok_dl then
            os.remove(partial)
            error("failed to download " .. url .. ": " .. tostring(err_dl), 0)
        end
        local ok_sum, err_sum = pcall(checksum.verify, partial, "sha256:" .. spec.sha256)
        if not ok_sum then
            os.remove(partial)
            error("SHA-256 verification failed for Android CLI " .. M.cli_version .. ": " .. tostring(err_sum), 0)
        end
        -- Windows refuses to replace a cached copy another install has open.
        if not os.rename(partial, cached) then
            if not (file.exists(cached) and pcall(checksum.verify, cached, "sha256:" .. spec.sha256)) then
                os.remove(cached)
                local moved, why = os.rename(partial, cached)
                if not moved then
                    os.remove(partial)
                    error("cannot put Android CLI at " .. cached .. ": " .. tostring(why), 0)
                end
            end
            os.remove(partial)
        end
    end

    file.mkdir(M.cli_dir(root))
    copy_atomic(cached, M.cli_binary(root), true)
    prune_old_cli(root)
end

local function compare_versions_desc(a, b)
    local function parts(s)
        local t = {}
        for piece in s:gmatch("[^%.%-]+") do
            table.insert(t, tonumber(piece) or piece)
        end
        return t
    end
    local pa, pb = parts(a), parts(b)
    for index = 1, math.max(#pa, #pb) do
        local va, vb = pa[index], pb[index]
        if va ~= vb then
            if va == nil then
                return false
            end
            if vb == nil then
                return true
            end
            if type(va) == "number" and type(vb) == "number" then
                return va > vb
            end
            return tostring(va) > tostring(vb)
        end
    end
    return a > b
end

-- Returns the bin folder of an opted-in cmdline-tools;<ver> package, preferring
-- a version named in requested packages and falling back to the newest
-- installed cmdline-tools folder in the bundle.
function M.cmdline_tools_bin(root, requested)
    for _, package in ipairs(requested or {}) do
        local version = package:match("^cmdline%-tools;(.+)$")
        if version then
            local bin = file.join_path(root, "cmdline-tools", version, "bin")
            if file.exists(bin) then
                return bin
            end
        end
    end
    local parent = file.join_path(root, "cmdline-tools")
    if not file.exists(parent) then
        return nil
    end
    local versions = {}
    for _, entry in ipairs(file.list(parent)) do
        local base = entry:match("([^/\\]+)$")
        if base and file.exists(file.join_path(entry, "bin")) then
            table.insert(versions, base)
        end
    end
    if #versions == 0 then
        return nil
    end
    table.sort(versions, compare_versions_desc)
    return file.join_path(parent, versions[1], "bin")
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

function M.launcher_dir(root)
    return file.join_path(root, "launcher")
end

function M.launcher_path(root)
    return file.join_path(M.launcher_dir(root), RUNTIME.osType == "windows" and "android.cmd" or "android")
end

local UPDATE_REFUSED =
    "android-cli is pinned by mise-android-sdk; update the plugin instead of running 'android update'"

local function posix_launcher_content(binary_name)
    return table.concat({
        "#!/bin/sh",
        "skip=0",
        'for arg in "$@"; do',
        '    if [ "$skip" -eq 1 ]; then',
        "        skip=0",
        "        continue",
        "    fi",
        '    case "$arg" in',
        "        --) break ;;",
        "        --sdk) skip=1 ;;",
        "        -*) ;;",
        "        update)",
        '            echo "' .. UPDATE_REFUSED .. '" >&2',
        "            exit 1",
        "            ;;",
        "        *) break ;;",
        "    esac",
        "done",
        'root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)',
        'BAZEL_TEST=1 exec "$root/cli/' .. M.cli_version .. "/" .. binary_name .. '" "$@"',
        "",
    }, "\n")
end

local function windows_launcher_content()
    return table.concat({
        "@echo off",
        "setlocal EnableExtensions EnableDelayedExpansion",
        ":check",
        'set "arg=%~1"',
        "if not defined arg goto :run",
        'if "!arg!"=="--" goto :run',
        'if /i "!arg!"=="--sdk" (',
        "    shift /1",
        "    shift /1",
        "    goto :check",
        ")",
        'if /i "!arg!"=="update" (',
        "    >&2 echo " .. UPDATE_REFUSED,
        "    exit /b 1",
        ")",
        'if "!arg:~0,1!"=="-" (',
        "    shift /1",
        "    goto :check",
        ")",
        ":run",
        "endlocal",
        "setlocal",
        'set "BAZEL_TEST=1"',
        '"%~dp0..\\cli\\' .. M.cli_version .. '\\android-cli.exe" %*',
        "exit /b %ERRORLEVEL%",
        "",
    }, "\r\n")
end

-- On macOS and Linux, writes launcher/android. On Windows, writes both
-- launcher/android.cmd (for cmd.exe, PowerShell, niubash, and mise shims) and
-- launcher/android (for Git Bash / MSYS2, which skips .cmd when an .exe exists
-- later on PATH).
function M.launcher_specs()
    if RUNTIME.osType == "windows" then
        return {
            { name = "android.cmd", content = windows_launcher_content(), executable = false },
            { name = "android", content = posix_launcher_content("android-cli.exe"), executable = false },
        }
    end
    return {
        { name = "android", content = posix_launcher_content("android-cli"), executable = true },
    }
end

function M.has_launcher(root)
    local dir = M.launcher_dir(root)
    for _, spec in ipairs(M.launcher_specs()) do
        local path = file.join_path(dir, spec.name)
        if not file.exists(path) then
            return false
        end
        local ok, content = pcall(file.read, path)
        if not ok or content ~= spec.content then
            return false
        end
    end
    return true
end

function M.write_launcher(root)
    local dir = M.launcher_dir(root)
    file.mkdir(dir)
    for _, spec in ipairs(M.launcher_specs()) do
        write_atomic(file.join_path(dir, spec.name), spec.content, spec.executable)
    end
end

local function android(root, command, list)
    local program = M.cli_binary(root)
    local arguments = { "--no-metrics", "--sdk=" .. root, "sdk", command }
    for _, package in ipairs(list) do
        table.insert(arguments, package)
    end
    exec(program, arguments, { BAZEL_TEST = "1" })
end

-- Installs packages into the SDK with the pinned standalone Android CLI, which
-- accepts licenses automatically and runs with --no-metrics. Verifies
-- package.xml afterwards since android may exit 0 on an unknown package.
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
    move_replace(partial, path)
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
