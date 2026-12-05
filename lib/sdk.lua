-- mise-android-sdk, https://github.com/omergoktas/mise-android-sdk
-- SPDX-License-Identifier: MIT
-- Copyright (c) 2026 Ömer Göktaş

-- Google's repository of SDK packages, the SDK folder's layout, and the
-- packages the options name, which the hooks share.

local cmd = require("cmd")
local file = require("file")
local http = require("http")

local M = {}

-- Google's list of SDK packages and the folder its archives' addresses are
-- relative to.
M.repository = "https://dl.google.com/android/repository/"
local INDEX = M.repository .. "repository2-3.xml"

-- Downloads Google's list of SDK packages.
function M.index()
    local response = http.get({ url = INDEX })
    if response.status_code ~= 200 then
        error("fetching " .. INDEX .. " failed: HTTP " .. response.status_code, 0)
    end
    return response.body
end

-- Every package path of Google's list with its body, in the list's order.
local function packages(index)
    local result = {}
    for path, body in index:gmatch('<remotePackage path="([^"]+)">(.-)</remotePackage>') do
        table.insert(result, { path = path, body = body })
    end
    return result
end

-- The released versions of the command-line tools, newest first, as Google
-- lists them: cmdline-tools;23.0 and the like, never "latest" or a preview.
function M.versions(index)
    local result = {}
    for _, package in ipairs(packages(index)) do
        local version = package.path:match("^cmdline%-tools;([%d%.]+)$")
        if version then
            table.insert(result, version)
        end
    end
    return result
end

-- Google's name for the system mise describes, and for its architecture,
-- which only macOS has archives of its own for.
local function host()
    local os_name = ({ darwin = "macosx", linux = "linux", windows = "windows" })[RUNTIME.osType]
    local arch = ({ amd64 = "x64", arm64 = "aarch64" })[RUNTIME.archType]
    return os_name, arch
end

-- The archive of a command-line tools version for the system mise
-- describes, as { url, sha1 }: Google publishes SHA-1 checksums alone.
function M.archive(index, version)
    local os_name, arch = host()
    for _, package in ipairs(packages(index)) do
        if package.path == "cmdline-tools;" .. version then
            for archive in package.body:gmatch("<archive>(.-)</archive>") do
                local archive_os = archive:match("<host%-os>(.-)</host%-os>")
                local archive_arch = archive:match("<host%-arch>(.-)</host%-arch>")
                if archive_os == os_name and (not archive_arch or archive_arch == arch) then
                    return {
                        url = M.repository .. archive:match("<url>(.-)</url>"),
                        sha1 = archive:match('<checksum type="sha1">(.-)</checksum>'),
                    }
                end
            end
            error("Google's command-line tools " .. version .. " have no archive for " .. tostring(os_name)
                .. " on " .. tostring(arch), 0)
        end
    end
    error("Google lists no command-line tools " .. version, 0)
end

-- The packages the options ask for, a list or one string of package paths
-- separated by spaces or commas, each once, such as
-- { "platforms;android-37.0", "build-tools;36.0.0", "ndk;30.0.16248370" }.
function M.requested(options)
    local value = options and options.packages
    local result, seen = {}, {}
    local function add(name)
        name = tostring(name)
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

-- Whether a package is installed whole: Google's tools write its
-- package.xml once it is, so a package cut off half-way does not count.
local function installed(folder)
    return file.exists(file.join_path(folder, "package.xml"))
end

-- The packages of a list that the SDK lacks.
function M.missing(root, list)
    local result = {}
    for _, package in ipairs(list) do
        if not installed(M.package_dir(root, package)) then
            table.insert(result, package)
        end
    end
    return result
end

-- The folder of the command-line tools of a version: cmdline-tools/<version>,
-- where Google's tools expect to find themselves.
function M.tools_dir(root, version)
    return file.join_path(root, "cmdline-tools", version)
end

-- Moves the command-line tools that mise unpacked into the SDK's root into
-- cmdline-tools/<version>. mise strips the archive's own top folder,
-- cmdline-tools, so its bin and lib land in the root. Nothing happens when
-- they are in place already, as when mise runs PostInstall again.
function M.place_tools(root, version)
    local target = M.tools_dir(root, version)
    if file.exists(file.join_path(target, "bin")) then
        return
    end
    file.mkdir(target)
    for _, name in ipairs({ "bin", "lib", "NOTICE.txt", "source.properties" }) do
        local from = file.join_path(root, name)
        if file.exists(from) then
            file.move(from, file.join_path(target, name))
        end
    end
    if not file.exists(file.join_path(target, "bin")) then
        error("the command-line tools' archive held no bin folder", 0)
    end
end

-- Runs a program with the arguments given, each passed exactly as it is, and
-- returns what it printed. Raises with the program's own messages when it
-- fails. Needs at least one argument.
--
-- cmd.exec takes shell code, which it runs with sh -c, or cmd /C on Windows,
-- so every value would need quoting for that shell. Its shell option, from
-- mise 2026.12.2 on, names the program mise starts in place of that shell,
-- with the option's other items as the program's first arguments and the
-- command string as its last. So the program and all arguments but the last
-- go into the option, and the last argument stands in for the command: mise
-- starts the program itself, and no shell reads the values in between. On
-- Windows, Rust's standard library, which mise starts it with, quotes each
-- argument the way Windows programs read their command line back, and runs
-- a .bat or .cmd file through cmd itself, quoting each argument for cmd and
-- keeping its % signs from naming variables.
local function exec(program, arguments)
    local shell = { program }
    for index = 1, #arguments - 1 do
        table.insert(shell, arguments[index])
    end
    return cmd.exec(arguments[#arguments], { shell = shell })
end

-- Installs packages into the SDK with the android program of Google's
-- command-line tools, which accepts their licenses itself and asks nothing;
-- --no-metrics keeps it from reporting its use to Google. It may end with
-- status 0 even for a package it does not know, so each folder is checked
-- afterwards.
function M.install_packages(root, version, list)
    -- Google builds the android program, the NDK, the build-tools and the
    -- platform-tools for Linux only as x86-64 programs.
    if RUNTIME.osType == "linux" and RUNTIME.archType ~= "amd64" then
        error("Google ships Android's SDK packages for Linux only as x86-64 programs, so "
            .. table.concat(list, ", ") .. " cannot be installed on Linux " .. RUNTIME.archType, 0)
    end
    local bin = file.join_path(M.tools_dir(root, version), "bin")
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
