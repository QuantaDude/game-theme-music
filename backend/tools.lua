--[[
    tools.lua - keeps a private copy of yt-dlp (and ffmpeg) for the plugin.

    WHY: Steam's process often cannot run the system yt-dlp (root-owned
    install, Flatpak/runtime sandbox, ~/.local/bin missing from Steam's
    PATH). The official standalone builds need no Python and update
    themselves, so the plugin keeps its own copy in  <Millennium data>/bin/ :

        yt-dlp (yt-dlp.exe on Windows), from
            https://github.com/yt-dlp/yt-dlp/releases/latest/download/<asset>
        ffmpeg, from
            https://github.com/eugeneware/ffmpeg-static/releases/latest/download/<asset>
            (Linux/macOS: the static johnvansickle.com builds, gzipped, with
            libmp3lame; Windows: a plain .exe)

    HOW: everything slow happens in a DETACHED helper script
    (.tools.sh / .tools.bat in the bin folder), because utils.exec blocks the
    single-threaded backend (see ytdlp.lua):
        1. it takes a lock - two concurrent "yt-dlp -U" runs can destroy the
           binary;
        2. it downloads what is missing (curl or wget) and only keeps a file
           that answers --version;
        3. it runs "yt-dlp -U", falling back to --update-to <tag> when the
           GitHub REST API rate-limits the update check;
        4. it writes key=value lines to  .tools.result, which status() reads.
    When neither curl nor wget exists the script reports "needs-http" and the
    download is redone through Millennium's http module inside a coroutine.

    ytdlp.lua picks the bundled yt-dlp ahead of any system install; a custom
    "yt-dlp command" setting still wins.
]]

local logger       = require("logger")
local millennium   = require("millennium")
local settings_mod = require("settings")
local dbg          = require("dbg")
local web          = require("web")
local shell        = require("shell")

local has_fs, fs = pcall(require, "fs")

local M = {}

M.YTDLP_BASE_URL   = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
M.YTDLP_LATEST_URL = "https://github.com/yt-dlp/yt-dlp/releases/latest"
M.FFMPEG_BASE_URL  = "https://github.com/eugeneware/ffmpeg-static/releases/latest/download/"

-- A valid download is always far bigger than these (an HTML error page is not).
M.YTDLP_MIN_BYTES  = 15000000    -- real size: ~41 MB on Linux, ~24 MB on Windows
M.FFMPEG_MIN_BYTES = 10000000    -- the download itself: 19-30 MB
M.FFMPEG_OUT_BYTES = 25000000    -- unpacked ffmpeg: 32 MB (arm) to 83 MB (Windows)

M.JOB_TIMEOUT      = 2700   -- seconds a whole tool job may take (slow links)
M.HTTP_TIMEOUT     = 900    -- seconds for one http.download
M.RETRY_INTERVAL   = 120    -- seconds before a failed download is tried again
M.DEAD_GRACE       = 60     -- seconds before a helper without lock counts as dead

-- job:  { started_at, stage = "script" | "http", via_http, want_update } while one runs
-- last: result table of the job that finished most recently
local job  = nil
local last = nil

-- ------------------------------------------------------------------ paths --

local function base_dir()
    return millennium.get_install_path()
end

function M.bin_dir()
    return base_dir() .. "/bin"
end

function M.result_path()
    return M.bin_dir() .. "/.tools.result"
end

function M.log_path()
    return M.bin_dir() .. "/.tools.log"
end

function M.script_path()
    return M.bin_dir() .. (shell.is_unix() and "/.tools.sh" or "/.tools.bat")
end

function M.ytdlp_path()
    return M.bin_dir() .. (shell.is_unix() and "/yt-dlp" or "/yt-dlp.exe")
end

function M.ffmpeg_path()
    return M.bin_dir() .. (shell.is_unix() and "/ffmpeg" or "/ffmpeg.exe")
end

---Create the bin folder if it is missing (best effort).
function M.ensure_bin_dir()
    local dir = M.bin_dir()
    if has_fs and type(fs) == "table" then
        local creator = fs.create_directories or fs.create_dir_all
        if creator ~= nil then
            local ok = pcall(creator, dir)
            if ok then
                return true
            end
        end
    end

    local command
    if shell.is_unix() then
        command = 'mkdir -p "' .. dir .. '"'
    else
        command = 'cmd /c "if not exist "' .. dir .. '" mkdir "' .. dir .. '""'
    end
    return pcall(os.execute, command)
end

local function file_size(path)
    local ok, size = pcall(function()
        local file = io.open(path, "rb")
        if not file then
            return nil
        end
        local length = file:seek("end")
        file:close()
        return length
    end)
    if ok and type(size) == "number" then
        return size
    end
    return nil
end
M._file_size = file_size

---Fast yes/no shell test, used to watch the helper script (see M.poll).
local function shell_says_yes(command_line)
    local out = shell.run(command_line)
    return type(out) == "string" and out:find("yes", 1, true) ~= nil
end

local function dir_exists(path)
    if shell.is_unix() then
        return shell_says_yes("test -d " .. shell.sh_quote(path) .. " && echo yes")
    end
    return shell_says_yes('if exist "' .. path:gsub('"', '') .. '" (echo yes)')
end

---Is PID one of our helper scripts? (no PID: assume so - the lock was taken
---a moment ago). A recycled PID of an unrelated process does not count on Linux.
local function helper_pid_alive(pid)
    if not pid then
        return true
    end
    if shell.is_unix() then
        local file = io.open("/proc/" .. pid .. "/cmdline", "rb")
        if file then
            local text = file:read("*a") or ""
            file:close()
            return text:find("tools.sh", 1, true) ~= nil
        end
        return shell_says_yes("kill -0 " .. pid .. " 2>/dev/null && echo yes")
    end
    return shell_says_yes('tasklist /FI "PID eq ' .. pid .. '" /NH 2>nul | find "' .. pid .. '" >nul && echo yes')
end

local function read_kv_file(path)
    local ok, parsed = pcall(function()
        local file = io.open(path, "r")
        if not file then
            return nil
        end
        local content = file:read("*a") or ""
        file:close()
        local out = {}
        for line in content:gmatch("[^\r\n]+") do
            local key, value = line:match("^([%w_]+)=(.*)$")
            if key then
                out[key] = value
            end
        end
        return out
    end)
    if ok then
        return parsed
    end
    return nil
end
M._read_kv_file = read_kv_file

---Version string of a binary, or nil when it is missing or does not run.
---Blocking, but only for about a second - never call it while a tool job is
---replacing the file.
function M.version_of(path, kind)
    if (file_size(path) or 0) < 1000 then
        return nil
    end
    local quoted = shell.is_unix() and shell.sh_quote(path) or ('"' .. (path:gsub('"', '')) .. '"')
    local out = shell.run(shell.env_prefix() .. quoted
        .. (kind == "ffmpeg" and " -version" or " --version") .. " 2>&1") or ""
    for line in out:gmatch("[^\r\n]+") do
        if kind == "ffmpeg" then
            local version = line:match("^ffmpeg version (%S+)")
            if version then
                return version
            end
        else
            local version = line:match("^%s*(%d+%.%d+%.%d+[%w%.%+%-]*%s*)$")
            if version then
                return version
            end
        end
    end
    return nil
end

-- --------------------------------------------------------------- platform --

local ARCH_NAMES = {
    x86_64  = "x86_64", amd64 = "x86_64",
    aarch64 = "aarch64", arm64 = "aarch64",
    armv7l  = "armv7l", armv6l = "armv7l", arm = "armv7l",
    i686    = "i686",   i386 = "i686",
}

local platform_cache = nil

local function musl_loader_present(arch)
    local loaders = {
        x86_64  = "/lib/ld-musl-x86_64.so.1",
        aarch64 = "/lib/ld-musl-aarch64.so.1",
        armv7l  = "/lib/ld-musl-armv7l.so.1",
    }
    local loader = loaders[arch]
    if not loader then
        return false
    end
    local file = io.open(loader, "rb")
    if file then
        file:close()
        return true
    end
    return false
end

---Where are we? { os = "linux"|"macos"|"windows", arch, musl }
---Cached once uname answered; the default (Linux x86_64) is used until then.
function M.detect_platform()
    if platform_cache then
        return platform_cache
    end

    local platform = { os = "linux", arch = "x86_64", musl = false }
    if not shell.is_unix() then
        local native = os.getenv("PROCESSOR_ARCHITEW6432") or os.getenv("PROCESSOR_ARCHITECTURE") or "AMD64"
        native = native:upper()
        platform.os = "windows"
        if native == "ARM64" then
            platform.arch = "ARM64"
        elseif native == "X86" then
            platform.arch = "x86"
        else
            platform.arch = "x86_64"
        end
        platform_cache = platform
        return platform
    end

    local out = shell.run(shell.env_prefix() .. "uname -s -m 2>/dev/null") or ""
    local system, machine = out:match("^(%S+)%s+(%S+)")
    if not system or not machine then
        return platform
    end
    if system == "Darwin" then
        platform.os = "macos"
    end
    machine = machine:lower()
    platform.arch = ARCH_NAMES[machine] or machine   -- unknown machine: no asset matches
    platform.musl = musl_loader_present(platform.arch)
    platform_cache = platform
    return platform
end

---Standalone yt-dlp asset for this machine, plus the one to try when the
---first download does not run (glibc <-> musl). nil = none is available
---(32-bit ARM only ships as a zip, which cannot self-update).
local function yt_asset_for(platform)
    if platform.os == "windows" then
        if platform.arch == "ARM64" then
            return "yt-dlp_arm64.exe", nil
        end
        if platform.arch == "x86" then
            return "yt-dlp_x86.exe", nil
        end
        return "yt-dlp.exe", nil
    end
    if platform.os == "macos" then
        return "yt-dlp_macos", nil
    end
    if platform.arch ~= "x86_64" and platform.arch ~= "aarch64" then
        return nil, nil
    end
    local suffix = (platform.arch == "aarch64") and "_aarch64" or ""
    local primary, alternate
    if platform.musl then
        primary, alternate = "yt-dlp_musllinux", "yt-dlp_linux"
    else
        primary, alternate = "yt-dlp_linux", "yt-dlp_musllinux"
    end
    return primary .. suffix, alternate .. suffix
end

---ffmpeg asset: name, whether it is gzipped. nil = none is available.
local function ffmpeg_asset_for(platform)
    if platform.os == "windows" then
        return "ffmpeg-win32-x64", false
    end
    local arches = { x86_64 = "x64", aarch64 = "arm64", armv7l = "arm", i686 = "ia32" }
    local arch = arches[platform.arch]
    if not arch then
        return nil, nil
    end
    local system = (platform.os == "macos") and "darwin" or "linux"
    return "ffmpeg-" .. system .. "-" .. arch .. ".gz", true
end

---Everything the helper script needs for this machine.
function M.build_config()
    local platform = M.detect_platform()
    local cfg = { platform = platform, bin_dir = M.bin_dir(), ytdlp = nil, ffmpeg = nil }

    local yt_asset, yt_alt = yt_asset_for(platform)
    if yt_asset then
        cfg.ytdlp = {
            url       = M.YTDLP_BASE_URL .. yt_asset,
            alt_url   = yt_alt and (M.YTDLP_BASE_URL .. yt_alt) or nil,
            min_bytes = M.YTDLP_MIN_BYTES,
        }
    end

    local ff_asset, gz = ffmpeg_asset_for(platform)
    if ff_asset then
        cfg.ffmpeg = {
            url       = M.FFMPEG_BASE_URL .. ff_asset,
            gz        = gz,
            min_bytes = M.FFMPEG_MIN_BYTES,
            out_bytes = M.FFMPEG_OUT_BYTES,
        }
    end
    return cfg
end

-- ----------------------------------------------------------------- script --

local UNIX_TEMPLATE = [==[#!/bin/sh
# Game Theme Music - tool manager. Generated by the plugin, safe to delete.
# usage: sh .tools.sh <download yt-dlp 0|1> <run yt-dlp -U 0|1> <ffmpeg 0|1|2>
#   ffmpeg: 0 = leave it alone, 1 = download when missing, 2 = download the newest build
unset LD_PRELOAD LD_LIBRARY_PATH
PATH="$PATH:/usr/local/bin:/usr/bin:/bin"
umask 022

bin=__BIN__
dl="$1"; upd="$2"; ff="$3"
lock="$bin/.tools.lock"
res="$bin/.tools.result"
log="$bin/.tools.log"
prog="$bin/.tools.progress"
tmp="$bin/.tools.$$"
ytdlp="$bin/yt-dlp"
ffmpeg="$bin/ffmpeg"
yt_primary=__YT_URL__
yt_alt=__YT_ALT_URL__
yt_min=__YT_MIN__
yt_latest=__YT_LATEST__
ff_url=__FF_URL__
ff_gz=__FF_GZ__
ff_min=__FF_MIN__
ff_out_min=__FF_OUT_MIN__
ff_force=0
[ "$ff" = 2 ] && ff_force=1

mkdir -p "$bin" 2>/dev/null || exit 1

# Is PID $1 one of our helper scripts (or, without /proc, any live process)?
holder_alive() {
  [ -n "$1" ] || return 1
  if [ -r "/proc/$1/cmdline" ]; then
    tr '\000' ' ' < "/proc/$1/cmdline" 2>/dev/null | grep -q "tools.sh"
  else
    kill -0 "$1" 2>/dev/null
  fi
}

# ---- one helper at a time (two concurrent "yt-dlp -U" runs can destroy the
# binary): wait for a live one, take over a lock nobody holds any more.
n=0; stolen=0
until mkdir "$lock" 2>/dev/null; do
  old="$(cat "$lock/pid" 2>/dev/null)"
  n=$((n + 1))
  # the holder writes its pid right after mkdir: never judge before 3 polls
  if [ "$n" -lt 3 ]; then sleep 10; continue; fi
  if holder_alive "$old" && [ "$n" -lt 360 ]; then sleep 10; continue; fi
  stolen=1; rm -rf "$lock"; n=0
done
echo $$ > "$lock/pid"
trap 'rm -rf "$lock" "$tmp"; rm -f "$prog"' EXIT
rm -f "$prog"

# The lock is ours, so nothing else works here: drop what a killed helper left
# behind (its number is in the name of its work folder), then make our own.
for d in "$bin"/.tools.[0-9]*; do [ "$d" = "$tmp" ] || rm -rf "$d"; done
rm -rf "$tmp"; mkdir "$tmp" 2>/dev/null || { rm -rf "$lock"; echo "cannot create $tmp" >> "$log"; exit 1; }
: > "$log"
echo "=== $(date '+%Y-%m-%d %H:%M:%S') dl=$dl upd=$upd ff=$ff pid=$$" >> "$log"
[ "$stolen" = 0 ] || echo "took over a lock nobody held any more" >> "$log"

# run_guarded SECONDS command...: bounded by timeout when coreutils has it
run_guarded() {
  t="$1"; shift
  if command -v timeout >/dev/null 2>&1; then timeout "$t" "$@"; else "$@"; fi
}

# say TEXT: the one line telling what the helper is doing right now; the plugin
# shows it in the library while the job runs. It goes away when the helper exits.
say() { printf '%s\n' "$1" > "$prog" 2>/dev/null; }
mib() { echo "$(( $1 / 104858 / 10 )).$(( $1 / 104858 % 10 )) MiB"; }

# size in bytes of what a URL serves, or nothing when the server does not tell
# (it only makes the "%" of a progress line; the download itself never needs it)
remote_size() {
  curl --silent --head --location --connect-timeout 10 --max-time 20 "$1" 2>/dev/null \
    | tr -d '\r' | grep -i '^content-length:' | tail -n 1 | sed 's/^[^:]*: *//'
}

# say_download PART TOTAL LABEL: "download|LABEL|PERCENT|SIZE|TOTAL" with the size of
# the part file so far; no percent until the total is known. Sizes are cut to
# 10000 bytes before the division: a 32-bit shell could not take 40 MB * 100.
say_download() {
  size=0
  if [ -f "$1" ]; then { size="$(wc -c < "$1" | tr -d ' ')"; } 2>/dev/null; fi
  size="${size:-0}"
  case "$size" in *[!0-9]*) size=0 ;; esac
  if [ "${2:-0}" -gt 9999 ] 2>/dev/null; then
    pct=$(( (size / 10000) * 100 / ($2 / 10000) ))
    [ "$pct" -gt 100 ] && pct=100
    say "download|$3|$pct|$size|$2"
  else
    say "download|$3||$size|"
  fi
}

# fetch URL DEST LABEL: 0 = ok, 1 = failed, 3 = neither curl nor wget is available.
# curl runs in the background so that a progress line goes out every second.
fetch() {
  tried=0
  if command -v curl >/dev/null 2>&1; then
    say "download|$3||0|"
    ( run_guarded 1500 curl -L --fail --silent --show-error --connect-timeout 20 --max-time 1500 --speed-limit 1000 --speed-time 60 --output "$2" "$1" >> "$log" 2>&1 ) &
    cpid=$!
    total="$(remote_size "$1")"
    while kill -0 "$cpid" 2>/dev/null; do
      sleep 1
      kill -0 "$cpid" 2>/dev/null || break
      say_download "$2" "$total" "$3"
    done
    wait "$cpid" && return 0
    echo "curl could not download $1" >> "$log"; tried=1
  fi
  if command -v wget >/dev/null 2>&1; then
    say "download|$3||0|"
    if run_guarded 1500 wget --timeout=20 --read-timeout=20 --tries=2 --quiet --output-document="$2" "$1" >> "$log" 2>&1; then return 0; fi
    echo "wget could not download $1" >> "$log"; tried=1
  fi
  if [ "$tried" = 1 ]; then return 1; fi
  echo "neither curl nor wget is available" >> "$log"
  return 3
}

# a version string starts with a digit; a broken binary prints an error instead
looks_version() { case "$1" in [0-9]*) return 0 ;; esac; return 1; }
yt_version() { "$1" --version 2>> "$log" | head -n 1; }
ff_version() { "$1" -version 2>> "$log" | head -n 1 | sed -n 's/^ffmpeg version \([^ ]*\).*/\1/p'; }

# tag of the newest stable release, from the github.com redirect (no GitHub API involved).
# curl prints the bare URL, wget prints "Location: <url>": keep the last tag path either way.
latest_tag() {
  if command -v curl >/dev/null 2>&1; then
    curl --silent --output /dev/null --max-time 20 --write-out '%{redirect_url}\n' "$yt_latest" 2>> "$log"
  elif command -v wget >/dev/null 2>&1; then
    wget --quiet --spider --server-response --timeout=20 "$yt_latest" 2>&1
  else
    return 1
  fi | tr -d '\r' | grep -o 'releases/tag/[^ "<>]*' | tail -n 1 | sed 's#^.*/##'
}

# ver_gt A B: true when the dotted version A is newer than B (first three numbers)
ver_gt() {
  i=1
  while [ "$i" -le 3 ]; do
    a="$(printf '%s' "$1" | cut -d. -f "$i")"; b="$(printf '%s' "$2" | cut -d. -f "$i")"
    case "${a:-0}${b:-0}" in *[!0-9]*) return 1 ;; esac
    if [ "${a:-0}" -gt "${b:-0}" ]; then return 0; fi
    if [ "${a:-0}" -lt "${b:-0}" ]; then return 1; fi
    i=$((i + 1))
  done
  return 1
}

# ------------------------------------------------------------- yt-dlp ------
yt_now=""; yt_action="none"; yt_msg=""; yt_retry=0
if [ -x "$ytdlp" ]; then yt_now="$(yt_version "$ytdlp")"; looks_version "$yt_now" || yt_now=""; fi

if [ "$dl" = 1 ] && [ -z "$yt_now" ]; then
  for url in "$yt_primary" "$yt_alt"; do
    [ -n "$url" ] || continue
    part="$tmp/yt-dlp.part"
    rm -f "$part"
    echo "downloading $url" >> "$log"
    fetch "$url" "$part" yt-dlp; rc=$?
    if [ "$rc" = 3 ]; then yt_action="needs-http"; yt_retry=1; yt_msg=""; break; fi
    if [ "$rc" != 0 ]; then
      yt_action="failed"; yt_retry=1
      yt_msg="yt-dlp could not be downloaded from github.com (no connection?)"
      continue
    fi
    size="$(wc -c < "$part" | tr -d ' ')"
    if [ "${size:-0}" -lt "$yt_min" ]; then
      echo "the download is incomplete ($size bytes)" >> "$log"
      rm -f "$part"; yt_action="failed"; yt_retry=1
      yt_msg="the yt-dlp download was incomplete - it will be retried"
      continue
    fi
    chmod 755 "$part"
    say "check|yt-dlp"
    v="$(yt_version "$part")"
    if looks_version "$v"; then
      if mv -f "$part" "$ytdlp"; then yt_now="$v"; yt_action="downloaded"; yt_retry=0; yt_msg=""; fi
      break
    fi
    echo "the downloaded yt-dlp does not run on this system" >> "$log"
    rm -f "$part"; yt_action="failed"; yt_retry=0
    yt_msg="the downloaded yt-dlp does not run on this system (see .tools.log)"
  done
fi

if [ "$upd" = 1 ] && [ -n "$yt_now" ] && [ "$yt_action" != "downloaded" ]; then
  before="$yt_now"
  echo "running yt-dlp -U" >> "$log"
  say "update|yt-dlp"
  run_guarded 600 "$ytdlp" -U >> "$log" 2>&1
  rc=$?
  after="$(yt_version "$ytdlp")"
  if [ "$rc" = 0 ] && looks_version "$after"; then
    if [ "$after" != "$before" ]; then yt_action="updated"; else yt_action="up-to-date"; fi
    yt_now="$after"; yt_msg=""
  else
    echo "yt-dlp -U exited with status $rc" >> "$log"
    yt_action="failed"; yt_retry=1
    yt_msg="yt-dlp -U exited with status $rc"
    if tail -n 15 "$log" | grep -qi "rate limit"; then
      # The GitHub REST API rate-limited the update check (shared networks).
      # The release tag is also in the github.com redirect, and --update-to
      # with an exact tag needs no API call at all.
      tag="$(latest_tag)"
      case "$tag" in 20[0-9][0-9].*) ;; *) tag="" ;; esac
      case "$tag" in *[!0-9.]*) tag="" ;; esac
      if [ -n "$tag" ] && ver_gt "$tag" "$before"; then
        echo "rate-limited by the GitHub API - updating to release $tag directly" >> "$log"
        say "update-tag|yt-dlp|$tag"
        run_guarded 600 "$ytdlp" --update-to "$tag" >> "$log" 2>&1
        after="$(yt_version "$ytdlp")"
        if looks_version "$after" && [ "$after" != "$before" ]; then
          yt_action="updated"; yt_now="$after"; yt_retry=0; yt_msg=""
        else
          yt_msg="yt-dlp could not be updated to $tag (see .tools.log)"
        fi
      elif [ -n "$tag" ]; then
        yt_action="up-to-date"; yt_retry=0
        if [ "$tag" = "$before" ]; then
          yt_msg="$tag is the newest release (the GitHub API rate-limited the check)"
        else
          yt_msg="the newest stable release is $tag (the GitHub API rate-limited the check)"
        fi
      else
        yt_msg="the GitHub API rate-limited the update check - it is retried at the next Steam start"
      fi
    else
      yt_msg="yt-dlp -U exited with status $rc: $(tail -n 1 "$log" | tr '\n\r' '  ' | cut -c1-160)"
    fi
  fi
fi

# ------------------------------------------------------------- ffmpeg ------
ff_now=""; ff_action="none"; ff_msg=""; ff_retry=0
if [ -x "$ffmpeg" ]; then ff_now="$(ff_version "$ffmpeg")"; looks_version "$ff_now" || ff_now=""; fi

if [ "$ff" != 0 ] && { [ "$ff_force" = 1 ] || [ -z "$ff_now" ]; }; then
  part="$tmp/ffmpeg.part"
  rm -f "$part" "$part.out"
  echo "downloading $ff_url" >> "$log"
  fetch "$ff_url" "$part" ffmpeg; rc=$?
  if [ "$rc" = 3 ]; then
    ff_action="needs-http"; ff_retry=1
  elif [ "$rc" != 0 ]; then
    echo "the ffmpeg download failed (status $rc)" >> "$log"
    ff_action="failed"; ff_retry=1
    ff_msg="ffmpeg could not be downloaded from github.com (no connection?)"
  else
    out="$part"
    if [ "$ff_gz" = 1 ]; then
      say "unpack|ffmpeg"
      out=""
      if command -v gzip >/dev/null 2>&1; then
        if gzip -dc "$part" > "$part.out" 2>> "$log"; then out="$part.out"; fi
      else
        echo "gzip is not available to unpack ffmpeg" >> "$log"
      fi
    fi
    if [ -z "$out" ]; then
      ff_action="failed"
      ff_msg="the ffmpeg download could not be unpacked (gzip missing or incomplete download)"
    else
      size="$(wc -c < "$out" | tr -d ' ')"
      if [ "${size:-0}" -lt "$ff_out_min" ]; then
        echo "the ffmpeg download is incomplete ($size bytes)" >> "$log"
        ff_action="failed"; ff_retry=1
        ff_msg="the ffmpeg download was incomplete - it will be retried"
      else
        chmod 755 "$out"
        say "check|ffmpeg"
        v="$(ff_version "$out")"
        if looks_version "$v"; then
          if mv -f "$out" "$ffmpeg"; then ff_now="$v"; ff_action="downloaded"; fi
        else
          echo "the downloaded ffmpeg does not run on this system" >> "$log"
          ff_action="failed"
          ff_msg="the downloaded ffmpeg does not run on this system (see .tools.log)"
        fi
      fi
    fi
    rm -f "$part" "$part.out"
  fi
fi

# ------------------------------------------------------------ result -------
status="ok"
for a in "$yt_action" "$ff_action"; do
  if [ "$a" = "needs-http" ]; then status="needs-http"; fi
done
if [ "$status" = "ok" ]; then
  for a in "$yt_action" "$ff_action"; do
    if [ "$a" = "failed" ]; then status="failed"; fi
  done
fi

{
  echo "at=$(date +%s)"
  echo "status=$status"
  echo "ytdlp_action=$yt_action"
  echo "ytdlp_version=$yt_now"
  echo "ytdlp_message=$yt_msg"
  echo "ytdlp_retry=$yt_retry"
  echo "ffmpeg_action=$ff_action"
  echo "ffmpeg_version=$ff_now"
  echo "ffmpeg_message=$ff_msg"
  echo "ffmpeg_retry=$ff_retry"
  echo "pid=$$"
} > "$tmp/result" 2>/dev/null
mv -f "$tmp/result" "$res"
]==]

local WINDOWS_TEMPLATE = [==[@echo off
rem Game Theme Music - tool manager. Generated by the plugin, safe to delete.
rem usage: .tools.bat ^<download yt-dlp 0^|1^> ^<run yt-dlp -U 0^|1^> ^<ffmpeg 0^|1^|2^>
rem   ffmpeg: 0 = leave it alone, 1 = download when missing, 2 = download the newest build
setlocal
set "BIN=__BIN__"
set "DL=%~1"
set "UPD=%~2"
set "FF=%~3"
set "LOCK=%BIN%\.tools.lock"
set "RES=%BIN%\.tools.result"
set "LOG=%BIN%\.tools.log"
set "PROG=%BIN%\.tools.progress"
set "YT=%BIN%\yt-dlp.exe"
set "FFM=%BIN%\ffmpeg.exe"
set "YTURL=__YT_URL__"
set "YTMIN=__YT_MIN__"
set "YTLATEST=__YT_LATEST__"
set "FFURL=__FF_URL__"
set "FFMIN=__FF_MIN__"

if not exist "%BIN%" mkdir "%BIN%"

rem the PID of this cmd.exe (the parent of a short-lived PowerShell); any number when PowerShell is missing
set "MYPID="
for /f "delims=" %%A in ('powershell -NoProfile -Command "(Get-CimInstance Win32_Process -Filter ProcessId=$PID).ParentProcessId" 2^>nul') do set "MYPID=%%A"
if not defined MYPID set "MYPID=%RANDOM%"
set "WORK=%BIN%\.tools.work%MYPID%"

rem ---- one helper at a time (two concurrent "yt-dlp -U" runs can destroy the
rem binary): wait while the holder's process exists; blind-wait otherwise
set /a TRIES=0
set "STOLEN=0"
:lock
mkdir "%LOCK%" >nul 2>nul
if not errorlevel 1 goto locked
set /a TRIES+=1
if not defined MYPID goto blind
set "OLD="
if exist "%LOCK%\pid" set /p OLD=< "%LOCK%\pid"
if not defined OLD goto blind
tasklist /FI "PID eq %OLD%" /NH 2>nul | find /c "%OLD%" >nul
if errorlevel 1 goto stale
:blind
if %TRIES% GEQ 450 goto steal
>nul 2>nul ping -n 6 127.0.0.1
goto lock
:stale
:steal
set "STOLEN=1"
rd /s /q "%LOCK%" >nul 2>nul
goto lock
:locked
if defined MYPID > "%LOCK%\pid" echo %MYPID%

rem The lock is ours, so nothing else works here: drop what a killed helper
rem left behind (its number is in the name of its work folder), then make our own.
for /d %%A in ("%BIN%\.tools.work*") do if /i not "%%~nxA" == ".tools.work%MYPID%" rd /s /q "%%~fA" >nul 2>nul
if exist "%WORK%" rd /s /q "%WORK%" >nul 2>nul
mkdir "%WORK%" >nul 2>nul
if errorlevel 1 goto nowork

> "%LOG%" echo === %DATE% %TIME% dl=%DL% upd=%UPD% ff=%FF%
if "%STOLEN%"=="1" echo taking over a lock nobody holds any more>> "%LOG%"
set "YT_NOW="
set "YT_ACTION=none"
set "YT_MSG="
set "YT_RETRY=0"
if exist "%YT%" call :yt_version "%YT%" YT_NOW
if not "%DL%"=="1" goto ytdone
if defined YT_NOW goto ytdone
set "NEW=%WORK%\yt-dlp.new.exe"
del /q "%NEW%" >nul 2>nul
echo downloading %YTURL%>> "%LOG%"
> "%PROG%" echo download^|yt-dlp
call :fetch "%YTURL%" "%NEW%"
if errorlevel 3 goto ytneedshttp
if errorlevel 1 goto ytfail
call :size_of "%NEW%" FSIZE
if %FSIZE% LSS %YTMIN% goto ytpartial
set "NEWVER="
> "%PROG%" echo check^|yt-dlp
call :yt_version "%NEW%" NEWVER
if not defined NEWVER goto ytnotrunning
move /y "%NEW%" "%YT%" >nul 2>nul
if errorlevel 1 goto ytlocked
set "YT_ACTION=downloaded"
set "YT_NOW=%NEWVER%"
goto ytdone
:ytneedshttp
set "YT_ACTION=needs-http"
set "YT_RETRY=1"
goto ytdone
:ytfail
echo curl could not download yt-dlp>> "%LOG%"
set "YT_ACTION=failed"
set "YT_RETRY=1"
set "YT_MSG=yt-dlp could not be downloaded from github.com - no connection?"
goto ytdone
:ytpartial
echo the yt-dlp download is incomplete>> "%LOG%"
set "YT_ACTION=failed"
set "YT_RETRY=1"
set "YT_MSG=the yt-dlp download was incomplete - it will be retried"
goto ytdone
:ytnotrunning
echo the downloaded yt-dlp does not run on this system>> "%LOG%"
del /q "%NEW%" >nul 2>nul
set "YT_ACTION=failed"
set "YT_MSG=the downloaded yt-dlp does not run on this system - see .tools.log"
goto ytdone
:ytlocked
del /q "%NEW%" >nul 2>nul
set "YT_ACTION=failed"
set "YT_RETRY=1"
set "YT_MSG=yt-dlp.exe is in use by another download - try again later"
:ytdone
if not "%UPD%"=="1" goto upddone
if not defined YT_NOW goto upddone
if "%YT_ACTION%"=="downloaded" goto upddone
echo running yt-dlp -U>> "%LOG%"
> "%PROG%" echo update^|yt-dlp
set "AFTER="
"%YT%" -U >> "%LOG%" 2>&1
if errorlevel 1 goto updfailed
call :yt_version "%YT%" AFTER
if not defined AFTER goto updfailed
if "%AFTER%"=="%YT_NOW%" goto updsame2
set "YT_ACTION=updated"
set "YT_NOW=%AFTER%"
goto upddone
:updsame2
set "YT_ACTION=up-to-date"
goto upddone
:updfailed
set "YT_ACTION=failed"
set "YT_RETRY=1"
set "YT_MSG=yt-dlp -U failed - see .tools.log"
rem The GitHub REST API rate-limited the update check. The release tag is also
rem in the github.com redirect, and --update-to with an exact tag needs no API call.
findstr /i /c:"rate limit" "%LOG%" >nul
if errorlevel 1 goto upddone
set "TAG="
set "REDIR="
where curl >nul 2>nul
if errorlevel 1 goto updnoluck
for /f "delims=" %%A in ('curl --silent --output NUL --max-time 20 --write-out "%%{redirect_url}" "%YTLATEST%" 2^>nul') do set "REDIR=%%A"
if defined REDIR set "TAG=%REDIR:*releases/tag/=%"
if not defined TAG goto updnoluck
echo %TAG%| findstr /r /c:"^[0-9][0-9][0-9][0-9][.][0-9][0-9]*[.][0-9][0-9]*$" >nul
if errorlevel 1 goto updnoluck
call :ver_num "%TAG%" TNUM
call :ver_num "%YT_NOW%" NNUM
if %TNUM% LEQ %NNUM% goto updsame
echo rate-limited by the GitHub API - updating to release %TAG% directly>> "%LOG%"
> "%PROG%" echo update-tag^|yt-dlp^|%TAG%
set "AFTER="
"%YT%" --update-to %TAG% >> "%LOG%" 2>&1
call :yt_version "%YT%" AFTER
if not defined AFTER goto updnoluck
if "%AFTER%"=="%YT_NOW%" goto updstuck
set "YT_ACTION=updated"
set "YT_NOW=%AFTER%"
set "YT_RETRY=0"
set "YT_MSG=updated to %TAG% without the GitHub API - it rate-limited the update check"
goto upddone
:updstuck
set "YT_MSG=yt-dlp could not be updated to %TAG% - see .tools.log"
goto upddone
:updsame
set "YT_ACTION=up-to-date"
set "YT_RETRY=0"
set "YT_MSG=%TAG% is the newest release - the GitHub API rate-limited the check"
goto upddone
:updnoluck
set "YT_MSG=the GitHub API rate-limited the update check - it is retried at the next Steam start"
:upddone

set "FF_NOW="
set "FF_ACTION=none"
set "FF_MSG="
set "FF_RETRY=0"
if exist "%FFM%" call :ff_version "%FFM%" FF_NOW
if "%FF%"=="0" goto ffdone
if "%FF%"=="1" if defined FF_NOW goto ffdone
set "NEW=%WORK%\ffmpeg.new.exe"
del /q "%NEW%" >nul 2>nul
echo downloading %FFURL%>> "%LOG%"
> "%PROG%" echo download^|ffmpeg
call :fetch "%FFURL%" "%NEW%"
if errorlevel 3 goto ffneedshttp
if errorlevel 1 goto fffail
call :size_of "%NEW%" FSIZE
if %FSIZE% LSS %FFMIN% goto ffpartial
set "NEWVER="
> "%PROG%" echo check^|ffmpeg
call :ff_version "%NEW%" NEWVER
if not defined NEWVER goto ffnotrunning
move /y "%NEW%" "%FFM%" >nul 2>nul
if errorlevel 1 goto fflocked
set "FF_ACTION=downloaded"
set "FF_NOW=%NEWVER%"
goto ffdone
:ffneedshttp
set "FF_ACTION=needs-http"
set "FF_RETRY=1"
goto ffdone
:fffail
echo curl could not download ffmpeg>> "%LOG%"
set "FF_ACTION=failed"
set "FF_RETRY=1"
set "FF_MSG=ffmpeg could not be downloaded from github.com - no connection?"
goto ffdone
:ffpartial
echo the ffmpeg download is incomplete>> "%LOG%"
set "FF_ACTION=failed"
set "FF_RETRY=1"
set "FF_MSG=the ffmpeg download was incomplete - it will be retried"
goto ffdone
:ffnotrunning
echo the downloaded ffmpeg does not run on this system>> "%LOG%"
del /q "%NEW%" >nul 2>nul
set "FF_ACTION=failed"
set "FF_MSG=the downloaded ffmpeg does not run on this system - see .tools.log"
goto ffdone
:fflocked
del /q "%NEW%" >nul 2>nul
set "FF_ACTION=failed"
set "FF_RETRY=1"
set "FF_MSG=ffmpeg.exe is in use by a track download - try again later"
:ffdone
set "STATUS=ok"
if "%YT_ACTION%"=="needs-http" set "STATUS=needs-http"
if "%FF_ACTION%"=="needs-http" set "STATUS=needs-http"
if not "%STATUS%"=="ok" goto write
if "%YT_ACTION%"=="failed" set "STATUS=failed"
if "%FF_ACTION%"=="failed" set "STATUS=failed"
:write
> "%WORK%\result" echo status=%STATUS%
>> "%WORK%\result" echo ytdlp_action=%YT_ACTION%
>> "%WORK%\result" echo ytdlp_version=%YT_NOW%
>> "%WORK%\result" echo ytdlp_message=%YT_MSG%
>> "%WORK%\result" echo ytdlp_retry=%YT_RETRY%
>> "%WORK%\result" echo ffmpeg_action=%FF_ACTION%
>> "%WORK%\result" echo ffmpeg_version=%FF_NOW%
>> "%WORK%\result" echo ffmpeg_message=%FF_MSG%
>> "%WORK%\result" echo ffmpeg_retry=%FF_RETRY%
move /y "%WORK%\result" "%RES%" >nul 2>nul
del /q "%PROG%" >nul 2>nul
rd /s /q "%LOCK%" >nul 2>nul
rd /s /q "%WORK%" >nul 2>nul
exit /b 0
:nowork
rd /s /q "%LOCK%" >nul 2>nul
exit /b 1

rem ---- fetch URL DEST: errorlevel 0 = ok, 1 = failed, 3 = curl.exe is not available
:fetch
set "RC=0"
where curl >nul 2>nul
if errorlevel 1 exit /b 3
curl -L --fail --silent --show-error --connect-timeout 20 --max-time 1500 --speed-limit 1000 --speed-time 60 --output "%~2" "%~1" >> "%LOG%" 2>&1
if errorlevel 1 set "RC=1"
exit /b %RC%

rem ---- yt_version FILE VAR: VAR = the version the file prints, or nothing when it does not run
:yt_version
set "%~2="
set "VLINE="
set "VNUM="
if not exist "%~1" exit /b 0
del /q "%WORK%\version.txt" >nul 2>nul
"%~1" --version > "%WORK%\version.txt" 2>> "%LOG%"
set /p VLINE=< "%WORK%\version.txt"
if not defined VLINE exit /b 0
set VLINE=%VLINE:"=%
for /f "tokens=1" %%A in ("%VLINE%") do set "VNUM=%%A"
if not defined VNUM exit /b 0
echo %VNUM%| findstr /r /c:"^[0-9][0-9]*[.][0-9]*[.][0-9]*" >nul
if errorlevel 1 exit /b 0
set "%~2=%VNUM%"
exit /b 0

rem ---- ff_version FILE VAR: the same for ffmpeg ("ffmpeg version 7.0.2-static ...")
:ff_version
set "%~2="
set "VLINE="
set "VNUM="
if not exist "%~1" exit /b 0
del /q "%WORK%\version.txt" >nul 2>nul
"%~1" -version > "%WORK%\version.txt" 2>> "%LOG%"
set /p VLINE=< "%WORK%\version.txt"
if not defined VLINE exit /b 0
set VLINE=%VLINE:"=%
for /f "tokens=1,2,3" %%A in ("%VLINE%") do if "%%A %%B" == "ffmpeg version" set "VNUM=%%C"
if not defined VNUM exit /b 0
set "%~2=%VNUM%"
exit /b 0

rem ---- size_of FILE VAR: VAR = file size in bytes, 0 when the file is missing
:size_of
set "%~2=0"
if exist "%~1" for %%A in ("%~1") do set "%~2=%%~zA"
exit /b 0

rem ---- ver_num VERSION VAR: VAR = a number that grows with the version (yyyy.mm.dd)
:ver_num
set "%~2="
for /f "tokens=1,2,3 delims=." %%A in ("%~1") do set /a "%~2=10000*%%A+100*%%B+%%C"
if not defined %~2 set "%~2=0"
exit /b 0
]==]

---Build the helper script for this machine. Exposed for tests.
function M.build_script(cfg)
    local unix = shell.is_unix()
    local q = shell.sh_quote
    local values
    if unix then
        values = {
            __BIN__        = q(cfg.bin_dir),
            __YT_URL__     = cfg.ytdlp and q(cfg.ytdlp.url) or "''",
            __YT_ALT_URL__ = cfg.ytdlp and cfg.ytdlp.alt_url and q(cfg.ytdlp.alt_url) or "''",
            __YT_MIN__     = tostring(M.YTDLP_MIN_BYTES),
            __YT_LATEST__  = q(M.YTDLP_LATEST_URL),
            __FF_URL__     = cfg.ffmpeg and q(cfg.ffmpeg.url) or "''",
            __FF_GZ__      = cfg.ffmpeg and cfg.ffmpeg.gz and "1" or "0",
            __FF_MIN__     = tostring(M.FFMPEG_MIN_BYTES),
            __FF_OUT_MIN__ = tostring(M.FFMPEG_OUT_BYTES),
        }
    else
        values = {
            __BIN__        = (cfg.bin_dir:gsub('"', '')),
            __YT_URL__     = cfg.ytdlp and cfg.ytdlp.url or "",
            __YT_MIN__     = tostring(M.YTDLP_MIN_BYTES),
            __YT_LATEST__  = M.YTDLP_LATEST_URL,
            __FF_URL__     = cfg.ffmpeg and cfg.ffmpeg.url or "",
            __FF_MIN__     = tostring(M.FFMPEG_MIN_BYTES),
        }
    end
    local template = unix and UNIX_TEMPLATE or WINDOWS_TEMPLATE
    -- A function replacement inserts the values verbatim (no % escapes).
    local script = template:gsub("__[A-Z_]+__", function(name)
        local value = values[name]
        if value == nil then
            error("tools: unknown script placeholder " .. name)
        end
        return value
    end)
    return script
end

---(Re)write the helper script next to the binaries.
---@return string|nil path, string|nil reason
function M.write_script(cfg)
    if not M.ensure_bin_dir() then
        return nil, "could not create the tool folder " .. M.bin_dir() .. " (check its permissions)"
    end
    local built, content = pcall(M.build_script, cfg)
    if not built then
        return nil, "could not build the helper script: " .. tostring(content)
    end
    local path = M.script_path()
    local ok_w, werr = pcall(function()
        local file = io.open(path, "wb")
        if not file then
            return false
        end
        file:write(content)
        file:close()
        return true
    end)
    if not ok_w or not werr then
        return nil, "could not write " .. path .. " (" .. tostring(werr or "?") .. ")"
    end
    return path
end

-- ---------------------------------------------------------------- progress --

---The helper's one-line "what am I doing right now" file. The helper rewrites it
---at every step and removes it when it exits, so a line only exists while it runs.
function M.progress_path()
    return M.bin_dir() .. "/.tools.progress"
end

local function mib(bytes)
    return string.format("%.1f MiB", (bytes or 0) / 1048576)
end

-- "a||c" -> {"a", "", "c"}: empty fields are kept, they carry "unknown"
local function split_fields(line)
    local out, start = {}, 1
    while true do
        local stop = line:find("|", start, true)
        if not stop then
            out[#out + 1] = line:sub(start)
            return out
        end
        out[#out + 1] = line:sub(start, stop - 1)
        start = stop + 1
    end
end

---One sentence for a line of the helper (the helper writes the size in bytes,
---the percent as a whole number): download|TOOL|PERCENT|SIZE|TOTAL, update|yt-dlp,
---update-tag|yt-dlp|TAG, unpack|ffmpeg, check|TOOL. nil for anything else.
function M.activity_text(line)
    if type(line) ~= "string" or not line:find("%S") then
        return nil
    end
    local f = split_fields(line)
    local tool = (f[2] == "ffmpeg") and "ffmpeg" or "yt-dlp"
    if f[1] == "download" then
        local size = tonumber(f[4])
        local total = tonumber(f[5])
        if size and f[3] ~= "" and total and total > 0 then
            return string.format("%s is being downloaded: %s%% (%s of %s)", tool, f[3], mib(size), mib(total))
        elseif size then
            return string.format("%s is being downloaded (%s so far)", tool, mib(size))
        end
        return tool .. " is being downloaded"
    elseif f[1] == "check" then
        return "checking the downloaded " .. tool
    elseif f[1] == "unpack" then
        return "the downloaded ffmpeg is being unpacked"
    elseif f[1] == "update" then
        return "yt-dlp is being updated (yt-dlp -U)"
    elseif f[1] == "update-tag" then
        return "yt-dlp is being updated to release " .. tostring(f[3] or "")
    end
    return nil
end

local function last_line(path)
    local ok, line = pcall(function()
        local file = io.open(path, "r")
        if not file then
            return nil
        end
        local content = file:read("a") or ""
        file:close()
        local found
        for row in content:gmatch("[^\r\n]+") do
            found = row
        end
        return found
    end)
    return ok and line or nil
end

---What the running job is doing right now, as a sentence; nil when unknown.
---The http stage has no helper: the growing part file is all there is to tell.
function M.activity()
    if not job then
        return nil
    end
    if job.stage == "http" then
        local part = job.http_part
        if not part then
            return "the tools are being downloaded through Millennium's http module"
        end
        return string.format("%s is being downloaded through Millennium's http module (%s so far)",
            job.http_kind == "ffmpeg" and "ffmpeg" or "yt-dlp", mib(file_size(part) or 0))
    end
    return M.activity_text(last_line(M.progress_path()))
end

-- ------------------------------------------------------------------- jobs --

-- <download> <update> <ffmpeg 0|1|2>
local function fill(opts)
    return (opts.download and 1 or 0) .. " " .. (opts.update and 1 or 0) .. " "
        .. tostring(opts.ffmpeg or 0)
end

---Start the detached helper script. opts = { download, update, ffmpeg }.
local function launch(opts, keep_started_at)
    local path, reason = M.write_script(M.build_config())
    if not path then
        return false, reason
    end
    -- A result file from an earlier job must not pass for this one's.
    pcall(os.remove, M.result_path())

    local started_at = (keep_started_at and job and job.started_at) or os.time()
    job = {
        started_at = started_at,
        stage = "script",
        via_http = false,
        want_update = opts.update,
        downloads_ytdlp = opts.download == true,
    }
    if not shell.launch_detached(path, fill(opts)) then
        job = nil
        return false, "could not start the helper script (os.execute unavailable)"
    end
    logger:info("tools: helper started (download=" .. tostring(opts.download)
        .. " update=" .. tostring(opts.update) .. " ffmpeg=" .. tostring(opts.ffmpeg) .. ")")
    dbg.log("tools helper started: " .. fill(opts))
    return true
end

local function remember(result)
    if not result.at then
        result.at = os.time()
    end
    last = result
    -- the bundled yt-dlp may have appeared or changed: resolve it again
    local ok, ytdlp = pcall(require, "ytdlp")
    if ok and type(ytdlp) == "table" and type(ytdlp._reset_resolution) == "function" then
        pcall(ytdlp._reset_resolution)
    end
    logger:info(string.format("tools: job finished - %s (yt-dlp %s: %s; ffmpeg %s: %s)",
        tostring(result.status), tostring(result.ytdlp_action), tostring(result.ytdlp_version),
        tostring(result.ffmpeg_action), tostring(result.ffmpeg_version)))
end

---Unpack/size-check a file downloaded through the http module and make it
---executable. Returns the path to install, or nil + reason.
local function prepare_http_file(part, spec, kind)
    local out = part
    if spec.gz then
        local dest = part .. ".out"
        if not shell.run_ok("gzip -dc " .. shell.sh_quote(part) .. " > " .. shell.sh_quote(dest) .. " 2>/dev/null && echo ok") then
            pcall(os.remove, part)
            return nil, "the downloaded ffmpeg archive could not be unpacked (is gzip installed?)"
        end
        pcall(os.remove, part)
        out = dest
    end
    local min = spec.gz and spec.out_bytes or spec.min_bytes
    if (file_size(out) or 0) < min then
        pcall(os.remove, out)
        return nil, "the downloaded " .. kind .. " was incomplete"
    end
    if shell.is_unix() and not shell.run_ok("chmod 755 " .. shell.sh_quote(out) .. " && echo ok") then
        pcall(os.remove, out)
        return nil, "could not make the downloaded " .. kind .. " executable"
    end
    return out
end
M._prepare_http_file = prepare_http_file

---Download one tool through Millennium's http module (runs inside a
---coroutine: the download parks it without blocking the backend).
local function http_install(cfg, kind)
    local spec = cfg[kind]
    if not spec then
        return false, "this machine has no " .. kind .. " download"
    end
    local final = (kind == "ytdlp") and M.ytdlp_path() or M.ffmpeg_path()
    local part = cfg.bin_dir .. "/." .. kind .. ".http.part"
    local reason = "no download URL"
    for _, url in ipairs({ spec.url, spec.alt_url }) do
        if not url then
            break
        end
        pcall(os.remove, part)
        pcall(os.remove, part .. ".out")
        job.http_part, job.http_kind = part, kind
        local ok, why = web.download(url, part, M.HTTP_TIMEOUT)
        job.http_part = nil
        if not ok then
            reason = tostring(why or "download failed")
        else
            local out, out_why = prepare_http_file(part, spec, kind)
            if not out then
                reason = out_why
            elseif not M.version_of(out, kind) then
                pcall(os.remove, out)
                reason = "the downloaded " .. kind .. " does not run on this system"
            elseif os.rename(out, final) then
                dbg.log("tools: " .. kind .. " downloaded through the Millennium http module")
                return true, nil
            else
                pcall(os.remove, out)
                reason = "could not move the downloaded " .. kind .. " into place"
            end
        end
    end
    return false, reason
end
M._http_install = http_install

local function fail_http(wants, why)
    job = nil
    remember({ status = "failed",
        ytdlp_retry = wants.ytdlp and "1" or "0",
        ffmpeg_retry = wants.ffmpeg and "1" or "0",
        message = "the download through Millennium's http module failed: " .. tostring(why) })
end

---The script found no curl/wget: fetch through the http module instead, then
---let the script validate everything and run yt-dlp -U.
local function start_http_job()
    local want_update = job and job.want_update or false
    local cfg = M.build_config()
    local wants = {
        ytdlp  = not M.ytdlp_ready() and cfg.ytdlp ~= nil,
        ffmpeg = cfg.ffmpeg ~= nil and (file_size(M.ffmpeg_path()) or 0) < M.FFMPEG_OUT_BYTES,
    }
    job.stage = "http"
    job.via_http = true
    -- the result that brought us here is stale from now on
    pcall(os.remove, M.result_path())

    local co = coroutine.create(function()
        local ok, why = true, nil
        if not web.available() then
            ok, why = false, "Millennium's http module is unavailable"
        end
        if ok and wants.ytdlp then
            ok, why = http_install(cfg, "ytdlp")
        end
        if ok and wants.ffmpeg then
            ok, why = http_install(cfg, "ffmpeg")
        end
        if not ok then
            fail_http(wants, why)
            return
        end
        if not launch({ download = false, update = want_update, ffmpeg = 0 }, true) then
            fail_http(wants, "the helper script could not be started again")
        end
    end)
    local ok_start, err = pcall(function()
        millennium.start_coroutine(co)
    end)
    if not ok_start then
        fail_http(wants, err)
    end
end

---Check on the running job. Called before every status() and whenever a
---lookup needs the tools.
function M.poll()
    if not job then
        return
    end
    -- (the http stage has no helper script: its result file is written by the
    -- script run that follows it)
    if job.stage ~= "http" then
        local result = read_kv_file(M.result_path())
        if result then
            if result.status == "needs-http" and not job.via_http then
                start_http_job()
                return
            end
            job = nil
            remember(result)
            return
        end
    end
    if (os.time() - job.started_at) > M.JOB_TIMEOUT then
        job = nil
        remember({ status = "failed", message =
            "the tool job did not finish within " .. math.floor(M.JOB_TIMEOUT / 60) .. " minutes (see .tools.log)" })
        return
    end
    -- A helper that died without writing a result (killed, full disk, a failed
    -- start) must not keep the panel on "running" until the job timeout: after
    -- the first minute it counts as dead when the lock folder is gone or its
    -- recorded holder is not a live helper any more - seen twice, 10 s apart.
    if job.stage ~= "script" or (os.time() - job.started_at) < M.DEAD_GRACE then
        return
    end
    local pid
    local file = io.open(M.bin_dir() .. "/.tools.lock/pid", "r")
    if file then
        pid = tonumber((file:read("*a") or ""):match("%d+"))
        file:close()
    end
    if dir_exists(M.bin_dir() .. "/.tools.lock") and helper_pid_alive(pid) then
        job.dead_since = nil
        return
    end
    job.dead_since = job.dead_since or os.time()
    if (os.time() - job.dead_since) < 10 then
        return
    end
    job = nil
    remember({ status = "failed", ytdlp_retry = "1", ffmpeg_retry = "1",
        message = "the helper script stopped without a result (see .tools.log)" })
end

-- ------------------------------------------------------------ public API --

---True while a tool job (download / update) is running.
function M.running()
    M.poll()
    return job ~= nil
end

---True when the bundled yt-dlp is installed (it still gets probed by
---ytdlp.find_command before it is used).
function M.ytdlp_ready()
    return (file_size(M.ytdlp_path()) or 0) >= M.YTDLP_MIN_BYTES
end

---True while a fetch should wait for the running job: it is about to deliver
---a usable yt-dlp (downloading one, or replacing the existing one right now),
---and, with ffmpeg bundling on, until ffmpeg is there too (it is downloaded
---after yt-dlp, and the fetch needs it for mp3). False once the job is over.
function M.waiting_for_ytdlp()
    if not job then
        return false
    end
    if not M.ytdlp_ready() then
        return job.downloads_ytdlp == true
    end
    if settings_mod.load().bundleFfmpeg and (file_size(M.ffmpeg_path()) or 0) < M.FFMPEG_OUT_BYTES then
        return true
    end
    return job.want_update == true
end

---Shell-ready path of the bundled yt-dlp for ytdlp.lua's candidate list.
---nil when there is none or when the user turned tool management off.
function M.ytdlp_candidate()
    if not settings_mod.load().manageTools then
        return nil
    end
    if not M.ytdlp_ready() then
        return nil
    end
    return M.ytdlp_path()
end

---Folder holding the bundled ffmpeg, for yt-dlp's --ffmpeg-location. nil
---when there is none or when the user turned tool management or ffmpeg
---bundling off (an ffmpeg left in the folder is ignored then, so yt-dlp
---uses the system one).
function M.ffmpeg_dir()
    local settings = settings_mod.load()
    if not settings.manageTools or not settings.bundleFfmpeg then
        return nil
    end
    if (file_size(M.ffmpeg_path()) or 0) < M.FFMPEG_OUT_BYTES then
        return nil
    end
    return M.bin_dir()
end

---Why the bundled yt-dlp is unavailable, for fetch error messages.
function M.describe_problem()
    local result = last or read_kv_file(M.result_path()) or {}
    local parts = {}
    for _, key in ipairs({ "message", "ytdlp_message" }) do
        local value = result[key]
        if type(value) == "string" and value:find("%S") then
            parts[#parts + 1] = value
        end
    end
    if #parts == 0 then
        parts[1] = "yt-dlp was not downloaded"
    end
    return table.concat(parts, "; ")
end

---Why the bundled yt-dlp is not there, for the "nothing worked" message of a
---fetch. nil when nothing was recorded (or management is off).
function M.last_problem()
    if not settings_mod.load().manageTools then
        return nil
    end
    local result = last or read_kv_file(M.result_path())
    if type(result) ~= "table" then
        return nil
    end
    for _, key in ipairs({ "ytdlp_message", "message" }) do
        local value = result[key]
        if type(value) == "string" and value:find("%S") then
            return value
        end
    end
    if result.ytdlp_action == "needs-http" then
        return "it is still being downloaded through Millennium's http module"
    end
    return nil
end

---Snapshot for the settings panel. probe = also ask the binaries their
---version (blocks for about a second, so only do it when the panel opens).
function M.status(probe)
    M.poll()
    local settings = settings_mod.load()
    local result = last or read_kv_file(M.result_path()) or {}

    local function info(kind, path, min_bytes)
        local present = (file_size(path) or 0) >= min_bytes
        local version
        if present then
            -- the recorded version, unless the panel asked to ask the binary itself
            local recorded = result[kind .. "_version"]
            if probe and not job then
                version = M.version_of(path, kind) or recorded
            elseif type(recorded) == "string" and recorded:find("%S") then
                version = recorded
            end
        end
        return {
            present = present,
            path    = path,
            version = version,
            action  = result[kind .. "_action"],
            message = result[kind .. "_message"],
            at      = tonumber(result.at) or nil,
        }
    end

    return {
        enabled       = settings.manageTools,
        auto_update   = settings.ytdlpAutoUpdate,
        bundle_ffmpeg = settings.bundleFfmpeg,
        bin_dir       = M.bin_dir(),
        job = job and {
            running  = true,
            stage    = job.stage,
            since    = job.started_at,
            seconds  = os.time() - job.started_at,
            activity = M.activity(),
        } or { running = false },
        last_status = result.status,
        message     = result.message,
        ytdlp  = info("ytdlp", M.ytdlp_path(), M.YTDLP_MIN_BYTES),
        ffmpeg = info("ffmpeg", M.ffmpeg_path(), M.FFMPEG_OUT_BYTES),
    }
end

---Called from on_load: download what is missing, update yt-dlp. Never blocks.
function M.startup()
    local ok, err = pcall(function()
        local settings = settings_mod.load()
        if not settings.manageTools then
            dbg.log("tools: management is off - a system yt-dlp is used")
            return
        end
        if job then
            return
        end
        local have_ytdlp = M.ytdlp_ready()
        local have_ffmpeg = (file_size(M.ffmpeg_path()) or 0) >= M.FFMPEG_OUT_BYTES
        local need_download = not have_ytdlp or (settings.bundleFfmpeg and not have_ffmpeg)
        if not need_download and not settings.ytdlpAutoUpdate then
            return
        end
        -- A download that cannot work on this system is not repeated at every
        -- Steam start; the settings button still forces one.
        local previous = read_kv_file(M.result_path()) or {}
        local ytdlp_download = not (previous.ytdlp_action == "failed" and previous.ytdlp_retry ~= "1")
        local started, reason = launch({
            download = ytdlp_download,
            update   = settings.ytdlpAutoUpdate,
            ffmpeg   = settings.bundleFfmpeg and 1 or 0,
        })
        if not started then
            remember({ status = "failed", ytdlp_retry = "0", message = reason })
        end
    end)
    if not ok then
        logger:error("tools: startup failed: " .. tostring(err))
    end
end

---Called when yt-dlp could not be found: retry a download that failed for
---network reasons, at most every RETRY_INTERVAL seconds.
function M.kick()
    if job or not last or last.ytdlp_retry ~= "1" or M.ytdlp_ready() then
        return
    end
    if (os.time() - (last.at or 0)) < M.RETRY_INTERVAL then
        return
    end
    dbg.log("tools: retrying a failed yt-dlp download")
    M.startup()
end

---Settings buttons: download/update "ytdlp", "ffmpeg" or "all".
---@return table {ok, started?, running?, reason?}
function M.update(tool)
    tool = tostring(tool or "all")
    if tool ~= "ytdlp" and tool ~= "ffmpeg" and tool ~= "all" then
        return { ok = false, reason = "unknown tool: " .. tool }
    end
    if not settings_mod.load().manageTools then
        return { ok = false, reason = "tool management is disabled - turn on 'Manage tools automatically' first" }
    end
    M.poll()
    if job then
        return { ok = true, started = false, running = true }
    end
    local started, reason = launch({
        download = tool ~= "ffmpeg",
        update   = tool ~= "ffmpeg",   -- a click always checks, even with the startup update off
        ffmpeg   = (tool == "ffmpeg") and 2 or 0,
    })
    if not started then
        return { ok = false, reason = reason }
    end
    return { ok = true, started = true }
end

---Test seams.
M._reset = function()
    platform_cache = nil
    job = nil
    last = nil
end
M._job = function() return job end
M._last = function() return last end

return M
