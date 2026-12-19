#!/bin/bash

# ============================================================================
# JENNA: THE DEVELOPMENT & SYNCHRONIZATION LIAISON (`jenna-sync.sh`)
# ============================================================================
# PLAIN-ENGLISH OVERVIEW (100-Level Course Guide):
#   Think of `jenna-sync.sh` ("Jenna") as the single "Publish Everything Safely"
#   button on your local workstation (`$HOME/Developer`). You NEVER run raw
#   `git push` directly inside `raggiesoft-servers/` or `raggiesoft-deployment-tools/`—
#   instead, you run Jenna (`./jenna-sync.sh --push -m "Commit Message"`), and she
#   orchestrates the entire RaggieSoft multi-repo & CDN release pipeline in order:
#
#   WHEN IT RUNS:
#     - `--pull`: Pulls the latest Git commits across all 15+ local repositories and
#       downloads any updated binary assets from DigitalOcean Spaces CDN (`rclone sync`).
#     - `--audit`: Runs read-only QA checks (broken asset references, orphan files,
#       network SEO/OpenGraph validation) without committing or pushing anything.
#     - `--push -m "Message" [-t "v1.0.0"] [--force]`: Runs the full pre-flight,
#       QA, build/compile (`paige.php`, `audrey.php`, CSS/JS minifiers, Next.js 16,
#       SvelteKit 2, Astro 6, Nuxt 4, Bootstrap 5, TypeScript, Web Awesome, Angular 19),
#       multi-repo Git commit + push, DigitalOcean Spaces CDN upload, and IndexNow ping!
#
#   WHAT INPUTS / REPOS IT READS & UPDATES:
#     - `raggiesoft-narratives` (Markdown novels & lore)
#     - `stardust-engine-cms` (Shared PHP 8.5 CMS core)
#     - `raggiesoft.com/www` + all 9 `raggiesoft.com/subdomains/*` apps
#     - `michaelpragsdale.com/www` (Angular 19 Zoneless engineering portfolio)
#     - `raggiesoft-deployment-tools` & `nginx-config`
#     - `raggiesoft-assets` -> mirrored via `rclone` to DigitalOcean Spaces (`assets.raggiesoft.com`)
#
#   KEY BASH / DEVOPS CONCEPTS EXPLAINED IN THIS FILE:
#     1. Self-Wrapping Process Replacement (`exec caffeinate -im "$0" --caffeinated "$@"`)
#     2. Zero-Interactive Environment Variables (`export CI=true`, `GIT_TERMINAL_PROMPT=0`)
#     3. OS-Level Hard Timeouts (`fork` + `setpgrp` + `SIGALRM` via `/usr/bin/perl`)
#     4. Automatic Network Fallback (SSH Port 22 -> SSH over HTTPS Port 443 -> Local-Only)
#     5. Binary Shadowing (`function git()` intercepting `git` via `command git "$@"`)
#     6. Structured POSIX Exit Codes (`ERRORLEVEL` 0, 1, 2, 3, 4)
# ============================================================================

# --- JENNA: THE DEVELOPMENT LIAISON (v7.3 - Force Push Edition) ---
# Usage: ./jenna-sync.sh --push -m "Message" [-t "v1.0.0"] [--force]
#        ./jenna-sync.sh --pull
#        ./jenna-sync.sh --audit
#        ./jenna-sync.sh --status

# --- OS-SPECIFIC OVERRIDES (`caffeinate` Sleep Prevention on macOS) ---
# HOW `exec` + `shift` SELF-WRAPPING WORKS IN BASH:
#   - `$OSTYPE` is built into Bash (`darwin*` = macOS, `linux-gnu*` = Linux, `msys` = Windows Git Bash).
#   - `command -v caffeinate > /dev/null` checks if Apple's `caffeinate` utility exists.
#   - When you run `./jenna-sync.sh --push -m "Msg"`, `$1` (the first argument) is `--push`,
#     NOT `--caffeinated`. So `exec caffeinate -im "$0" --caffeinated "$@"` REPLACES the current
#     Bash process (`exec` = no extra subshell PID!) with `caffeinate -im` (prevent idle & disk sleep),
#     which immediately re-launches this exact script (`"$0"`) with `--caffeinated` prepended in front
#     of all your original quoted arguments (`"$@"`).
#   - On that second entry, `$1` IS `--caffeinated`, so `shift` pops `$1` off the argument list
#     (sliding `$2` into `$1`, `$3` into `$2`, etc.) and the rest of the script runs normally while
#     macOS stays wide awake until Jenna exits!
if [[ "$OSTYPE" == "darwin"* ]] && command -v caffeinate > /dev/null; then
    # If we are not already wrapped, re-execute the script inside caffeinate
    if [ "$1" != "--caffeinated" ]; then
        echo "☕ JENNA: Pouring a cup of joe to keep the Mac awake during sync..."
        exec caffeinate -im "$0" --caffeinated "$@"
    fi
    # If we are wrapped, shift out the internal flag so the rest of the script functions normally
    if [ "$1" == "--caffeinated" ]; then
        shift
    fi
fi

# ============================================================================
# 0. ZERO-INTERACTIVE / AUTOMATIC "YES" ENVIRONMENT ENFORCEMENT
# ============================================================================
# HOW `export VAR=value` WORKS IN BASH:
#   A plain variable (`FOO=bar`) only exists inside this Bash script. Prefixing it
#   with `export` places it into the OS process environment block so EVERY child
#   program Jenna launches (`git`, `ssh`, `npm`, `npx`, `php`, `node`) inherits it!
#
# Guarantees that Jenna NEVER blocks or hangs waiting for keyboard input:
# 1. Node / npm / npx / Next.js / Angular / Astro / Nuxt / Vite:
#    - `npm_config_yes=true`: Automatically answers "Yes" to any npm/npx install or upgrade prompt.
#    - `CI=true`: Disables interactive CLI spinners, pagers, and first-run wizard prompts.
#    - `__NEXT_AGENT_UPGRADE=security`: Combined with `CI=true`, instructs Next.js 16.4+ (`nudge.js`)
#      not to pause on the interactive `cli-select` upgrade prompt or throw `SecurityFatalError`
#      during automated/agent builds while Jenna handles auto-upgrading Next.js directly.
#    - `NEXT_TELEMETRY_DISABLED=1`, `NG_CLI_ANALYTICS=false`, `NG_FORCE_TTY=false`,
#      `ASTRO_TELEMETRY_DISABLED=1`, `NUXT_TELEMETRY_DISABLED=1`, `NO_UPDATE_NOTIFIER=1`:
#      Suppresses framework telemetry & update-notifier prompts across all subdomains.
# 2. Git & SSH:
#    - `GIT_TERMINAL_PROMPT=0`: Never blocks on an interactive HTTPS username/password prompt.
#    - `GIT_MERGE_AUTOEDIT=no` & `GIT_EDITOR=true`: Never opens vim/nano during `git pull` merges
#      (`/usr/bin/true` is a tiny Unix program that immediately exits 0 without opening an editor!).
#    - `GIT_PAGER=cat` & `PAGER=cat`: Streams output straight to stdout instead of pausing in `less`.
#    - `GIT_SSH_COMMAND`: Enforces `BatchMode=yes` and `StrictHostKeyChecking=accept-new`
#      so SSH never pauses to ask `(yes/no/[fingerprint])` on rotated GitHub host keys.
# 3. Homebrew / GitHub CLI:
#    - `HOMEBREW_NO_AUTO_UPDATE=1`, `GH_PROMPT_DISABLED=1`: Disables CLI auto-update/interactive prompts.
# ============================================================================
export CI=true
export npm_config_yes=true
export npm_config_fund=false
export npm_config_audit=false
export npm_config_update_notifier=false
export NO_UPDATE_NOTIFIER=1
export NEXT_TELEMETRY_DISABLED=1
export __NEXT_AGENT_UPGRADE=security
export NG_CLI_ANALYTICS=false
export NG_FORCE_TTY=false
export ASTRO_TELEMETRY_DISABLED=1
export NUXT_TELEMETRY_DISABLED=1
export GIT_TERMINAL_PROMPT=0
export GIT_MERGE_AUTOEDIT=no
export GIT_EDITOR=true
export GIT_PAGER=cat
export PAGER=cat
export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
export GH_PROMPT_DISABLED=1

# --- WINDOWS 11 GIT BASH (`msys` / `cygwin`) CLI & PYTHON DISCOVERY SHIMS ---
# When running Jenna from Windows 11 Pro (including ARM64 Parallels VMs mounting `$HOME/Developer`
# at `Y:\`), auto-discover Node.js, GitHub CLI, WinGet PHP, and real Python (`py -3`) so Jenna
# never hits Windows's 0-byte `WindowsApps\python3.exe` Microsoft Store alias stub!
IS_WINDOWS_GIT_BASH=false
GIT_EXTRA_ARGS=()
if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
    IS_WINDOWS_GIT_BASH=true
    # `core.filemode=false` is mandatory over Parallels SMB (`Y:\`) so Windows NTFS/SMB never
    # strips Unix `100755` executable bits (`chmod +x`) or misreports clean repos as dirty!
    GIT_EXTRA_ARGS=(-c "safe.directory=*" -c "core.filemode=false")
    for win_bin_dir in "/c/Program Files/nodejs" "/c/Program Files/GitHub CLI"; do
        if [ -d "$win_bin_dir" ]; then
            export PATH="$win_bin_dir:$PATH"
        fi
    done
    if ! command -v php >/dev/null 2>&1 && [ -n "$LOCALAPPDATA" ]; then
        WIN_LOCALAPPDATA=$(cygpath -u "$LOCALAPPDATA" 2>/dev/null || echo "")
        if [ -n "$WIN_LOCALAPPDATA" ] && [ -d "$WIN_LOCALAPPDATA/Microsoft/WinGet/Packages" ]; then
            PHP_WINGET_EXE=$(find "$WIN_LOCALAPPDATA/Microsoft/WinGet/Packages" -maxdepth 3 -iname "php.exe" 2>/dev/null | head -n 1)
            if [ -n "$PHP_WINGET_EXE" ]; then
                export PATH="$(dirname "$PHP_WINGET_EXE"):$PATH"
            fi
        fi
    fi
    # Enable `mbstring` & `openssl` automatically on stock WinGet PHP builds where `php.ini`
    # leaves `extension=mbstring` commented out by default:
    REAL_PHP_BIN=$(type -P php 2>/dev/null || echo "")
    if [ -n "$REAL_PHP_BIN" ]; then
        WIN_PHP_EXT_DIR="$(cygpath -w "$(dirname "$REAL_PHP_BIN")/ext" 2>/dev/null)"
        function php() {
            "$REAL_PHP_BIN" -d "extension_dir=$WIN_PHP_EXT_DIR" -d extension=mbstring -d extension=openssl "$@"
        }
    fi
    function python3() {
        local win_py=""
        for cand in "/c/Users/$USERNAME/AppData/Local/Programs/Python"/Python3*/python.exe; do
            if [ -x "$cand" ]; then
                win_py="$cand"
                break
            fi
        done
        if [ -n "$win_py" ]; then
            "$win_py" "$@"
        elif command -v py >/dev/null 2>&1; then
            py -3 "$@"
        elif [ -x "/c/Users/$USERNAME/AppData/Local/Programs/Python/Launcher/py.exe" ]; then
            "/c/Users/$USERNAME/AppData/Local/Programs/Python/Launcher/py.exe" -3 "$@"
        else
            command python3 "$@"
        fi
    }
fi


# ============================================================================
# 1. ESTABLISH PATHS (Dynamically resolved across macOS, Linux, and Windows Git Bash)
# ============================================================================
# HOW `$(cd "$(dirname "$0")" && pwd)` FINDS THIS SCRIPT'S TRUE DIRECTORY:
#   - `$0` is the path used to invoke the script (e.g., `./raggiesoft-deployment-tools/jenna-sync.sh`).
#   - `dirname "$0"` strips the filename (`./raggiesoft-deployment-tools`).
#   - Running `cd ... && pwd` inside `$(...)` (a subshell command substitution) resolves
#     relative `.` or `..` segments into an absolute path (`/Users/michael/Developer/raggiesoft-deployment-tools`)
#     without changing the parent script's current working directory!
WORKSPACE_DIR=$(cd "$(dirname "$0")" && pwd)
PARENT_ROOT=$(cd "$WORKSPACE_DIR/.." && pwd)
# `[ -d ... ]` tests whether a directory exists on disk (supporting both monorepo and flat layouts):
if [ -d "$PARENT_ROOT/raggiesoft-servers" ]; then
    SERVER_ROOT="$PARENT_ROOT/raggiesoft-servers"
else
    SERVER_ROOT="$PARENT_ROOT"
fi
ASSETS_ROOT="$SERVER_ROOT/raggiesoft-assets"

# Map every web property, subdomain, CMS, narratives repo, and config directory:
HUB_ROOT="$SERVER_ROOT/raggiesoft.com/www"
CMS_ROOT="$SERVER_ROOT/stardust-engine-cms"
if [ -d "$SERVER_ROOT/raggiesoft-novels" ]; then
    NARRATIVES_ROOT="$SERVER_ROOT/raggiesoft-novels"
else
    NARRATIVES_ROOT="$SERVER_ROOT/raggiesoft-narratives"
fi
NEBULAE_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/nebulae"
BOOKS_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/books"
LORE_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/lore"
MUSIC_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/music"
ENGINEROOM_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/engineroom"
STARDUST_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/stardust"
CORPORATE_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/corporate"
STORETRAINER_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/storetrainer"
BACKSTAGE_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/backstage"
PLANETARIUM_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/planetarium"
CEDARRUN_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/cedarrun"
CROSSROADS_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/crossroads"
WAYSTATION_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/waystation"
JESSICA_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/jessica"
UPDATES_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/updates"
GREATBEYOND_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/greatbeyond"
VALDAURA_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/valdaura"
PIERALTA_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/pieralta"
STORE_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/store"
SETTINGS_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/settings"
LAUNCHER_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/launcher"
A11Y_ROOT="$SERVER_ROOT/raggiesoft.com/subdomains/a11y"
PORTFOLIO_ROOT="$SERVER_ROOT/michaelpragsdale.com/www"
DEPLOYMENT_TOOLS_ROOT="$WORKSPACE_DIR"
NGINX_CONFIG_ROOT="$SERVER_ROOT/nginx-config"
DESKTOP_APPS_ROOT="$PARENT_ROOT/desktop-apps"
DESKTOP_STORETRAINER_ROOT="$DESKTOP_APPS_ROOT/storetrainer"
DESKTOP_A11Y_STUDIO_ROOT="$DESKTOP_APPS_ROOT/accessibility-studio"
DESKTOP_DELIVERY_STUDIO_ROOT="$DESKTOP_APPS_ROOT/delivery-studio"
RAGGIESOFT_STUDIO_WEB_ROOT="$SERVER_ROOT/raggiesoftstudio.com/www"
RAGGIESOFT_DEV_WEB_ROOT="$SERVER_ROOT/raggiesoft.dev/www"
GITHUB_PROFILE_ROOT="$SERVER_ROOT/raggiesoft-github-profile"
LOGS_DIR="$WORKSPACE_DIR/logs"

# ============================================================================
# 2. DETECT RCLONE (Cloud Storage Sync Engine for DigitalOcean Spaces S3 CDN)
# ============================================================================
# `rclone` is the command-line "rsync for cloud storage" that syncs `raggiesoft-assets/`
# to our DigitalOcean Spaces bucket (`do-spaces:assets.raggiesoft.com`).
# - On Windows Git Bash (`$OSTYPE` is `msys` or `cygwin`), look for bundled `rclone.exe`.
# - On macOS / Linux, check `PATH` first (`command -v rclone &> /dev/null` silences both
#   stdout and stderr), then fall back to `build-tools/rclone/rclone`.
RCLONE_BIN=""
RCLONE_CONF="$WORKSPACE_DIR/build-tools/rclone/rclone.conf"

if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
    if [ -f "$WORKSPACE_DIR/build-tools/rclone/rclone.exe" ]; then
        RCLONE_BIN="$WORKSPACE_DIR/build-tools/rclone/rclone.exe"
    else
        echo "👱‍♀️ JENNA: I can't find rclone.exe! Check build-tools?"
        exit 1
    fi
else
    if command -v rclone &> /dev/null; then
        RCLONE_BIN="rclone"
    elif [ -f "$WORKSPACE_DIR/build-tools/rclone/rclone" ]; then
        RCLONE_BIN="$WORKSPACE_DIR/build-tools/rclone/rclone"
    else
        echo "👱‍♀️ JENNA: I can't find the rclone binary anywhere!"
        exit 1
    fi
fi

# `[ ! -f "$RCLONE_CONF" ]` (`!` = NOT, `-f` = regular file exists) aborts early if credentials are missing:
if [ ! -f "$RCLONE_CONF" ]; then
    echo "👱‍♀️ JENNA: Uh oh, I'm missing my credentials (rclone.conf)!"
    exit 1
fi

# On macOS (`darwin`), Go's `crypto/x509` delegates certificate verification to Apple
# `Security.framework` and ignores `SSL_CERT_FILE` / `CURL_CA_BUNDLE` (`golang/go#24652`)
# unless `--ca-cert` is passed explicitly on the CLI. When running inside an environment
# that exports `SSL_CERT_FILE` or `CURL_CA_BUNDLE` (such as Antigravity's local TLS proxy),
# forward `--ca-cert` to `rclone` so it honors the exact same CA bundle as `curl`, `git`, and `node`:
RCLONE_TLS_FLAGS=()
if [ -n "${SSL_CERT_FILE:-}" ] && [ -f "${SSL_CERT_FILE}" ]; then
    RCLONE_TLS_FLAGS=(--ca-cert "${SSL_CERT_FILE}")
elif [ -n "${CURL_CA_BUNDLE:-}" ] && [ -f "${CURL_CA_BUNDLE}" ]; then
    RCLONE_TLS_FLAGS=(--ca-cert "${CURL_CA_BUNDLE}")
fi

# 3. JENNA'S BRAIN (Functions & ERRORLEVEL Exit Code Contract)
# ============================================================================
# HOW POSIX EXIT CODES (`0`–`255`) WORK:
#   Every CLI program returns an integer exit status (`$?` in Bash, `%ERRORLEVEL%` on Windows)
#   when it finishes: `0` universally means "100% success", while non-zero integers encode
#   specific failure modes so calling scripts (`studio.sh`, CI runners) know what happened.
#   `readonly` locks these constants so nothing later in the script can accidentally overwrite them!
#
# MS-DOS / POSIX Exit Code Table (ERRORLEVEL):
#   0 = ERR_SUCCESS                    (100% complete: Builds + GitHub + CDN all succeeded)
#   1 = ERR_FATAL_BUILD_OR_QA          (Missing args/binaries, QA fail, duplicate tag, or build error)
#   2 = ERR_GITHUB_SYNC_FAILED         (Local build & CDN succeeded, but GitHub push/pull failed or was unreachable)
#   3 = ERR_CDN_SYNC_FAILED            (Local build & GitHub succeeded, but DO Spaces rclone failed or was unreachable)
#   4 = ERR_NETWORK_OFFLINE_LOCAL_ONLY (Both GitHub and DO Spaces were unreachable/failed; committed locally only)
# ============================================================================
readonly ERR_SUCCESS=0
readonly ERR_FATAL_BUILD_OR_QA=1
readonly ERR_GITHUB_SYNC_FAILED=2
readonly ERR_CDN_SYNC_FAILED=3
readonly ERR_NETWORK_OFFLINE_LOCAL_ONLY=4

# Global Connectivity & Error State Flags (Populated by 5-second pre-flight probes & sync steps)
CAN_PUSH_GITHUB=true
CAN_SYNC_CDN=true
GITHUB_SYNC_HAD_ERROR=false
CDN_SYNC_HAD_ERROR=false

# Evaluates the cumulative network flags at the very end of `--pull` or `--push` and exits with the exact code:
function finalize_jenna_exit() {
    if [ "$GITHUB_SYNC_HAD_ERROR" = true ] && [ "$CDN_SYNC_HAD_ERROR" = true ]; then
        echo "⚠️  JENNA EXIT STATUS: ERRORLEVEL=$ERR_NETWORK_OFFLINE_LOCAL_ONLY (ERR_NETWORK_OFFLINE_LOCAL_ONLY — Built & committed locally; both GitHub & CDN unreachable/failed)."
        exit "$ERR_NETWORK_OFFLINE_LOCAL_ONLY"
    elif [ "$GITHUB_SYNC_HAD_ERROR" = true ]; then
        echo "⚠️  JENNA EXIT STATUS: ERRORLEVEL=$ERR_GITHUB_SYNC_FAILED (ERR_GITHUB_SYNC_FAILED — CDN synced, but GitHub push/pull failed or was unreachable)."
        exit "$ERR_GITHUB_SYNC_FAILED"
    elif [ "$CDN_SYNC_HAD_ERROR" = true ]; then
        echo "⚠️  JENNA EXIT STATUS: ERRORLEVEL=$ERR_CDN_SYNC_FAILED (ERR_CDN_SYNC_FAILED — GitHub synced, but DigitalOcean Spaces rclone failed or was unreachable)."
        exit "$ERR_CDN_SYNC_FAILED"
    else
        echo "✅ JENNA EXIT STATUS: ERRORLEVEL=$ERR_SUCCESS (ERR_SUCCESS — 100% of builds, GitHub repos, and CDN assets synced)."
        exit "$ERR_SUCCESS"
    fi
}

# ============================================================================
# 3B. MULTI-THREAD STAGE-AWARE CONCURRENCY GUARDRAIL (`ai-staging/.jenna-sync.lock`)
# ============================================================================
# WHY THIS EXISTS (PLAIN-ENGLISH CONCURRENCY LESSON):
#   When multiple AI threads or terminals work in `$HOME/Developer` at the same time,
#   two concurrent `jenna-sync.sh --push` processes would otherwise collide on
#   `.git/index.lock`, overwrite `dist/` folders mid-build, or race on `rclone sync`.
#
#   Using an atomic `mkdir` mutex directory inside `$PARENT_ROOT/ai-staging/.jenna-sync.lock`
#   works across macOS, Linux, Windows Git Bash (`Y:\`), AND inside sandboxed AI
#   sessions where `ps` is restricted! Even better, tracking TWO distinct phases lets
#   a second thread make the smartest decision automatically:
#     1. `PRE_SNAPSHOT` (Preflight, QA, Sitemap, Paige, eBooks, Resume Gate — BEFORE
#        any `git add`/`commit` or `rclone sync` has started):
#        -> The active Jenna session WILL grab 100% of our already-saved workspace edits!
#        -> Fold our commit note into `co_messages.txt` and SKIP the duplicate run (`exit 0`).
#     2. `COMMITTING_AND_PUSHING` (Already past the snapshot boundary — committing/pushing
#        individual repos or syncing the CDN, so edits to already-visited repos could be missed):
#        -> PAUSE and wait cleanly until the active Jenna session finishes, then check
#           `has_unsynced_workspace_changes`: if she already caught everything, skip (`exit 0`);
#           otherwise acquire the lock and push whatever remained!
# ============================================================================
JENNA_LOCK_DIR="$PARENT_ROOT/ai-staging/.jenna-sync.lock"
JENNA_LOCK_OWNER_FILE="$JENNA_LOCK_DIR/owner.env"
JENNA_LOCK_COMSG_FILE="$JENNA_LOCK_DIR/co_messages.txt"
JENNA_OWNS_LOCK=false
JENNA_LOCK_STARTED_EPOCH=0
JENNA_LOCK_MODE=""
JENNA_SCOPE_KEY="all"
ONLY_TARGETS=""
EXCLUDE_TARGETS=""

ACTIVE_LOCK_PID=""
ACTIVE_LOCK_HOST=""
ACTIVE_LOCK_MODE=""
ACTIVE_LOCK_SCOPE="all"
ACTIVE_LOCK_PHASE=""
ACTIVE_LOCK_STEP=""
ACTIVE_LOCK_STARTED=0
ACTIVE_LOCK_HEARTBEAT=0

# ============================================================================
# TARGET / DOMAIN SCOPING ENGINE (`--only <csv>` & `--exclude <csv>`)
# ============================================================================
# Prevents multi-agent / multi-OS collisions (e.g., macOS pushing Books & Narratives
# while Windows compiles RaggieSoft Studio C++20 desktop apps) by allowing Jenna to
# build, lint, commit, and push ONLY the requested repositories or domain preset!
#
# Presets:
#   - `creative`   : hub,cms,narratives,nebulae,books,lore,music,engineroom,stardust,
#                    corporate,backstage,planetarium,cedarrun,crossroads,waystation,jessica,assets
#   - `books-only` : narratives,books,lore,crossroads,cedarrun,jessica,hub,cms,assets
#   - `music-only` : music,engineroom,stardust,backstage,planetarium,hub,assets
#   - `desktop`    : delivery-studio,accessibility-studio,storetrainer
#   - `studio`     : delivery-studio,accessibility-studio,storetrainer,a11y-web,
#                    studio-web,dev-web,launcher,assets
function normalize_target_token() {
    local tok
    tok="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    case "$tok" in
        all|everything|"*") echo "all" ;;
        creative|narratives-and-books|media|consumer)
            echo "hub cms narratives nebulae books lore music engineroom stardust corporate backstage planetarium cedarrun crossroads waystation jessica updates greatbeyond valdaura pieralta store settings assets" ;;
        books-only|books-and-narratives|book-push)
            echo "narratives books lore crossroads cedarrun jessica updates greatbeyond valdaura pieralta hub cms assets" ;;
        music-only|music-push)
            echo "music engineroom stardust store backstage planetarium updates hub assets" ;;
        desktop|desktop-apps)
            echo "delivery-studio accessibility-studio storetrainer updates" ;;
        studio|b2b)
            echo "delivery-studio accessibility-studio storetrainer a11y-web studio-web dev-web launcher updates assets" ;;
        www|raggiesoft.com|hub) echo "hub" ;;
        stardust-engine-cms|cms) echo "cms" ;;
        novels|raggiesoft-narratives|narratives) echo "narratives" ;;
        nebulae|nebulae.raggiesoft.com) echo "nebulae" ;;
        books|books.raggiesoft.com) echo "books" ;;
        lore|lore.raggiesoft.com) echo "lore" ;;
        music|music.raggiesoft.com) echo "music" ;;
        engineroom|engineroom.raggiesoft.com) echo "engineroom" ;;
        stardust|stardust.raggiesoft.com) echo "stardust" ;;
        corporate|corporate.raggiesoft.com) echo "corporate" ;;
        storetrainer-web|storetrainer.raggiesoft.com) echo "storetrainer-web" ;;
        backstage|backstage.raggiesoft.com) echo "backstage" ;;
        planetarium|planetarium.raggiesoft.com|raggiesoft-planetarium) echo "planetarium" ;;
        cedarrun|cedarrun.raggiesoft.com) echo "cedarrun" ;;
        crossroads|crossroads.raggiesoft.com) echo "crossroads" ;;
        waystation|waystation.raggiesoft.com) echo "waystation" ;;
        jessica|jessica.raggiesoft.com) echo "jessica" ;;
        updates|updates.raggiesoft.com|raggiesoft-updates) echo "updates" ;;
        greatbeyond|great-beyond|greatbeyond.raggiesoft.com|raggiesoft-greatbeyond) echo "greatbeyond" ;;
        valdaura|valdaura.raggiesoft.com|raggiesoft-valdaura) echo "valdaura" ;;
        pieralta|pieralta.raggiesoft.com|raggiesoft-pieralta) echo "pieralta" ;;
        store|store.raggiesoft.com|raggiesoft-store) echo "store" ;;
        settings|settings.raggiesoft.com|raggiesoft-settings) echo "settings" ;;
        launcher|launcher.raggiesoft.com) echo "launcher" ;;
        a11y|a11y-web|accessibility-studio-web) echo "a11y-web" ;;
        studio-web|raggiesoftstudio.com|raggiesoft-studio) echo "studio-web" ;;
        dev-web|raggiesoft.dev|raggiesoft-dev) echo "dev-web" ;;
        portfolio|michaelpragsdale.com) echo "portfolio" ;;
        deployment-tools|raggiesoft-deployment-tools|tools|jenna) echo "deployment-tools" ;;
        nginx|nginx-config) echo "nginx-config" ;;
        storetrainer|desktop-storetrainer) echo "storetrainer" ;;
        accessibility-studio|desktop-a11y|a11y-desktop) echo "accessibility-studio" ;;
        delivery-studio|desktop-delivery-studio|installer-studio|desktop-installer-studio|showcase-studio|launcher-studio) echo "delivery-studio" ;;
        github-profile|profile|raggiesoft-github-profile) echo "github-profile" ;;
        assets|cdn|raggiesoft-assets|spaces) echo "assets" ;;
        *) echo "$tok" ;;
    esac
}

RESOLVED_ONLY_SET=""
RESOLVED_EXCLUDE_SET=""

function init_target_scope() {
    RESOLVED_ONLY_SET=""
    RESOLVED_EXCLUDE_SET=""
    local item
    if [ -n "$ONLY_TARGETS" ]; then
        IFS=',' read -ra raw_only <<< "$ONLY_TARGETS"
        for item in "${raw_only[@]}"; do
            [ -n "$item" ] && RESOLVED_ONLY_SET="$RESOLVED_ONLY_SET $(normalize_target_token "$item") "
        done
    fi
    if [ -n "$EXCLUDE_TARGETS" ]; then
        IFS=',' read -ra raw_excl <<< "$EXCLUDE_TARGETS"
        for item in "${raw_excl[@]}"; do
            [ -n "$item" ] && RESOLVED_EXCLUDE_SET="$RESOLVED_EXCLUDE_SET $(normalize_target_token "$item") "
        done
    fi

    if [ -z "$ONLY_TARGETS" ] && [ -z "$EXCLUDE_TARGETS" ]; then
        JENNA_SCOPE_KEY="all"
    else
        JENNA_SCOPE_KEY="$(printf '%s__excl_%s' "${ONLY_TARGETS:-all}" "${EXCLUDE_TARGETS:-none}" | tr -cs 'A-Za-z0-9_-' '-' | sed -e 's/^-//' -e 's/-$//')"
    fi

    # If a scoped run does NOT touch shared `assets` (`rclone sync`) and is not `all`,
    # give it an isolated per-scope lock directory so e.g. `--only deployment-tools` or
    # `--only delivery-studio` never blocks or collides with a concurrent book push!
    if [ "$JENNA_SCOPE_KEY" != "all" ] && ! target_enabled "assets"; then
        JENNA_LOCK_DIR="$PARENT_ROOT/ai-staging/.jenna-sync-${JENNA_SCOPE_KEY}.lock"
        JENNA_LOCK_OWNER_FILE="$JENNA_LOCK_DIR/owner.env"
        JENNA_LOCK_COMSG_FILE="$JENNA_LOCK_DIR/co_messages.txt"
    fi
}

function target_enabled() {
    local slug="$1"
    if [[ -n "$RESOLVED_EXCLUDE_SET" && "$RESOLVED_EXCLUDE_SET" == *" $slug "* ]]; then
        return 1
    fi
    if [[ -z "$RESOLVED_ONLY_SET" || "$RESOLVED_ONLY_SET" == *" all "* ]]; then
        return 0
    fi
    [[ "$RESOLVED_ONLY_SET" == *" $slug "* ]]
}

function any_web_or_server_target_enabled() {
    local s
    for s in hub cms narratives nebulae books lore music engineroom stardust corporate storetrainer-web backstage planetarium cedarrun crossroads waystation jessica updates greatbeyond valdaura pieralta store settings launcher a11y-web studio-web dev-web portfolio nginx-config; do
        if target_enabled "$s"; then
            return 0
        fi
    done
    return 1
}

function release_jenna_lock() {
    if [ "$JENNA_OWNS_LOCK" = true ] && [ -d "$JENNA_LOCK_DIR" ]; then
        rm -rf "$JENNA_LOCK_DIR" 2>/dev/null || true
        JENNA_OWNS_LOCK=false
    fi
}
trap release_jenna_lock EXIT INT TERM HUP

function update_jenna_lock_state() {
    local phase="$1"
    local step="$2"
    if [ "$JENNA_OWNS_LOCK" != true ] || [ ! -d "$JENNA_LOCK_DIR" ]; then
        return 0
    fi
    local now_epoch cur_host tmp_file
    now_epoch="$(date +%s)"
    cur_host="$(hostname 2>/dev/null || echo localhost)"
    tmp_file="$JENNA_LOCK_DIR/owner.env.tmp.$$"
    {
        printf 'LOCK_PID=%s\n' "$$"
        printf 'LOCK_HOST=%s\n' "$cur_host"
        printf 'LOCK_MODE=%s\n' "$JENNA_LOCK_MODE"
        printf 'LOCK_SCOPE=%s\n' "$JENNA_SCOPE_KEY"
        printf 'LOCK_PHASE=%s\n' "$phase"
        printf 'LOCK_STEP=%s\n' "$step"
        printf 'LOCK_STARTED_EPOCH=%s\n' "$JENNA_LOCK_STARTED_EPOCH"
        printf 'LOCK_HEARTBEAT_EPOCH=%s\n' "$now_epoch"
    } > "$tmp_file" 2>/dev/null && mv -f "$tmp_file" "$JENNA_LOCK_OWNER_FILE" 2>/dev/null || true
}

function read_jenna_lock_metadata() {
    ACTIVE_LOCK_PID=""
    ACTIVE_LOCK_HOST="unknown"
    ACTIVE_LOCK_MODE="push"
    ACTIVE_LOCK_SCOPE="all"
    ACTIVE_LOCK_PHASE="COMMITTING_AND_PUSHING"
    ACTIVE_LOCK_STEP="unknown"
    ACTIVE_LOCK_STARTED=0
    ACTIVE_LOCK_HEARTBEAT=0
    if [ ! -f "$JENNA_LOCK_OWNER_FILE" ]; then
        return 1
    fi
    local line key val
    while IFS='=' read -r key val; do
        val="${val%$'\r'}"
        case "$key" in
            LOCK_PID) ACTIVE_LOCK_PID="$val" ;;
            LOCK_HOST) ACTIVE_LOCK_HOST="$val" ;;
            LOCK_MODE) ACTIVE_LOCK_MODE="$val" ;;
            LOCK_SCOPE) ACTIVE_LOCK_SCOPE="$val" ;;
            LOCK_PHASE) ACTIVE_LOCK_PHASE="$val" ;;
            LOCK_STEP) ACTIVE_LOCK_STEP="$val" ;;
            LOCK_STARTED_EPOCH) ACTIVE_LOCK_STARTED="$val" ;;
            LOCK_HEARTBEAT_EPOCH) ACTIVE_LOCK_HEARTBEAT="$val" ;;
        esac
    done < "$JENNA_LOCK_OWNER_FILE"
    return 0
}

function check_jenna_lock_alive() {
    local now_epoch cur_host
    now_epoch="$(date +%s)"
    cur_host="$(hostname 2>/dev/null || echo localhost)"

    if [ -d "$JENNA_LOCK_DIR" ]; then
        if ! read_jenna_lock_metadata; then
            # Newly created lock dir may still be writing `owner.env` for a few milliseconds:
            sleep 1
            if ! read_jenna_lock_metadata; then
                rm -rf "$JENNA_LOCK_DIR" 2>/dev/null || true
                return 1
            fi
        fi

        # If on the same host AND `ps` is permitted in this shell, verify PID liveness directly:
        if [ "$ACTIVE_LOCK_HOST" = "$cur_host" ] && [ -n "$ACTIVE_LOCK_PID" ] && ps -p "$$" >/dev/null 2>&1; then
            if ! ps -p "$ACTIVE_LOCK_PID" >/dev/null 2>&1; then
                echo "🧹 JENNA CONCURRENCY GUARD: Reaping stale lock from exited PID $ACTIVE_LOCK_PID."
                rm -rf "$JENNA_LOCK_DIR" 2>/dev/null || true
                return 1
            fi
        fi

        # Cross-VM / sandboxed safety valve: reap locks with no heartbeat for > 30 minutes (1800s):
        if [ "$ACTIVE_LOCK_HEARTBEAT" -gt 0 ] 2>/dev/null && [ $((now_epoch - ACTIVE_LOCK_HEARTBEAT)) -gt 1800 ]; then
            echo "🧹 JENNA CONCURRENCY GUARD: Reaping expired lock (>30m old, PID $ACTIVE_LOCK_PID on $ACTIVE_LOCK_HOST)."
            rm -rf "$JENNA_LOCK_DIR" 2>/dev/null || true
            return 1
        fi
        return 0
    fi

    # Fallback check for any pre-lock `jenna-sync.sh` process when `ps` is available:
    if ps -axo pid=,ppid=,command= >/dev/null 2>&1; then
        local ext_pid
        ext_pid="$(ps -axo pid=,ppid=,command= 2>/dev/null | awk -v me="$$" -v par="$PPID" '
            /jenna-sync\.sh/ && /--(push|pull)/ && !/--status/ && !/--audit/ {
                if ($1 != me && $1 != par && $2 != me) { print $1; exit }
            }
        ')"
        if [ -n "$ext_pid" ]; then
            ACTIVE_LOCK_PID="$ext_pid"
            ACTIVE_LOCK_HOST="$cur_host"
            ACTIVE_LOCK_MODE="push"
            ACTIVE_LOCK_PHASE="COMMITTING_AND_PUSHING"
            ACTIVE_LOCK_STEP="external_running_process"
            ACTIVE_LOCK_STARTED="$now_epoch"
            ACTIVE_LOCK_HEARTBEAT="$now_epoch"
            return 0
        fi
    fi

    return 1
}

function has_unsynced_workspace_changes() {
    local repo
    local all_repos=(
        "$HUB_ROOT" "$CMS_ROOT" "$NARRATIVES_ROOT" "$NEBULAE_ROOT" "$BOOKS_ROOT"
        "$LORE_ROOT" "$MUSIC_ROOT" "$ENGINEROOM_ROOT" "$STARDUST_ROOT" "$CORPORATE_ROOT"
        "$STORETRAINER_ROOT" "$BACKSTAGE_ROOT" "$PLANETARIUM_ROOT" "$CEDARRUN_ROOT" "$CROSSROADS_ROOT"
        "$WAYSTATION_ROOT" "$JESSICA_ROOT" "$UPDATES_ROOT" "$GREATBEYOND_ROOT" "$VALDAURA_ROOT" "$PIERALTA_ROOT" "$STORE_ROOT" "$SETTINGS_ROOT" "$LAUNCHER_ROOT" "$A11Y_ROOT"
        "$PORTFOLIO_ROOT" "$RAGGIESOFT_STUDIO_WEB_ROOT" "$RAGGIESOFT_DEV_WEB_ROOT"
        "$DEPLOYMENT_TOOLS_ROOT" "$NGINX_CONFIG_ROOT" "$DESKTOP_STORETRAINER_ROOT"
        "$DESKTOP_INSTALLER_STUDIO_ROOT" "$GITHUB_PROFILE_ROOT" "$ASSETS_ROOT"
    )
    for repo in "${all_repos[@]}"; do
        if [ -d "$repo/.git" ]; then
            if [ -n "$(command git "${GIT_EXTRA_ARGS[@]}" -C "$repo" status --porcelain 2>/dev/null)" ]; then
                return 0
            fi
            if [ -n "$(command git "${GIT_EXTRA_ARGS[@]}" -C "$repo" log origin/main..HEAD 2>/dev/null)" ]; then
                return 0
            fi
        fi
    done
    return 1
}

function show_jenna_status() {
    if check_jenna_lock_alive; then
        local now_epoch elapsed
        now_epoch="$(date +%s)"
        elapsed=$(( ACTIVE_LOCK_STARTED > 0 ? now_epoch - ACTIVE_LOCK_STARTED : 0 ))
        echo "🟢 JENNA STATUS: RUNNING (PID $ACTIVE_LOCK_PID on $ACTIVE_LOCK_HOST • ${elapsed}s elapsed • mode=$ACTIVE_LOCK_MODE • phase=$ACTIVE_LOCK_PHASE • step=$ACTIVE_LOCK_STEP)"
        if [ "$ACTIVE_LOCK_MODE" = "push" ] && [ "$ACTIVE_LOCK_PHASE" = "PRE_SNAPSHOT" ]; then
            echo "   -> Advice: Active run has NOT committed repos yet; she WILL scoop up current workspace edits automatically (safe to skip duplicate --push)."
        else
            echo "   -> Advice: Active run is already past the snapshot point; invoking --push now will automatically PAUSE until she finishes and then sync any remaining edits."
        fi
    else
        echo "⚪ JENNA STATUS: IDLE (no active Jenna sync session)."
    fi
}

function acquire_jenna_lock() {
    local requested_mode="$1"
    mkdir -p "$PARENT_ROOT/ai-staging" 2>/dev/null || true
    local announced_wait=false

    while true; do
        if ! check_jenna_lock_alive && mkdir "$JENNA_LOCK_DIR" 2>/dev/null; then
            JENNA_OWNS_LOCK=true
            JENNA_LOCK_STARTED_EPOCH="$(date +%s)"
            JENNA_LOCK_MODE="$requested_mode"
            update_jenna_lock_state "PRE_SNAPSHOT" "initializing"
            return 0
        fi

        if check_jenna_lock_alive; then
            # Case A: Both caller and active owner are `--push` with the SAME scope, and active owner is STILL in
            # `PRE_SNAPSHOT` (before Step 3.9/Step 4 Git commits & CDN sync). She will scoop up
            # 100% of our scoped files automatically! (Different `--only` scopes wait instead of skipping!)
            if [ "$requested_mode" = "push" ] && [ "$ACTIVE_LOCK_MODE" = "push" ] && [ "$ACTIVE_LOCK_SCOPE" = "$JENNA_SCOPE_KEY" ] && [ "$ACTIVE_LOCK_PHASE" = "PRE_SNAPSHOT" ] && [ -z "$TAG_NAME" ] && [ -z "$FORCE_FLAG" ]; then
                if [ -n "$COMMIT_MSG" ] && [ -d "$JENNA_LOCK_DIR" ]; then
                    printf '%s\n' "$COMMIT_MSG" >> "$JENNA_LOCK_COMSG_FILE" 2>/dev/null || true
                fi
                echo "🤝 JENNA CONCURRENCY GUARD: Active Jenna session (PID $ACTIVE_LOCK_PID on $ACTIVE_LOCK_HOST, step=$ACTIVE_LOCK_STEP) is still in PRE_SNAPSHOT."
                echo "   -> She hasn't snapshotted Git repos or CDN assets yet and WILL grab 100% of what we just built!"
                echo "   -> Skipping duplicate Jenna invocation cleanly."
                exit "$ERR_SUCCESS"
            fi

            # Case B: Active owner is already in `COMMITTING_AND_PUSHING` (or `pull`), so she may
            # have already passed one or more repositories we edited. Pause until she finishes!
            if [ "$announced_wait" = false ]; then
                echo "⏳ JENNA CONCURRENCY GUARD: Active Jenna session (PID $ACTIVE_LOCK_PID on $ACTIVE_LOCK_HOST, phase=$ACTIVE_LOCK_PHASE, step=$ACTIVE_LOCK_STEP) is already past the snapshot point."
                echo "   -> Pausing until she finishes so none of our new workspace changes get missed..."
                announced_wait=true
            fi
            sleep 3
        else
            sleep 1
        fi

        # Once the active session finishes after we waited, check whether anything still needs pushing!
        if [ "$announced_wait" = true ] && ! check_jenna_lock_alive; then
            if [ "$requested_mode" = "push" ] && [ "$JENNA_SCOPE_KEY" = "all" ] && [ -z "$TAG_NAME" ] && [ -z "$FORCE_FLAG" ] && ! has_unsynced_workspace_changes; then
                echo "✅ JENNA CONCURRENCY GUARD: The preceding Jenna session already captured and pushed 100% of workspace changes! Nothing left to push."
                exit "$ERR_SUCCESS"
            fi
            echo "▶️  JENNA CONCURRENCY GUARD: Previous session finished and unsynced workspace edits remain — acquiring lock and shipping now!"
            announced_wait=false
        fi
    done
}

# ============================================================================
# Helper: run_with_timeout <seconds> <command...>
# ============================================================================
# WHY MACOS NEEDS THIS PERL WATCHDOG (`timeout` isn't installed by default on macOS!):
#   Linux ships GNU `timeout`, and macOS does not. Furthermore, user-space `--timeout` flags
#   can still hang inside OS kernel DNS resolution or blackholed hotel/cafe WiFi firewalls.
#   Here, `/usr/bin/perl` (installed on every Mac & Linux system) acts as a tiny OS watchdog:
#     - `fork()` spawns a child process (`$pid == 0`), puts it in a dedicated process group
#       (`setpgrp(0, 0)`), and `exec @ARGV` runs the target command.
#     - In the parent process, `alarm $t` sets a kernel hardware timer for `$secs` seconds.
#     - If the timer fires (`$SIG{ALRM}`) before `waitpid` finishes, `kill -9, $pid` sends
#       an unblockable `SIGKILL` and exits with code `124` (the POSIX convention for timeout).
#     - Otherwise `alarm 0` cancels the timer and `$? >> 8` extracts the child's real exit code!
function run_with_timeout() {
    local secs="$1"
    shift
    # Use native GNU `timeout` when present (Linux & Windows Git Bash), falling back to Perl on macOS:
    if command -v timeout >/dev/null 2>&1; then
        timeout "$secs" "$@"
        return $?
    fi
    /usr/bin/perl -e '
        my $t = shift @ARGV;
        my $pid = fork();
        if ($pid == 0) { setpgrp(0, 0); exec @ARGV; exit 127; }
        local $SIG{ALRM} = sub { kill -9, $pid; exit 124; };
        alarm $t;
        waitpid($pid, 0);
        alarm 0;
        exit($? >> 8);
    ' "$secs" "$@"
}

# ============================================================================
# Helper: run_github_preflight (5-Second Automatic GitHub Probe)
# ============================================================================
# Automatically probes GitHub reachability within 5 seconds:
# 1. Tests standard SSH on Port 22 (`ssh -T git@github.com`, where `2>&1` merges stderr into
#    stdout because GitHub prints `"Hi <user>! You've successfully authenticated"` on stderr!).
# 2. If Port 22 is blocked by a campus/cafe firewall, automatically falls back to GitHub's
#    official SSH-over-HTTPS endpoint (`ssh.github.com` on Port `443`) and updates `GIT_SSH_COMMAND`!
# 3. Also tests HTTPS git reachability (`command git ls-remote`) within 5 seconds.
# 4. If completely offline, sets `CAN_PUSH_GITHUB=false` so Jenna still builds and commits
#    locally while cleanly skipping network `git push/pull/fetch` commands.
function run_github_preflight() {
    echo "👱‍♀️ JENNA: Running 5-second GitHub pre-flight check..."
    # Abort stalled HTTP transfers if throughput drops below 1,000 bytes/sec for 5 seconds:
    export GIT_HTTP_LOW_SPEED_LIMIT=1000
    export GIT_HTTP_LOW_SPEED_TIME=5

    local ssh_ok=false
    local out22
    out22=$(run_with_timeout 5 ssh -T -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=accept-new git@github.com 2>&1)
    if echo "$out22" | grep -qi "successfully authenticated"; then
        ssh_ok=true
        echo "      ✓ GitHub SSH (Port 22) reachable."
    fi

    # Automatic Port 443 SSH fallback when Port 22 is firewalled:
    if [ "$ssh_ok" = false ]; then
        local out443
        out443=$(run_with_timeout 5 ssh -T -p 443 -o HostName=ssh.github.com -o BatchMode=yes -o ConnectTimeout=4 -o StrictHostKeyChecking=accept-new git@github.com 2>&1)
        if echo "$out443" | grep -qi "successfully authenticated"; then
            export GIT_SSH_COMMAND="ssh -o BatchMode=yes -o Port=443 -o HostName=ssh.github.com -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"
            ssh_ok=true
            echo "      ✓ GitHub SSH auto-routed over Port 443 (ssh.github.com:443)."
        fi
    fi

    # Also verify HTTPS Port 443 reachability for any HTTPS-cloned remotes:
    # Note: Pass `$(type -P git)` (external binary path) rather than Bash builtin `command git`
    # because GNU `timeout` (`execvp`) requires a real executable path, not a shell builtin!
    local https_ok=false
    local real_git_bin
    real_git_bin=$(type -P git)
    if run_with_timeout 5 "$real_git_bin" "${GIT_EXTRA_ARGS[@]}" ls-remote --heads https://github.com/raggiesoft/raggiesoft-narratives.git main >/dev/null 2>&1; then
        https_ok=true
        echo "      ✓ GitHub HTTPS (Port 443) reachable."
    fi

    # If SSH keys aren't loaded (e.g., Windows 11 authenticated via `gh auth login -p https`),
    # transparently route `git@github.com:` URLs over `https://github.com/` in memory (`-c`)
    # without touching `.git/config` on shared macOS/Windows storage!
    if [ "$ssh_ok" = false ] && [ "$https_ok" = true ]; then
        GIT_EXTRA_ARGS+=(-c "url.https://github.com/.insteadOf=git@github.com:")
        echo "      ✓ Auto-routing git@github.com remotes over HTTPS credential helper (non-destructive)."
    fi

    if [ "$ssh_ok" = true ] || [ "$https_ok" = true ]; then
        CAN_PUSH_GITHUB=true
    else
        CAN_PUSH_GITHUB=false
        GITHUB_SYNC_HAD_ERROR=true
        echo "⚠️  JENNA PRE-FLIGHT: GitHub did not respond within 5 seconds on this network."
        echo "      -> Local builds and Git commits will still run; remote pushes will be skipped."
    fi
}

# ============================================================================
# Helper: run_cdn_preflight (5-Second Automatic DigitalOcean Spaces Probe)
# ============================================================================
# Tests whether DigitalOcean Spaces (`nyc3.digitaloceanspaces.com`) can complete
# a lightweight prefix listing (`do-spaces:assets.raggiesoft.com/common`, ~80 files)
# within 5 seconds.
# WHY WE PROBE `/common` INSTEAD OF THE BUCKET ROOT:
#   Even with `--max-depth 1` (`Delimiter=/`), S3 `ListObjectsV2` paginates across
#   1,000 keys per HTTP round-trip before collapsing prefixes; once the bucket grew
#   past 21,000+ objects (22+ sequential pages), listing the root crossed 5.0 seconds
#   on healthy networks! Probing `/common` validates the exact same S3 endpoint, TLS
#   handshake, and `rclone.conf` credentials in a single ~0.25-second request.
# Note `--bind 0.0.0.0` (forces IPv4 when broken WiFi IPv6 routes blackhole S3)
# and `--disable-http2` (avoids middlebox HTTP/2 framing stalls). If unreachable,
# kills the probe at 5.0s and sets `CAN_SYNC_CDN=false` so `rclone` never hangs!
function run_cdn_preflight() {
    echo "👱‍♀️ JENNA: Running 5-second DigitalOcean Spaces CDN pre-flight check..."
    local preflight_err=""
    # Pass 1: Standard dual-stack probe against `/common` (~80 files, matches RCLONE_PERF_FLAGS transport)
    if preflight_err="$(run_with_timeout 6 "$RCLONE_BIN" lsf do-spaces:assets.raggiesoft.com/common \
        --max-depth 1 \
        --config "$RCLONE_CONF" \
        "${RCLONE_TLS_FLAGS[@]}" \
        --contimeout=5s \
        --timeout=5s \
        --retries=1 \
        --low-level-retries=1 2>&1 >/dev/null)"; then
        CAN_SYNC_CDN=true
        echo "      ✓ DigitalOcean Spaces CDN reachable (<5s)."
        return 0
    fi
    # Pass 2: Fallback forcing IPv4 + HTTP/1.1 when broken WiFi IPv6 routes or middleboxes stall HTTP/2
    if preflight_err="$(run_with_timeout 6 "$RCLONE_BIN" lsf do-spaces:assets.raggiesoft.com/common \
        --max-depth 1 \
        --config "$RCLONE_CONF" \
        "${RCLONE_TLS_FLAGS[@]}" \
        --contimeout=5s \
        --timeout=5s \
        --retries=1 \
        --low-level-retries=1 \
        --bind 0.0.0.0 \
        --disable-http2 \
        --user-agent "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" 2>&1 >/dev/null)"; then
        CAN_SYNC_CDN=true
        RCLONE_PERF_FLAGS+=(--bind 0.0.0.0 --disable-http2)
        echo "      ✓ DigitalOcean Spaces CDN reachable via IPv4 HTTP/1.1 fallback (<5s)."
        return 0
    fi
    CAN_SYNC_CDN=false
    CDN_SYNC_HAD_ERROR=true
    local short_reason
    short_reason="$(printf '%s\n' "$preflight_err" | tr '\n' ' ' | cut -c1-600)"
    echo "⚠️  JENNA PRE-FLIGHT: DigitalOcean Spaces blocked or timed out on this network${short_reason:+ ($short_reason)}."
    echo "      -> Skipping rclone CDN sync (will sync automatically next time Spaces is reachable)."
}

# ============================================================================
# Wrapper: git (Intercepts `git` Calls Using Bash's `command` Builtin!)
# ============================================================================
# HOW SHADOWING A BINARY WITH `function git()` + `command git` WORKS:
#   In Bash, if you define `function git()`, every `git ...` line below calls THIS
#   function first! Inside the function, writing `command git "$@"` tells Bash:
#   "Bypass shell functions and execute the real `/usr/bin/git` binary on `PATH`"
#   (preventing infinite recursion!).
#   - Local subcommands (`add`, `commit`, `diff-index`, `tag`, `rev-parse`) run directly.
#   - Network subcommands (`push`, `pull`, `clone`, `fetch`, `ls-remote`) check
#     `$CAN_PUSH_GITHUB` first so offline runs skip network calls instantly!
function git() {
    case "$1" in
        push|pull|clone)
            if [ "$CAN_PUSH_GITHUB" != true ]; then
                GITHUB_SYNC_HAD_ERROR=true
                echo "      ⚠️  [GitHub Unreachable] Skipping 'git $*' (saved locally)."
                return 1
            fi
            command git "${GIT_EXTRA_ARGS[@]}" "$@"
            local rc=$?
            if [ $rc -ne 0 ]; then
                GITHUB_SYNC_HAD_ERROR=true
            fi
            return $rc
            ;;
        fetch|ls-remote)
            if [ "$CAN_PUSH_GITHUB" != true ]; then
                echo "      ⚠️  [GitHub Unreachable] Skipping 'git $*'."
                return 1
            fi
            command git "${GIT_EXTRA_ARGS[@]}" "$@"
            ;;
        *)
            command git "${GIT_EXTRA_ARGS[@]}" "$@"
            ;;
    esac
}

# ============================================================================
# Helper: ensure_windows_native_npm_companions
# ============================================================================
# DUAL-OS PARALLELS `node_modules` HARMONY (`darwin-arm64` + `win32-arm64` / `win32-x64`):
#   When `$HOME/Developer` is shared between macOS and a Parallels Windows 11 VM, running
#   a normal `npm install` on Windows would prune macOS's `@esbuild/darwin-arm64` &
#   `@rollup/rollup-darwin-arm64` packages! Instead, this helper inspects any existing
#   `*darwin-arm64` optional native packages in `./node_modules` and unpacks the exact
#   matching `win32-arm64` (or `win32-x64`) tarballs SIDE-BY-SIDE—leaving `package.json`,
#   `package-lock.json`, and macOS `darwin-arm64` binaries 100% untouched!
function ensure_windows_native_npm_companions() {
    if [ "$IS_WINDOWS_GIT_BASH" != true ] || [ ! -d "./node_modules" ]; then
        return 0
    fi
    node - <<'NODEEOF'
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const cp = require('node:child_process');

const cpu = process.arch === 'arm64' ? 'arm64' : 'x64';
const nm = path.resolve('node_modules');

function findDarwinPkgs() {
  const found = [];
  for (const entry of fs.readdirSync(nm, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    if (entry.name.startsWith('@')) {
      const scopeDir = path.join(nm, entry.name);
      for (const sub of fs.readdirSync(scopeDir, { withFileTypes: true })) {
        if (sub.isDirectory() && sub.name.includes('darwin-arm64')) {
          found.push(`${entry.name}/${sub.name}`);
        }
      }
    } else if (entry.name.includes('darwin-arm64')) {
      found.push(entry.name);
    }
  }
  return found;
}

function mapToWinCandidates(darwinPkg) {
  // Handle `@esbuild/darwin-arm64` -> `@esbuild/win32-arm64`,
  // `@rollup/rollup-darwin-arm64` -> `@rollup/rollup-win32-arm64-msvc`, etc.
  const base = darwinPkg.replace('darwin-arm64', `win32-${cpu}`);
  if (darwinPkg.startsWith('@esbuild/') || darwinPkg.startsWith('@lmdb/') || darwinPkg.startsWith('@msgpackr-extract/') || darwinPkg.startsWith('@parcel/watcher') || darwinPkg.startsWith('sass-embedded-')) {
    return [base, `${base}-msvc`];
  }
  return [`${base}-msvc`, base];
}

for (const dPkg of findDarwinPkgs()) {
  const pkgJsonPath = path.join(nm, ...dPkg.split('/'), 'package.json');
  if (!fs.existsSync(pkgJsonPath)) continue;
  const ver = JSON.parse(fs.readFileSync(pkgJsonPath, 'utf8')).version;
  const candidates = mapToWinCandidates(dPkg);
  if (candidates.some((c) => fs.existsSync(path.join(nm, ...c.split('/'), 'package.json')))) {
    continue;
  }
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'rsw-npm-win-'));
  const sysTar = fs.existsSync('C:\\Windows\\System32\\tar.exe') ? 'C:\\Windows\\System32\\tar.exe' : 'tar';
  for (const cand of candidates) {
    try {
      console.log(`      [Windows Dual-OS] Unpacking ${cand}@${ver} alongside ${dPkg}...`);
      const tgzName = cp.execSync(`npm pack "${cand}@${ver}" --silent`, { cwd: tmpDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim().split(/\r?\n/).pop();
      if (tgzName) {
        const destDir = path.join(nm, ...cand.split('/'));
        fs.mkdirSync(destDir, { recursive: true });
        cp.execFileSync(sysTar, ['-xzf', path.join(tmpDir, tgzName), '-C', destDir, '--strip-components=1']);
        break;
      }
    } catch (_) {}
  }
  try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch (_) {}
}

// Synthesize Windows `.cmd` launchers in `node_modules/.bin/` alongside macOS symlinks
// (`ng.cmd`, `vite.cmd`, `astro.cmd`, etc.) directly from installed `package.json` `"bin"` fields!
const binDir = path.join(nm, '.bin');
fs.mkdirSync(binDir, { recursive: true });
function registerPkgBins(pkgRelDir) {
  const pjPath = path.join(nm, ...pkgRelDir.split('/'), 'package.json');
  if (!fs.existsSync(pjPath)) return;
  try {
    const pj = JSON.parse(fs.readFileSync(pjPath, 'utf8'));
    if (!pj.bin) return;
    const map = typeof pj.bin === 'string'
      ? { [pj.name.split('/').pop()]: pj.bin }
      : pj.bin;
    for (const [cmdName, relScript] of Object.entries(map)) {
      if (!cmdName || !relScript) continue;
      const cmdFile = path.join(binDir, `${cmdName}.cmd`);
      if (cmdName === 'esbuild') {
        const winEsbuildExe = path.join(nm, '@esbuild', `win32-${cpu}`, 'esbuild.exe');
        if (fs.existsSync(winEsbuildExe)) {
          fs.writeFileSync(cmdFile, `@ECHO off\r\n"%~dp0\\..\\@esbuild\\win32-${cpu}\\esbuild.exe" %*\r\n`, 'ascii');
          continue;
        }
      }
      if (fs.existsSync(cmdFile)) continue;
      const winTarget = path.join('..', ...pkgRelDir.split('/'), ...String(relScript).split('/')).replace(/\//g, '\\');
      fs.writeFileSync(cmdFile, `@ECHO off\r\nnode "%~dp0\\${winTarget}" %*\r\n`, 'ascii');
    }
  } catch (_) {}
}
for (const entry of fs.readdirSync(nm, { withFileTypes: true })) {
  if (!entry.isDirectory() || entry.name === '.bin') continue;
  if (entry.name.startsWith('@')) {
    for (const sub of fs.readdirSync(path.join(nm, entry.name), { withFileTypes: true })) {
      if (sub.isDirectory()) registerPkgBins(`${entry.name}/${sub.name}`);
    }
  } else {
    registerPkgBins(entry.name);
  }
}
NODEEOF
}

# Mirror Helper for macOS / Linux (`ensure_posix_native_npm_companions`):
# When `npm install` was originally executed inside Windows 11 Pro (`Y:\`), Windows `npm`
# writes POSIX shell shims in `node_modules/.bin/` without `+x` execute permissions and
# installs `win32-arm64` / `win32-x64` native packages (`@esbuild/win32-arm64`,
# `@rollup/rollup-win32-arm64-msvc`, etc.) without their `darwin-*` / `linux-*` siblings.
# This helper restores `+x` on `.bin/*` and unpacks missing macOS/Linux sibling packages
# side-by-side so BOTH macOS and Windows builds work simultaneously on shared `Y:\`!
function ensure_posix_native_npm_companions() {
    if [ "$IS_WINDOWS_GIT_BASH" = true ] || [ ! -d "./node_modules" ]; then
        return 0
    fi
    chmod +x ./node_modules/.bin/* 2>/dev/null || true
    node - <<'NODEEOF'
const fs = require('fs');
const path = require('path');
const os = require('os');
const cp = require('child_process');

const nm = path.resolve('node_modules');
if (!fs.existsSync(nm)) process.exit(0);

const plat = process.platform; // 'darwin' or 'linux'
const cpu = process.arch === 'arm64' ? 'arm64' : 'x64';

function findWinPkgs() {
  const found = [];
  for (const entry of fs.readdirSync(nm, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    if (entry.name.startsWith('@')) {
      const scopeDir = path.join(nm, entry.name);
      for (const sub of fs.readdirSync(scopeDir, { withFileTypes: true })) {
        if (sub.isDirectory() && (sub.name.includes('win32-arm64') || sub.name.includes('win32-x64'))) {
          found.push(`${entry.name}/${sub.name}`);
        }
      }
    } else if (entry.name.includes('win32-arm64') || entry.name.includes('win32-x64')) {
      found.push(entry.name);
    }
  }
  return found;
}

function mapToPosixCandidates(winPkg) {
  const stripped = winPkg.replace(/-msvc$/, '');
  const replaced = stripped.replace(/win32-(arm64|x64)/, `${plat}-${cpu}`);
  if (plat === 'linux') {
    return [`${replaced}-gnu`, replaced];
  }
  return [replaced];
}

for (const wPkg of findWinPkgs()) {
  const pkgJsonPath = path.join(nm, ...wPkg.split('/'), 'package.json');
  if (!fs.existsSync(pkgJsonPath)) continue;
  const ver = JSON.parse(fs.readFileSync(pkgJsonPath, 'utf8')).version;
  const candidates = mapToPosixCandidates(wPkg);
  if (candidates.some((c) => fs.existsSync(path.join(nm, ...c.split('/'), 'package.json')))) {
    continue;
  }
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'rsw-npm-posix-'));
  for (const cand of candidates) {
    try {
      console.log(`      [POSIX Dual-OS] Unpacking ${cand}@${ver} alongside ${wPkg}...`);
      const tgzName = cp.execSync(`npm pack "${cand}@${ver}" --silent`, { cwd: tmpDir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim().split(/\r?\n/).pop();
      if (tgzName) {
        const destDir = path.join(nm, ...cand.split('/'));
        fs.mkdirSync(destDir, { recursive: true });
        cp.execFileSync('tar', ['-xzf', path.join(tmpDir, tgzName), '-C', destDir, '--strip-components=1']);
        const subBin = path.join(destDir, 'bin');
        if (fs.existsSync(subBin)) {
          for (const f of fs.readdirSync(subBin)) {
            try { fs.chmodSync(path.join(subBin, f), 0o755); } catch (_) {}
          }
        }
        break;
      }
    } catch (_) {}
  }
  try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch (_) {}
}
NODEEOF
    chmod +x ./node_modules/.bin/* 2>/dev/null || true
}

# Helper: Returns 0 (true = needs build) on macOS/Linux OR whenever `<dist_dir>` is missing
# OR `<repo_dir>` has uncommitted working-tree changes; returns 1 (skip redundant SMB build)
# on Windows Git Bash when `<repo_dir>` is 100% clean and already compiled!
function should_build_web_repo() {
    local repo_dir="$1"
    local dist_dir="$2"
    if [ "$IS_WINDOWS_GIT_BASH" != true ]; then
        return 0
    fi
    if [ ! -d "$dist_dir" ]; then
        return 0
    fi
    if [ -n "$(command git "${GIT_EXTRA_ARGS[@]}" -C "$repo_dir" status --porcelain 2>/dev/null)" ]; then
        return 0
    fi
    return 1
}

function run_non_interactive_npm() {
    export PATH="/opt/homebrew/bin:$PATH"
    if [ "$IS_WINDOWS_GIT_BASH" = true ] && [ "$1" = "run" ] && [[ "$2" == "build" || "$2" == "check" ]]; then
        if { [ -d "./dist" ] || [ -d "./out" ] || [ -d "./build" ] || [ -d "./.output/public" ]; } && \
           [ -d "./.git" ] && \
           [ -z "$(command git "${GIT_EXTRA_ARGS[@]}" status --porcelain 2>/dev/null)" ]; then
            echo "      (Working tree clean on Windows SMB; keeping verified production bundle.)"
            return 0
        fi
    fi
    if [ "$1" = "run" ] && [[ "$2" == "build" || "$2" == "check" ]]; then
        ensure_windows_native_npm_companions
        ensure_posix_native_npm_companions
    fi
    yes 2>/dev/null | npm --yes "$@"
    return "${PIPESTATUS[1]}"
}

# ============================================================================
# Helper: auto_upgrade_nextjs_if_requested
# ============================================================================
# Proactively inspects Next.js 16.4+'s `prepareUpgrade` helper before `next build`;
# if a security patch release is flagged, installs it automatically with `--save-exact`.
function auto_upgrade_nextjs_if_requested() {
    export PATH="/opt/homebrew/bin:$PATH"
    if [ "$CAN_PUSH_GITHUB" = true ] && [ -f "./node_modules/next/dist/lib/upgrade/prepare-upgrade.js" ]; then
        local NEXT_TARGET_VER
        NEXT_TARGET_VER=$(run_with_timeout 6 node -e '
            const { prepareUpgrade } = require("./node_modules/next/dist/lib/upgrade/prepare-upgrade.js");
            prepareUpgrade(process.cwd(), "security")
                .then(r => {
                    if (r && r.status === "ready" && r.targetVersion && r.targetVersion !== r.installedVersion) {
                        process.stdout.write(r.targetVersion);
                    }
                })
                .catch(() => {});
        ' 2>/dev/null)
        if [ -n "$NEXT_TARGET_VER" ]; then
            echo "      ⚡ Next.js requested an upgrade to v${NEXT_TARGET_VER}: Auto-approving ('Yes') and installing..."
            run_non_interactive_npm install "next@${NEXT_TARGET_VER}" "eslint-config-next@${NEXT_TARGET_VER}" --save-exact
        fi
    fi
}

function show_help() {
    echo "Usage: "
    echo "  ./jenna-sync.sh --push -m \"Commit Message\" [-t \"v1.0.0\"] [--force] [--only <repos|preset>] [--exclude <repos|preset>]"
    echo "  ./jenna-sync.sh --pull"
    echo "  ./jenna-sync.sh --audit [--only <repos|preset>] [--exclude <repos|preset>]"
    echo "  ./jenna-sync.sh --status"
    echo "  ./jenna-sync.sh --indexnow"
    echo ""
    echo "Scoped Multi-Session Presets (--only / --exclude):"
    echo "  creative   : Narratives, Books, Music, Consumer Subdomains & CDN Assets (skips desktop-apps/ & Studio B2B)"
    echo "  books-only : Narratives, Books, Lore, Crossroads, CedarRun, Jessica, Hub, CMS & CDN Assets"
    echo "  music-only : Music, EngineRoom, Stardust, Backstage, Hub & CDN Assets"
    echo "  studio     : Desktop Apps (delivery-studio, accessibility-studio, storetrainer), raggiesoftstudio.com, raggiesoft.dev, launcher & CDN Assets"
    echo "  desktop    : Only desktop-apps/{delivery-studio,accessibility-studio,storetrainer} GitHub repos"
    echo "  <slugs>    : Comma-separated repo slugs (e.g., --only narratives,books,assets or --only deployment-tools)"
    echo "Note: Jenna automatically tests GitHub & CDN connectivity (5s pre-flight probe) and coordinates concurrent multi-thread runs."
}

# ============================================================================
# QA Gate 1: run_integrity_check (Pre-Push WCAG, 404 Route & Mobile Header Gate)
# ============================================================================
# Runs an inline PHP CLI script (`php -r "..."`) inside a subshell `( ... )`
# (parentheses isolate `cd "$WORKSPACE_DIR"` so the outer shell's directory never moves!):
#   Part A: Scans every JSON route manifest in `raggiesoft.com/www/data/routes/*.json`:
#     1. Fails with `WCAG FAIL` if a route sets `navbarBrandLogo` without `navbarBrandAlt`!
#     2. Fails with `404 FAIL` if a route's `"view"` points to a missing `.php` file!
#   Part B: Scans EVERY RaggieSoft web property (`raggiesoft.com/www`, `*.com/www`,
#     `*.dev/www`, and all `raggiesoft.com/subdomains/*` apps) to guarantee 100%
#     adherence to the Network Bar & Single-Hamburger Mobile Header Standard:
#     1. Must load `raggiesoft-network.css` and `raggiesoft-network.js`!
#     2. Must render `.rs-network-bar`!
#     3. Must expose a compliant mobile hamburger container (`header-navigation-panel`,
#        `primary-navigation`, `navbarCollapse`, `music-mobile-navigation`, or `stardust-sidebar`)
#        so no new site or subdomain ever ships an unwrapped multi-row mobile header!
# If `$? -ne 0` (exit code `1`), Jenna aborts the push immediately before shipping broken code.
function run_integrity_check() {
    echo "👱‍♀️ JENNA: QA Protocol Initiated (Routes, WCAG Alt Text & Network Mobile Headers)..."
    local scan_web="0" scan_narr="0" scan_desktop="0" scan_tools="0"
    if any_web_or_server_target_enabled; then scan_web="1"; fi
    if target_enabled "narratives"; then scan_narr="1"; fi
    if target_enabled "delivery-studio" || target_enabled "accessibility-studio" || target_enabled "storetrainer"; then scan_desktop="1"; fi
    if target_enabled "deployment-tools"; then scan_tools="1"; fi
    (
        export JENNA_SCAN_WEB="$scan_web"
        export JENNA_SCAN_NARR="$scan_narr"
        export JENNA_SCAN_DESKTOP="$scan_desktop"
        export JENNA_SCAN_TOOLS="$scan_tools"
        cd "$WORKSPACE_DIR" && php -r "
            \$serverRoot = realpath('../raggiesoft-servers') ?: realpath('..');
            \$hubRoot = realpath(\$serverRoot . '/raggiesoft.com/www') ?: realpath('../raggiesoft-hub');
            if (!\$hubRoot || !is_dir(\$hubRoot)) { exit(1); }
            \$hasErrors = false;
            \$scanWeb = getenv('JENNA_SCAN_WEB') === '1';
            \$scanNarr = getenv('JENNA_SCAN_NARR') === '1';
            \$scanDesktop = getenv('JENNA_SCAN_DESKTOP') === '1';
            \$scanTools = getenv('JENNA_SCAN_TOOLS') === '1';
            \$pattern = \$hubRoot . '/data/routes/*.json';
            \$files = \$scanWeb ? glob(\$pattern) : [];
            if (\$scanWeb && empty(\$files)) { exit(1); }

            foreach(\$files as \$f) {
                \$filename = basename(\$f);
                \$data = json_decode(file_get_contents(\$f), true);
                if (json_last_error() !== JSON_ERROR_NONE) { \$hasErrors = true; continue; }

                foreach(\$data as \$route => \$config) {
                    if (isset(\$config['navbarBrandLogo']) && !empty(\$config['navbarBrandLogo'])) {
                        if (!isset(\$config['navbarBrandAlt']) || empty(trim(\$config['navbarBrandAlt']))) {
                            echo \"❌ WCAG FAIL: [\$filename] Route '\$route' missing Alt Text!\n\";
                            \$hasErrors = true;
                        }
                    }
                    if (isset(\$config['view'])) {
                        \$viewPath = \$hubRoot . '/' . \$config['view'] . '.php';
                        if (!file_exists(str_replace('/', DIRECTORY_SEPARATOR, \$viewPath))) {
                            echo \"❌ 404 FAIL:  [\$filename] Route '\$route' missing PHP file.\n\";
                            \$hasErrors = true;
                        }
                    }
                }
            }

            // Part B: Network-Wide Mobile Header & Ecosystem Bar Audit across ALL web roots
            \$webTargets = [];
            foreach (array_merge(glob(\$serverRoot . '/*.com/www') ?: [], glob(\$serverRoot . '/*.dev/www') ?: []) as \$topWeb) {
                if (is_dir(\$topWeb)) { \$webTargets[] = \$topWeb; }
            }
            foreach (glob(\$serverRoot . '/raggiesoft.com/subdomains/*') ?: [] as \$subWeb) {
                if (is_dir(\$subWeb)) { \$webTargets[] = \$subWeb; }
            }

            \$skipDirs = ['node_modules', '.git', '.next', '.nuxt', '.svelte-kit', 'dist', 'build', 'out', '.output', '.ssr-temp'];
            \$allowedExts = ['html', 'php', 'ts', 'tsx', 'svelte', 'astro', 'vue', 'njk', 'js', 'mjs'];
            \$mobileNavHooks = ['header-navigation-panel', 'primary-navigation', 'navbarCollapse', 'music-mobile-navigation', 'stardust-sidebar'];

            foreach ((\$scanWeb ? \$webTargets : []) as \$propDir) {
                \$relName = ltrim(str_replace('\\\\', '/', substr(\$propDir, strlen(\$serverRoot))), '/');
                // B2B & Recruiter Brand Isolation Exemption: raggiesoftstudio.com/www and
                // michaelpragsdale.com/www intentionally omit the consumer RaggieSoft Network Bar
                // (raggiesoft-network.css/.js, .rs-network-bar, & seasonal snow) for Fortune 500
                // procurement and W-2 recruiter clarity, while enforcing single-hamburger mobile nav!
                \$isB2bIsolated = (\$relName === 'raggiesoftstudio.com/www' || \$relName === 'michaelpragsdale.com/www');
                \$hasNetCss = \$isB2bIsolated;
                \$hasNetJs = \$isB2bIsolated;
                \$hasNetBar = \$isB2bIsolated;
                \$hasMobNav = false;

                \$dirIter = new RecursiveDirectoryIterator(\$propDir, FilesystemIterator::SKIP_DOTS);
                \$filterIter = new RecursiveCallbackFilterIterator(\$dirIter, function (\$current) use (\$skipDirs) {
                    if (\$current->isDir() && in_array(\$current->getFilename(), \$skipDirs, true)) {
                        return false;
                    }
                    return true;
                });
                foreach (new RecursiveIteratorIterator(\$filterIter) as \$srcFile) {
                    if (!\$srcFile->isFile()) { continue; }
                    \$ext = strtolower(\$srcFile->getExtension());
                    if (!in_array(\$ext, \$allowedExts, true)) { continue; }
                    \$txt = @file_get_contents(\$srcFile->getPathname());
                    if (\$txt === false) { continue; }
                    if (strpos(\$txt, 'raggiesoft-network.css') !== false) { \$hasNetCss = true; }
                    if (strpos(\$txt, 'raggiesoft-network.js') !== false) { \$hasNetJs = true; }
                    if (strpos(\$txt, 'rs-network-bar') !== false) { \$hasNetBar = true; }
                    foreach (\$mobileNavHooks as \$hook) {
                        if (strpos(\$txt, \$hook) !== false) { \$hasMobNav = true; break; }
                    }
                    if (\$hasNetCss && \$hasNetJs && \$hasNetBar && \$hasMobNav) { break; }
                }

                if (!\$hasNetCss || !\$hasNetJs || !\$hasNetBar || !\$hasMobNav) {
                    \$missing = [];
                    if (!\$hasNetCss) { \$missing[] = 'raggiesoft-network.css'; }
                    if (!\$hasNetJs)  { \$missing[] = 'raggiesoft-network.js'; }
                    if (!\$hasNetBar) { \$missing[] = '.rs-network-bar'; }
                    if (!\$hasMobNav) { \$missing[] = 'mobile hamburger container (#header-navigation-panel / #primary-navigation)'; }
                    echo \"❌ MOBILE HEADER / NETWORK BAR QA FAIL: [\$relName] missing \" . implode(', ', \$missing) . \"!\n\";
                    \$hasErrors = true;
                }
            }

            // Part C: Immutable September 11, 2001 Zero-Images Guardrail across ALL raggiesoft-narratives works
            // Scans every .md manuscript in raggiesoft-narratives/books/ and raggiesoft-narratives/backstage/.
            // Any section dated September 11, 2001 containing image:, images:, og_image:, ogImage:,
            // inline Markdown ![alt](url), or <img> triggers an immediate fatal QA abort (exit 1).
            \$narrRoot = \$serverRoot . '/raggiesoft-narratives';
            foreach ((\$scanNarr ? [\$narrRoot . '/books', \$narrRoot . '/backstage'] : []) as \$nDir) {
                if (!is_dir(\$nDir)) { continue; }
                \$nIter = new RecursiveIteratorIterator(new RecursiveDirectoryIterator(\$nDir, FilesystemIterator::SKIP_DOTS));
                foreach (\$nIter as \$nFile) {
                    if (!\$nFile->isFile() || strtolower(\$nFile->getExtension()) !== 'md') { continue; }
                    \$nRaw = @file_get_contents(\$nFile->getPathname());
                    if (!is_string(\$nRaw) || \$nRaw === '') { continue; }
                    if (!preg_match('/^---([\\s\\S]*?)---/', ltrim(\$nRaw), \$nFmMatch)) { continue; }
                    \$nFm = \$nFmMatch[1];
                    if (!preg_match('/^date:\\s*(.+)\$/mi', \$nFm, \$nDm)) { continue; }
                    \$nDate = trim(\$nDm[1], \" \\t\\n\\r\\0\\x0B\\\"'\");
                    if (!preg_match('/(?:\\b2001-0?9-11\\b|\\b0?9[\\/\\-]11[\\/\\-]2001\\b|\\bSept(?:ember)?\\.?\\s+11(?:th)?,?\\s+2001\\b|\\b11\\s+Sept(?:ember)?\\.?,?\\s+2001\\b)/i', \$nDate)) { continue; }
                    \$nBody = (string)preg_replace('/\\x60\\x60\\x60[\\s\\S]*?\\x60\\x60\\x60/', '', substr(ltrim(\$nRaw), strlen(\$nFmMatch[0])));
                    \$nHasFmImg = (bool)preg_match('/^(?:image|images|og_image|ogImage):\\s*(?:[^\\s#][^\\r\\n]*|\\r?\\n\\s*-\\s*\\S+)/mi', \$nFm);
                    \$nHasBodyImg = (bool)preg_match('/!\\[[^\\]]*\\]\\([^)]+\\)|<img\\b/i', \$nBody);
                    if (\$nHasFmImg || \$nHasBodyImg) {
                        \$nRel = ltrim(str_replace('\\\\', '/', substr(\$nFile->getPathname(), strlen(\$narrRoot))), '/');
                        echo \"❌ FATAL 9/11 ZERO-IMAGES GUARDRAIL FAIL: [\$nRel] (date: \$nDate) contains an image tag or frontmatter image!\\n\";
                        \$hasErrors = true;
                    }
                }
            }

            // Part D & Part E: Immutable Zero-AI-Shorthand Sparkle Glyph + Unowned Brand/Domain Guardrails (FATAL EXIT 1)
            // 1. Sparkle glyphs (ph-sparkle, fa-sparkles, fa-wand-magic-sparkles, book-sparkles,
            //    fa-stars, bi-stars, lucide-sparkles, and Unicode U+2728 SPARKLES) have become
            //    universal UI shorthand for AI-generated content and are permanently banned.
            // 2. Unowned external documentation/reference domains & brands (such as learn.microsoft.com)
            //    are banned so RaggieSoft properties always stand on first-party branding
            //    (e.g., 'RaggieSoft Reference Portal').
            \$aiGlyphRegex = '/(?:\\bph-(?:sparkles?|magic-wand)\\b|\\bfa-(?:[a-z0-9-]+-)?sparkles?\\b|\\bfa-stars\\b|\\bbi-stars\\b|\\blucide-sparkles?\\b|\\bheroicons?-sparkles?\\b|(?:icon|iconName|name)\\s*[:=]\\s*[\\x22\\x27](?:(?:[a-z0-9-]+-)?sparkles?|stars)[\\x22\\x27]|\\x{2728})/u';
            \$unownedBrandDomainRegex = '/(?:\\blearn\\.microsoft\\.com\\b)/i';
            // Part G Pre-Check: Verify local offline quarantined folders (desktop-apps/installaware & ai-staging)
            // NEVER have a .git repo initialized inside them or at parent root.
            \$desktopRoot = realpath('../desktop-apps');
            \$llmsRoot = realpath('../llms');
            \$deployToolsRoot = realpath('.');
            \$parentRootReal = realpath('..');
            foreach ([
                (\$desktopRoot ? \$desktopRoot . '/installaware/.git' : ''),
                (\$parentRootReal ? \$parentRootReal . '/ai-staging/.git' : ''),
                (\$desktopRoot ? \$desktopRoot . '/.git' : ''),
                (\$parentRootReal ? \$parentRootReal . '/.git' : '')
            ] as \$forbiddenGitDir) {
                if (\$forbiddenGitDir !== '' && is_dir(\$forbiddenGitDir)) {
                    echo \"❌ FATAL QUARANTINE BREACH: Forbidden .git repository detected at [\$forbiddenGitDir]! Quarantined MIA/staging roots must NEVER be Git-tracked.\\n\";
                    \$hasErrors = true;
                }
            }

            \$glyphScanRoots = [];
            if (\$scanWeb) {
                \$glyphScanRoots = array_merge(\$glyphScanRoots, \$webTargets, [
                    \$serverRoot . '/raggiesoft-assets/engine-room-records',
                    \$serverRoot . '/raggiesoft-github-profile',
                    \$serverRoot . '/stardust-engine-cms',
                    \$serverRoot . '/nginx-config'
                ]);
                if (\$llmsRoot && is_dir(\$llmsRoot)) { \$glyphScanRoots[] = \$llmsRoot; }
            }
            if (\$scanNarr) {
                \$glyphScanRoots[] = \$narrRoot . '/books';
                \$glyphScanRoots[] = \$narrRoot . '/backstage';
            }
            if (\$scanDesktop && \$desktopRoot && is_dir(\$desktopRoot)) { \$glyphScanRoots[] = \$desktopRoot; }
            if (\$scanTools && \$deployToolsRoot && is_dir(\$deployToolsRoot)) { \$glyphScanRoots[] = \$deployToolsRoot; }

            \$glyphSkipDirs = ['node_modules', '.git', '.venv', 'venv', 'vendor', 'logs', 'fonts', 'phosphor', 'fontawesome', 'webawesome', 'bin', 'obj', 'dist', 'build', 'out', '.output', '.next', '.svelte-kit', '.ssr-temp', 'build-tools', 'raggiesoft-vaults', 'installaware', 'ai-staging', 'offline-seeds'];
            \$glyphAllowedExts = ['html', 'php', 'ts', 'tsx', 'js', 'mjs', 'svelte', 'astro', 'vue', 'njk', 'md', 'txt', 'json', 'cs', 'xaml', 'cpp', 'hpp', 'rshp', 'rsip', 'rstp', 'rssc', 'sh', 'py', 'ps1'];
            \$forbiddenPropExts = [
                'mia', 'miaf', 'miap', 'mpr', 'rul', 'ism', 'ipr', 'isproj', 'obl',
                'wse', 'wsi', 'wsm', 'aip', 'suf', 'irproj', 'amsp', 'autoplay',
                'sb7', 'sb8', 'sb10', 'sbp', 'install4j', 'iap_xml', 'iit',
                'cptx', 'story', 'awt', 'tscproj', 'flprj', 'fltoc', 'rhpj',
                'hmxz', 'hmxp', 'd2h', 'tbk', 'indd', 'qxp', 'ptx'
            ];
            \$quarantineNameRegex = '/^(?:build-mia-script|build-raggiesoft-glass-dialogs|build-content-micro-installers|.*msicode.*)/i';
            \$quarantineContentRegex = '/(?:\\bMiaProductSpec\\b|\\bdfm\\.miaf\\b|\\bmiabuild\\.exe\\b|\\bmsicode-dfm\\b|\\bbuild-mia-script\\.py\\b|\\bbuild-raggiesoft-glass-dialogs\\.py\\b|\\bbuild-content-micro-installers\\.py\\b|\\bMSIcode\\b)/i';
            \$propImporterClaimRegex = '/(?:--import[^\\r\\n]*\\.(?:mia|miaf|miap|mpr|rul|ism|wse|wsi|aip)\\b|\\bWiseScript\\b|(?<![A-Za-z0-9_])InstallScript(?![A-Za-z0-9_]))/i';
            \$desktopRootNorm = \$desktopRoot ? rtrim(str_replace('\\\\', '/', \$desktopRoot), '/') : '';

            foreach (\$glyphScanRoots as \$gRoot) {
                if (!\$gRoot || !is_dir(\$gRoot)) { continue; }
                \$gRootNorm = rtrim(str_replace('\\\\', '/', \$gRoot), '/');
                \$gDirIter = new RecursiveDirectoryIterator(\$gRoot, FilesystemIterator::SKIP_DOTS);
                \$gFilterIter = new RecursiveCallbackFilterIterator(\$gDirIter, function (\$cur) use (\$glyphSkipDirs, \$gRootNorm, \$desktopRootNorm, &\$hasErrors) {
                    if (\$cur->isDir()) {
                        \$dn = strtolower(\$cur->getFilename());
                        \$curNorm = str_replace('\\\\', '/', \$cur->getPathname());
                        // Allow skipping ONLY the single local quarantined 'desktop-apps/installaware' root; ANY 'installaware' or '*msicode*' dir anywhere else is a fatal leak!
                        if ((\$dn === 'installaware' && \$curNorm !== \$desktopRootNorm . '/installaware') || strpos(\$dn, 'msicode') !== false) {
                            echo \"❌ FATAL QUARANTINE LEAK BLOCKED: Forbidden directory [\$curNorm] found inside a public/shipping project root!\\n\";
                            \$hasErrors = true;
                            return false;
                        }
                        if (in_array(\$dn, \$glyphSkipDirs, true)) {
                            return false;
                        }
                    }
                    return true;
                });
                foreach (new RecursiveIteratorIterator(\$gFilterIter) as \$gFile) {
                    if (!\$gFile->isFile()) { continue; }
                    \$gBase = \$gFile->getFilename();
                    \$gBaseLower = strtolower(\$gBase);
                    \$gExt = strtolower(\$gFile->getExtension());
                    \$gPathNorm = str_replace('\\\\', '/', \$gFile->getPathname());
                    \$isLegacyNonGitWinDir = (\$desktopRootNorm !== '' && strpos(\$gPathNorm, \$desktopRootNorm . '/windows/') === 0 && !is_dir(\$desktopRootNorm . '/windows/.git'));
                    \$isLegacyRootBuildPs1 = (\$desktopRootNorm !== '' && \$gPathNorm === \$desktopRootNorm . '/build-windows-suite.ps1' && !is_dir(\$desktopRootNorm . '/.git'));

                    // Part G.1 & G.2: Block forbidden proprietary project extensions & quarantined MIA filenames BEFORE extension filter!
                    if (!\$isLegacyNonGitWinDir && !\$isLegacyRootBuildPs1) {
                        \$isMuseumStoreTrainerWse = (\$gExt === 'wse' && stripos(\$gPathNorm, '/storetrainer/archive/pre-ai-vb6/tstoreexpress.wse') !== false);
                        if (!\$isMuseumStoreTrainerWse && (in_array(\$gExt, \$forbiddenPropExts, true) || substr(\$gBaseLower, -9) === '.dfm.miaf')) {
                            echo \"❌ FATAL PROPRIETARY 3RD-PARTY PROJECT FILE BLOCKED: [\$gPathNorm] (extension '.\$gExt' is permanently banned across all RaggieSoft repos & CDN)!\\n\";
                            \$hasErrors = true;
                            continue;
                        }
                        if (preg_match(\$quarantineNameRegex, \$gBase)) {
                            echo \"❌ FATAL QUARANTINED MIA SCRIPT LEAK BLOCKED: [\$gPathNorm] matches quarantined MIA generator filename!\\n\";
                            \$hasErrors = true;
                            continue;
                        }
                    }

                    if (\$gBase === 'jenna-sync.sh' || substr(\$gBase, -8) === '.min.css' || substr(\$gBase, -7) === '.min.js') { continue; }
                    if (!in_array(\$gExt, \$glyphAllowedExts, true)) { continue; }
                    \$gTxt = @file_get_contents(\$gFile->getPathname());
                    if (!is_string(\$gTxt) || \$gTxt === '') { continue; }
                    // Sole Sparkle-Rule Exemption: the Engine Room Records Planetarium (planetarium.raggiesoft.com)
                    // is literally about stars, so star & sparkle glyphs are welcome ONLY inside its own folder.
                    \$isPlanetariumGlyphExempt = (strpos(\$gPathNorm, '/raggiesoft.com/subdomains/planetarium/') !== false);
                    if (!\$isPlanetariumGlyphExempt && preg_match(\$aiGlyphRegex, \$gTxt, \$gMatch)) {
                        echo \"❌ FATAL AI-SHORTHAND SPARKLE GLYPH FAIL: [\$gPathNorm] contains banned AI-shorthand glyph '\" . \$gMatch[0] . \"'! Replace with a domain-specific non-sparkle icon.\\n\";
                        \$hasErrors = true;
                    }
                    if (preg_match(\$unownedBrandDomainRegex, \$gTxt, \$bMatch)) {
                        echo \"❌ FATAL UNOWNED DOMAIN / BRAND LINT FAIL: [\$gPathNorm] contains banned external domain/brand '\" . \$bMatch[0] . \"'! Use 'RaggieSoft Reference Portal' or first-party terminology instead.\\n\";
                        \$hasErrors = true;
                    }
                    // Part G.3: Scan text content for leaked MIA codec signatures or proprietary 3rd-party importer claims
                    if (!\$isLegacyNonGitWinDir && !\$isLegacyRootBuildPs1 &&
                        !in_array(\$gBase, ['RaggieSoftCleanRoomGuard.hpp', '.gitignore', 'package-lock.json', 'llms-copyright-names.txt'], true)) {
                        if (preg_match(\$quarantineContentRegex, \$gTxt, \$qMatch)) {
                            echo \"❌ FATAL QUARANTINED MIA SIGNATURE LEAK BLOCKED: [\$gPathNorm] contains quarantined MIA script/codec token '\" . \$qMatch[0] . \"'!\\n\";
                            \$hasErrors = true;
                        }
                        if (preg_match(\$propImporterClaimRegex, \$gTxt, \$impMatch)) {
                            echo \"❌ FATAL PROPRIETARY 3RD-PARTY IMPORTER GUARDRAIL FAIL: [\$gPathNorm] contains banned proprietary importer/script token '\" . \$impMatch[0] . \"'!\\n\";
                            \$hasErrors = true;
                        }
                    }
                    // Part F: Catch Markdown/KaTeX backslash-dollar escapes accidentally pasted into
                    // HTML/PHP/Svelte/Astro/Vue templates (outside PHP code blocks or inside PHP
                    // single-quoted strings where backslash-dollar is NOT evaluated and bleeds onto pages!):
                    if (in_array(\$gExt, ['html', 'php', 'svelte', 'astro', 'vue', 'njk'], true)) {
                        \$htmlOnly = (\$gExt === 'php') ? (string)preg_replace('/<\\?(?:php|=)[\\s\\S]*?\\?>/i', '', \$gTxt) : \$gTxt;
                        \$htmlOnly = (string)preg_replace('/<(?:script|style)\\b[^>]*>[\\s\\S]*?<\\/(?:script|style)>/i', '', \$htmlOnly);
                        if (preg_match('/\\x5c\\x24[0-9]/', \$htmlOnly, \$escMatch)) {
                            echo \"❌ FATAL LEAKED ESCAPE SEQUENCE FAIL: [\$gPathNorm] contains literal '\" . \$escMatch[0] . \"' in public HTML markup! Write plain '\$' instead.\\n\";
                            \$hasErrors = true;
                        }
                        if (\$gExt === 'php' && preg_match(\"/=>\\s*'(?:[^'\\\\x5c]|\\\\x5c.)*?\\\\x5c\\\\x24[0-9]/s\", \$gTxt, \$phpSqMatch)) {
                            echo \"❌ FATAL LEAKED PHP SINGLE-QUOTE ESCAPE FAIL: [\$gPathNorm] contains literal backslash-dollar inside a single-quoted PHP string! Write plain '\$' instead.\\n\";
                            \$hasErrors = true;
                        }
                    }
                }
            }

            // Fast filename-only scan of CDN desktop-apps & raggiesoft-studio asset trees (zero slow SMB file_get_contents):
            foreach (((\$scanDesktop || \$scanWeb) ? [\$serverRoot . '/raggiesoft-assets/desktop-apps', \$serverRoot . '/raggiesoft-assets/raggiesoft-studio'] : []) as \$cdnDir) {
                if (!is_dir(\$cdnDir)) { continue; }
                foreach (new RecursiveIteratorIterator(new RecursiveDirectoryIterator(\$cdnDir, FilesystemIterator::SKIP_DOTS)) as \$cFile) {
                    if (!\$cFile->isFile()) { continue; }
                    \$cBase = \$cFile->getFilename();
                    \$cExt = strtolower(\$cFile->getExtension());
                    \$cNorm = str_replace('\\\\', '/', \$cFile->getPathname());
                    if (in_array(\$cExt, \$forbiddenPropExts, true) || substr(strtolower(\$cBase), -9) === '.dfm.miaf' || preg_match(\$quarantineNameRegex, \$cBase)) {
                        echo \"❌ FATAL CDN QUARANTINE LEAK BLOCKED: [\$cNorm] is forbidden inside public CDN assets!\\n\";
                        \$hasErrors = true;
                    }
                }
            }

            // Part H: Canonical Cross-Platform Menu Bar Order Gate (RSG-MENU-ORDER — Apple HIG, Windows UX, GNOME/KDE HIG)
            // Guarantees that across Web/PWA (<rs-ui-shell>), Win32 C++20, .NET WinForms, and macOS SwiftUI:
            //   1. File / Library is leftmost, Edit is 2nd, View is 3rd (strictly BEFORE domain, Tools, Window, and Help!).
            //   2. Help is 100% strictly rightmost — View or any other menu may NEVER render after Help!
            \$menuRankFn = function (string \$raw): int {
                \$c = strtolower(trim(str_replace('&', '', \$raw)));
                if (\$c === 'file') return 10;
                if (in_array(\$c, ['library', 'catalog', 'music'], true)) return 12;
                if (\$c === 'edit') return 20;
                if (\$c === 'selection') return 25;
                if (\$c === 'format') return 28;
                if (in_array(\$c, ['view', 'appearance'], true)) return 30;
                if (in_array(\$c, ['go', 'navigate'], true)) return 40;
                if (in_array(\$c, ['tools', 'terminal', 'extensions', 'editions'], true)) return 70;
                if (in_array(\$c, ['settings', 'options', 'preferences'], true)) return 80;
                if (in_array(\$c, ['window', 'windows'], true)) return 90;
                if (\$c === 'help') return 100;
                return 50;
            };
            \$uiShellJsPath = \$serverRoot . '/raggiesoft-assets/common/js/raggiesoft-ui-shell.js';
            if ((\$scanWeb || \$scanDesktop) && is_file(\$uiShellJsPath)) {
                \$uiJsTxt = (string)file_get_contents(\$uiShellJsPath);
                if (strpos(\$uiJsTxt, 'buildCanonicalMenuGroups') === false || strpos(\$uiJsTxt, 'canonicalMenuOrderRank') === false) {
                    echo \"❌ FATAL RSG-MENU-ORDER FAIL: [raggiesoft-ui-shell.js] missing buildCanonicalMenuGroups / canonicalMenuOrderRank enforcement!\\n\";
                    \$hasErrors = true;
                }
            }
            \$swiftShellPath = dirname(\$serverRoot) . '/desktop-apps/mac/RaggieSoftApps/RaggieSoftCore/RaggieSoftUiShell.swift';
            if ((\$scanWeb || \$scanDesktop) && is_file(\$swiftShellPath)) {
                \$swTxt = (string)file_get_contents(\$swiftShellPath);
                if (strpos(\$swTxt, 'CommandGroup(after: .toolbar)') === false) {
                    echo \"❌ FATAL RSG-MENU-ORDER FAIL: [RaggieSoftUiShell.swift] must inject layout/focus controls into Apple's native View menu via CommandGroup(after: .toolbar)!\\n\";
                    \$hasErrors = true;
                }
            }
            // Audit Win32 top-level AppendMenuW(bar, MF_POPUP, ..., L...) sequences across active C++ desktop apps:
            \$cppMenuFiles = array_merge(
                glob(dirname(\$serverRoot) . '/desktop-apps/*/src/**/*.cpp') ?: [],
                glob(dirname(\$serverRoot) . '/desktop-apps/*/src/*.cpp') ?: [],
                glob(dirname(\$serverRoot) . '/desktop-apps/*/*/src/*.cpp') ?: []
            );
            foreach ((\$scanDesktop || \$scanTools ? \$cppMenuFiles : []) as \$cppFile) {
                \$cppTxt = (string)@file_get_contents(\$cppFile);
                if (\$cppTxt === '' || strpos(\$cppTxt, 'MF_POPUP') === false) { continue; }
                if (preg_match_all('/AppendMenuW\\s*\\(\\s*([A-Za-z0-9_]+)\\s*,\\s*MF_POPUP\\s*,[^,]+,\\s*L\"([^\"]+)\"\\s*\\)/', \$cppTxt, \$pm, PREG_SET_ORDER)) {
                    \$byBar = [];
                    foreach (\$pm as \$row) { \$byBar[\$row[1]][] = str_replace('&&', '&', \$row[2]); }
                    foreach (\$byBar as \$barVar => \$titles) {
                        if (count(\$titles) < 2) { continue; }
                        \$prevRank = -1;
                        \$prevTitle = '';
                        foreach (\$titles as \$idx => \$t) {
                            \$r = \$menuRankFn(\$t);
                            // Note: Format (28) is allowed either at Apple slot (28) or Windows domain slot (50)
                            if (strtolower(trim(str_replace('&', '', \$t))) === 'format' && \$prevRank > 28) { \$r = 50; }
                            if (\$r < \$prevRank) {
                                echo \"❌ FATAL RSG-MENU-ORDER FAIL: [\$cppFile] Menu bar '\$barVar' places '\$t' (rank \$r) AFTER '\$prevTitle' (rank \$prevRank)! Expected File -> Edit -> View -> [Domain] -> Tools -> Window -> Help.\\n\";
                                \$hasErrors = true;
                            }
                            if (\$prevRank === 100) {
                                echo \"❌ FATAL RSG-MENU-ORDER FAIL: [\$cppFile] Menu '\$t' appears AFTER Help! Help must be strictly rightmost.\\n\";
                                \$hasErrors = true;
                            }
                            \$prevRank = \$r;
                            \$prevTitle = \$t;
                        }
                    }
                }
            }

            if (\$hasErrors) { exit(1); }
            exit(0); 
        "
    )
    if [ $? -ne 0 ]; then
        echo "🛑 JENNA: INTEGRITY CHECK FAILED."
        exit 1
    fi

    # Part I: 4-Platform Build-Time & CI UI Shell / Menu-Order Verifier (`Web`, `macOS`, `Windows`, `Linux` All-WMs)
    if command -v node >/dev/null 2>&1 && [ -f "$SCRIPT_DIR/verify-ui-shell-compliance.mjs" ]; then
        node "$SCRIPT_DIR/verify-ui-shell-compliance.mjs"
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: 4-PLATFORM UI SHELL & MENU ORDER CHECK FAILED."
            exit 1
        fi
    fi

    echo "✅ JENNA: Integrity, 4-Platform Menu Order & Network Mobile Header checks passed across all properties. Proceeding..."
}

# ============================================================================
# QA Gate 2: run_orphan_audit (Detects Unrouted Pages & Exposed Drafts)
# ============================================================================
# Cross-references every `.php` view file in `raggiesoft.com/www/pages/` against
# `data/routes/*.json` and writes a timestamped report to `logs/` if it finds:
#   - `EXPOSED`: Marked `JENNA: DRAFT` inside the file, yet accidentally linked in routes!
#   - `DRAFTS` : Marked `JENNA: DRAFT` and safely unlinked.
#   - `ORPHANS`: Finished `.php` page sitting on disk with no route pointing to it.
function run_orphan_audit() {
    echo "👱‍♀️ JENNA: Starting Orphaned Page Audit..."
    if [ ! -d "$LOGS_DIR" ]; then mkdir -p "$LOGS_DIR"; fi
    
    TIMESTAMP=$(date +"%Y-%m-%d_%H-%M-%S")
    PRETTY_DATE=$(date +"%Y-%m-%d %H:%M:%S")

    (
        cd "$WORKSPACE_DIR" && php -r "
            \$timestamp = \$argv[1];
            \$prettyDate = \$argv[2];
            \$hubRoot = realpath('../raggiesoft-servers/raggiesoft.com/www') ?: realpath('../raggiesoft.com/www') ?: realpath('../raggiesoft-hub');
            \$logsDir = __DIR__ . '/logs'; 
            
            \$definedViews = [];
            \$routesDir = \$hubRoot . '/data/routes';
            
            if (is_dir(\$routesDir)) {
                \$iterator = new RecursiveIteratorIterator(new RecursiveDirectoryIterator(\$routesDir));
                foreach (\$iterator as \$file) {
                    if (\$file->isFile() && strtolower(\$file->getExtension()) === 'json') {
                        \$json = json_decode(file_get_contents(\$file->getPathname()), true);
                        if (is_array(\$json)) {
                            if (isset(\$json['common'])) {
                                \$common = \$json['common'];
                                unset(\$json['common']);
                                foreach (\$json as \$k => \$v) { \$json[\$k] = array_merge(\$common, \$v); }
                            }
                            foreach (\$json as \$route => \$config) {
                                if (isset(\$config['view'])) {
                                    \$definedViews[] = str_replace(['\\\\', '/'], '/', \$config['view']);
                                } else {
                                    \$potentialPath = 'pages' . \$route; 
                                    \$potentialPath = str_replace('//', '/', \$potentialPath);
                                    \$absCheck = \$hubRoot . '/' . \$potentialPath;
                                    if (file_exists(\$absCheck . '.php')) {
                                        \$definedViews[] = \$potentialPath;
                                    } elseif (is_dir(\$absCheck)) {
                                        if (file_exists(\$absCheck . '/overview.php')) {
                                            \$definedViews[] = \$potentialPath . '/overview';
                                        } elseif (file_exists(\$absCheck . '/home.php')) {
                                            \$definedViews[] = \$potentialPath . '/home';
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            \$definedViews = array_unique(\$definedViews);

            \$pagesDir = \$hubRoot . '/pages';
            \$orphans = []; \$drafts = []; \$exposed = [];

            if (is_dir(\$pagesDir)) {
                \$iterator = new RecursiveIteratorIterator(new RecursiveDirectoryIterator(\$pagesDir));
                foreach (\$iterator as \$file) {
                    if (\$file->isFile() && strtolower(\$file->getExtension()) === 'php') {
                        \$fullPath = str_replace('\\\\', '/', \$file->getPathname());
                        \$rootPath = str_replace('\\\\', '/', \$hubRoot);
                        \$relativePath = ltrim(str_replace(\$rootPath, '', \$fullPath), '/');
                        \$viewId = preg_replace('/\.php$/', '', \$relativePath);
                        
                        if (strpos(\$viewId, 'template') !== false) continue;
                        if (strpos(\$viewId, 'errors/') !== false) continue;

                        \$content = file_get_contents(\$file->getPathname());
                        \$title = '(No H1 Found)';
                        if (preg_match('/<h1[^>]*>(.*?)<\/h1>/si', \$content, \$matches)) {
                            \$title = trim(strip_tags(\$matches[1]));
                            \$title = preg_replace('/\s+/', ' ', \$title);
                        }

                        \$entry = ['dir' => dirname(\$relativePath), 'file' => basename(\$relativePath), 'title' => \$title];
                        
                        \$isLinked = in_array(\$viewId, \$definedViews);
                        \$isDraft = (stripos(\$content, 'JENNA: DRAFT') !== false);

                        if (\$isLinked && \$isDraft) { \$exposed[] = \$entry; }
                        elseif (!\$isLinked && \$isDraft) { \$drafts[] = \$entry; }
                        elseif (!\$isLinked && !\$isDraft) { \$orphans[] = \$entry; }
                    }
                }
            }

            if (count(\$orphans) + count(\$drafts) + count(\$exposed) > 0) {
                \$filename = \$timestamp . '_Jenna_Audit_Report.txt';
                \$logPath = \$logsDir . '/' . \$filename;
                
                \$output = \"JENNA'S PAGE AUDIT REPORT\nGenerated: \" . \$prettyDate . \"\nSummary:   \" . count(\$orphans) . \" Orphans | \" . count(\$drafts) . \" EXPOSED\n\n\";
                
                if (!empty(\$exposed)) {
                    \$output .= \"🚨 EXPOSED DRAFTS (Linked!)\n=================\n\";
                    foreach (\$exposed as \$e) { \$output .= \$e['file'] . \" (\" . \$e['title'] . \")\n\"; }
                    echo \"🚨 JENNA ALERT: Found \" . count(\$exposed) . \" EXPOSED Drafts!\n\";
                }
                if (!empty(\$drafts)) {
                    \$output .= \"\n🚧 DETECTED DRAFTS\n=================\n\";
                    foreach (\$drafts as \$d) { \$output .= \$d['file'] . \" (\" . \$d['title'] . \")\n\"; }
                }
                if (!empty(\$orphans)) {
                    \$output .= \"\n⚠️ ORPHANED PAGES\n=================\n\";
                    foreach (\$orphans as \$o) { \$output .= \$o['file'] . \" (\" . \$o['title'] . \")\n\"; }
                }
                file_put_contents(\$logPath, \$output);
                echo \"⚠️  Audit found items. Report saved to: /logs/\" . \$filename . \"\n\";
            } else {
                echo \"✅ JENNA: Clean ship! No orphans, drafts, or exposed files.\n\";
            }
        " -- "$TIMESTAMP" "$PRETTY_DATE"
    )
}

# Official RaggieSoft IndexNow API Key (hosted at `/<INDEXNOW_KEY>.txt` on every domain)
readonly INDEXNOW_KEY="726167676965736f6674696e6465786e"

# ============================================================================
# Sitemap & Crawler Manifest Compiler: generate_sitemap
# ============================================================================
# Uses PHP CLI (`php -r`) to walk `raggiesoft.com/www/data/routes/*.json`, skip
# redirects/APIs/`noindex` routes, compute truthful `<lastmod>` dates from `.php`
# view file modification times (`filemtime`), and emit 4 crawler files:
#   1. `sitemap.xml`         (single-host routes for `https://raggiesoft.com`)
#   2. `sitemap-network.xml` (`<sitemapindex>` linking all 10 `raggiesoft.com` + subdomain sitemaps)
#   3. `robots.txt`          (crawler rules + `Sitemap:` directives)
#   4. `<INDEXNOW_KEY>.txt`  (IndexNow domain ownership verification file)
function generate_sitemap() {
    echo "👱‍♀️ JENNA: Generating XML Sitemap, robots.txt, and IndexNow verification key..."
    (
        cd "$WORKSPACE_DIR" && php -r "
            \$hubRoot = realpath('../raggiesoft-servers/raggiesoft.com/www') ?: realpath('../raggiesoft.com/www') ?: realpath('../raggiesoft-hub');
            if (!\$hubRoot || !is_dir(\$hubRoot)) {
                echo '      ❌ ERROR: Could not resolve Hub directory path.' . PHP_EOL;
                exit(1);
            }
            
            \$routesDir = \$hubRoot . '/data/routes';
            \$sitemapPath = \$hubRoot . '/sitemap.xml';
            \$robotsPath = \$hubRoot . '/robots.txt';
            \$indexNowKey = '${INDEXNOW_KEY}';
            \$indexNowPath = \$hubRoot . '/' . \$indexNowKey . '.txt';
            
            \$entries = [];
            \$todayIso = gmdate('Y-m-d');
            
            if (is_dir(\$routesDir)) {
                \$iterator = new RecursiveIteratorIterator(new RecursiveDirectoryIterator(\$routesDir));
                foreach (\$iterator as \$file) {
                    if (\$file->isFile() && strtolower(\$file->getExtension()) === 'json') {
                        \$jsonContent = file_get_contents(\$file->getPathname());
                        \$json = json_decode(\$jsonContent, true);
                        if (json_last_error() === JSON_ERROR_NONE && is_array(\$json)) {
                            \$routeFileMtime = @filemtime(\$file->getPathname()) ?: time();
                            foreach (\$json as \$route => \$config) {
                                if (\$route === 'common' || strpos(\$route, '/') !== 0) {
                                    continue;
                                }
                                // Skip redirect routes and internal JSON/API endpoints (e.g., /api/lore)
                                if (!empty(\$config['redirect']) || !empty(\$config['isApi']) || !empty(\$config['noindex'])) {
                                    continue;
                                }
                                \$canonicalRoute = (\$route !== '/') ? rtrim(\$route, '/') : '/';
                                \$fullUrl = 'https://raggiesoft.com' . \$canonicalRoute;
                                \$bestMtime = \$routeFileMtime;
                                if (!empty(\$config['view'])) {
                                    \$viewPath = \$hubRoot . '/' . \$config['view'] . '.php';
                                    if (is_file(\$viewPath)) {
                                        \$vMtime = @filemtime(\$viewPath) ?: 0;
                                        if (\$vMtime > \$bestMtime) {
                                            \$bestMtime = \$vMtime;
                                        }
                                    }
                                }
                                \$lastmod = gmdate('Y-m-d', \$bestMtime) ?: \$todayIso;
                                if (!isset(\$entries[\$fullUrl]) || \$lastmod > \$entries[\$fullUrl]) {
                                    \$entries[\$fullUrl] = \$lastmod;
                                }
                            }
                        }
                    }
                }
            }
            
            ksort(\$entries);
            
            \$xml = '<?xml version=\"1.0\" encoding=\"UTF-8\"?>' . PHP_EOL;
            \$xml .= '<urlset xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">' . PHP_EOL;
            
            foreach (\$entries as \$url => \$lastmod) {
                \$xml .= '  <url>' . PHP_EOL
                      . '    <loc>' . htmlspecialchars(\$url, ENT_XML1) . '</loc>' . PHP_EOL
                      . '    <lastmod>' . htmlspecialchars(\$lastmod, ENT_XML1) . '</lastmod>' . PHP_EOL
                      . '  </url>' . PHP_EOL;
            }
            \$xml .= '</urlset>' . PHP_EOL;
            
            file_put_contents(\$sitemapPath, \$xml);

            // Also generate a Domain-Property Master Sitemap Index (sitemap-network.xml)
            // referencing raggiesoft.com + all 12 *.raggiesoft.com subdomain sitemaps
            // while keeping sitemap.xml pure single-host for strict crawler parsers.
            \$networkSitemapPath = \$hubRoot . '/sitemap-network.xml';
            \$networkHosts = [
                'https://raggiesoft.com/sitemap.xml',
                'https://launcher.raggiesoft.com/sitemap.xml',
                'https://books.raggiesoft.com/sitemap.xml',
                'https://crossroads.raggiesoft.com/sitemap.xml',
                'https://cedarrun.raggiesoft.com/sitemap.xml',
                'https://waystation.raggiesoft.com/sitemap.xml',
                'https://jessica.raggiesoft.com/sitemap.xml',
                'https://updates.raggiesoft.com/sitemap.xml',
                'https://greatbeyond.raggiesoft.com/sitemap.xml',
                'https://valdaura.raggiesoft.com/sitemap.xml',
                'https://pieralta.raggiesoft.com/sitemap.xml',
                'https://store.raggiesoft.com/sitemap.xml',
                'https://music.raggiesoft.com/sitemap.xml',
                'https://lore.raggiesoft.com/sitemap.xml',
                'https://engineroom.raggiesoft.com/sitemap.xml',
                'https://stardust.raggiesoft.com/sitemap.xml',
                'https://backstage.raggiesoft.com/sitemap.xml',
                'https://planetarium.raggiesoft.com/sitemap.xml',
                'https://corporate.raggiesoft.com/sitemap.xml',
                'https://storetrainer.raggiesoft.com/sitemap.xml',
                'https://nebulae.raggiesoft.com/sitemap.xml',
            ];
            \$netXml = '<?xml version=\"1.0\" encoding=\"UTF-8\"?>' . PHP_EOL;
            \$netXml .= '<sitemapindex xmlns=\"http://www.sitemaps.org/schemas/sitemap/0.9\">' . PHP_EOL;
            foreach (\$networkHosts as \$smUrl) {
                \$netXml .= '  <sitemap>' . PHP_EOL
                         . '    <loc>' . htmlspecialchars(\$smUrl, ENT_XML1) . '</loc>' . PHP_EOL
                         . '    <lastmod>' . htmlspecialchars(\$todayIso, ENT_XML1) . '</lastmod>' . PHP_EOL
                         . '  </sitemap>' . PHP_EOL;
            }
            \$netXml .= '</sitemapindex>' . PHP_EOL;
            file_put_contents(\$networkSitemapPath, \$netXml);
            
            \$robotsContent = implode(PHP_EOL, [
                '# RaggieSoft Hub (https://raggiesoft.com)',
                'User-agent: *',
                'Allow: /',
                'Disallow: /api/',
                '',
                'Sitemap: https://raggiesoft.com/sitemap.xml',
                'Sitemap: https://raggiesoft.com/sitemap-network.xml',
                ''
            ]);
            file_put_contents(\$robotsPath, \$robotsContent);
            file_put_contents(\$indexNowPath, \$indexNowKey);
            
            echo '      ✓ Generated sitemap.xml (' . count(\$entries) . ' routes) + sitemap-network.xml (13 RaggieSoft hosts).' . PHP_EOL;
            echo '      ✓ Generated robots.txt + IndexNow key (' . \$indexNowKey . '.txt).' . PHP_EOL;
        "
    )
}

# ============================================================================
# Helper: trigger_remote_sarah_deploy
# ============================================================================
# Performs a 5-second non-interactive SSH pre-flight check directly to the NYC1
# Droplet IPv4 (`michael@142.93.244.239`, since `jessica.raggiesoft.com` is now an
# Orange-Cloud proxied web property on Cloudflare!). When reachable, triggers
# `/home/michael/sarah-deploy.sh` immediately so newly pushed GitHub commits,
# self-upgrading Sarah script updates, and validated Nginx `.conf` updates deploy
# live in seconds rather than waiting up to 5 minutes for `sarah.timer`.
function trigger_remote_sarah_deploy() {
    echo "👱‍♀️ JENNA: Checking SSH link to NYC1 host (142.93.244.239) for instant Sarah wakeup..."
    if run_with_timeout 5 ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=4 michael@142.93.244.239 true >/dev/null 2>&1; then
        echo "      ✓ Connected to NYC1 host! Waking Sarah for immediate live deployment..."
        if run_with_timeout 240 ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=8 michael@142.93.244.239 'pkill -u michael -f "[g]it.*fetch origin main" 2>/dev/null || true; /home/michael/sarah-deploy.sh --wait'; then
            echo "      ✓ Sarah completed live server sync (web roots, scripts, and Nginx verified)."
        else
            echo "      ⚠️  Remote Sarah wakeup exited non-zero or timed out; sarah.timer will reconcile automatically."
        fi
    else
        echo "      ℹ️  SSH port 22 unreachable on current network; sarah.timer on NYC1 will pull within 5 minutes."
    fi
}

# ============================================================================
# Helper: submit_indexnow_pings
# ============================================================================
# Submits canonical URLs from every compiled RaggieSoft property's XML sitemaps
# to `https://api.indexnow.org/indexnow` (Bing, Yandex, DuckDuckGo, Naver, Seznam,
# Yep) using non-blocking 6-second bounded requests. Never fails the build even
# if a subdomain is offline or not yet provisioned on the remote server.
function submit_indexnow_pings() {
    echo "👱‍♀️ JENNA: Broadcasting updated canonical URLs via IndexNow (Bing, DuckDuckGo, Yandex, Yep)..."
    local SITEMAP_ROOTS=(
        "$HUB_ROOT"
        "$MUSIC_ROOT/build"
        "$BOOKS_ROOT"
        "$ENGINEROOM_ROOT/dist"
        "$STARDUST_ROOT/.output/public"
        "$CORPORATE_ROOT/dist"
        "$STORETRAINER_ROOT/dist"
        "$BACKSTAGE_ROOT/dist"
        "$CEDARRUN_ROOT/dist"
        "$CROSSROADS_ROOT/dist"
        "$WAYSTATION_ROOT/dist"
        "$JESSICA_ROOT/dist"
        "$UPDATES_ROOT/dist"
        "$GREATBEYOND_ROOT/dist"
        "$VALDAURA_ROOT/dist"
        "$PIERALTA_ROOT/dist"
        "$STORE_ROOT/dist"
        "$SETTINGS_ROOT/dist"
        "$LAUNCHER_ROOT/dist"
        "$RAGGIESOFT_STUDIO_WEB_ROOT/dist"
        "$RAGGIESOFT_DEV_WEB_ROOT/dist"
        "$NEBULAE_ROOT"
        "$LORE_ROOT/out"
        "$PORTFOLIO_ROOT/dist/raggiesoft-portfolio/browser"
    )

    for web_dir in "${SITEMAP_ROOTS[@]}"; do
        if [ ! -d "$web_dir" ]; then
            continue
        fi
        local PAYLOAD_INFO
        PAYLOAD_INFO=$(python3 - "$web_dir" "$INDEXNOW_KEY" <<'PYEOF' 2>/dev/null || true
import sys, os, glob, json, urllib.parse, xml.etree.ElementTree as ET

web_dir, key = sys.argv[1], sys.argv[2]
xml_files = sorted(glob.glob(os.path.join(web_dir, "sitemaps", "*.xml")))
if not xml_files:
    sm = os.path.join(web_dir, "sitemap.xml")
    if os.path.isfile(sm):
        xml_files = [sm]

urls = []
seen = set()
for xf in xml_files:
    try:
        root = ET.parse(xf).getroot()
        if root.tag.endswith("sitemapindex"):
            continue
        for elem in root.iter():
            if elem.tag.endswith("loc") and elem.text:
                u = elem.text.strip()
                if u and u not in seen:
                    seen.add(u)
                    urls.append(u)
    except Exception:
        pass

if not urls:
    sys.exit(0)

host = urllib.parse.urlparse(urls[0]).netloc
if not host:
    sys.exit(0)

print(host + "\t" + str(len(urls[:10000])) + "\t" + json.dumps({
    "host": host,
    "key": key,
    "keyLocation": f"https://{host}/{key}.txt",
    "urlList": urls[:10000]
}))
PYEOF
)
        if [ -z "$PAYLOAD_INFO" ]; then
            continue
        fi
        local HOST_NAME URL_COUNT JSON_BODY
        HOST_NAME=$(printf '%s' "$PAYLOAD_INFO" | cut -f1)
        URL_COUNT=$(printf '%s' "$PAYLOAD_INFO" | cut -f2)
        JSON_BODY=$(printf '%s' "$PAYLOAD_INFO" | cut -f3-)

        local HTTP_CODE
        HTTP_CODE=$(run_with_timeout 6 curl -sS -o /dev/null -w "%{http_code}" --max-time 5 \
            -H "Content-Type: application/json; charset=utf-8" \
            -d "$JSON_BODY" \
            "https://api.indexnow.org/indexnow" 2>/dev/null || echo "000")
        echo "      ✓ ${HOST_NAME}: submitted ${URL_COUNT} URLs (HTTP ${HTTP_CODE})"
    done
}

# ============================================================================
# Mode 1: do_pull (`./jenna-sync.sh --pull`)
# ============================================================================
# Pulls latest `origin/main` commits across all 15 GitHub repositories (cloning
# any missing repo automatically) and pulls public CDN files down from DigitalOcean
# Spaces (`do-spaces:assets.raggiesoft.com` -> `$ASSETS_ROOT`).
function do_pull() {
    acquire_jenna_lock "pull"
    update_jenna_lock_state "COMMITTING_AND_PUSHING" "git_and_cdn_pull"
    echo "👱‍♀️ JENNA: On it! Bringing everything down to your machine..."
    echo "          $CONNECTION_MSG"
    run_github_preflight
    
    echo "   1. Checking the Hub (raggiesoft.com/www)..."
    if [ -d "$HUB_ROOT" ]; then cd "$HUB_ROOT" && git pull origin main; fi
    
    echo "   2. Checking the Assets (Workspace)..."
    cd "$ASSETS_ROOT" && git pull origin main
    
    echo "   3. Checking the Stardust Engine CMS..."
    if [ -d "$CMS_ROOT" ]; then cd "$CMS_ROOT" && git pull origin main; fi

    echo "   4. Checking the Narratives..."
    if [ ! -d "$NARRATIVES_ROOT" ]; then
        echo "      > Repository missing. Cloning CC BY-SA 4.0 Narratives from GitHub..."
        cd "$SERVER_ROOT" && git clone https://github.com/raggiesoft/raggiesoft-narratives.git "$NARRATIVES_ROOT"
    else
        cd "$NARRATIVES_ROOT" && git pull origin main
    fi

    echo "   5. Checking the Nebulae Incubator (nebulae.raggiesoft.com)..."
    if [ ! -d "$NEBULAE_ROOT" ]; then
        echo "      > Repository missing. Cloning Nebulae from GitHub..."
        mkdir -p "$(dirname "$NEBULAE_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-nebulae.git "$NEBULAE_ROOT"
    else
        cd "$NEBULAE_ROOT" && git pull origin main
    fi

    echo "   5.4 Checking the Book Library (books.raggiesoft.com)..."
    if [ ! -d "$BOOKS_ROOT" ]; then
        echo "      > Repository missing. Cloning Books from GitHub..."
        mkdir -p "$(dirname "$BOOKS_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-book-library.git "$BOOKS_ROOT"
    else
        cd "$BOOKS_ROOT" && git pull origin main
    fi
    
    echo "   5.5 Checking the Lore Graph (lore.raggiesoft.com)..."
    if [ ! -d "$LORE_ROOT" ]; then
        echo "      > Repository missing. Cloning Lore from GitHub..."
        mkdir -p "$(dirname "$LORE_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-lore.git "$LORE_ROOT"
    else
        cd "$LORE_ROOT" && git pull origin main
    fi

    echo "   5.6 Checking The Listening Room (music.raggiesoft.com)..."
    if [ ! -d "$MUSIC_ROOT" ]; then
        echo "      > Repository missing. Cloning Music Site from GitHub..."
        mkdir -p "$(dirname "$MUSIC_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-music.git "$MUSIC_ROOT"
    else
        cd "$MUSIC_ROOT" && git pull origin main
    fi

    echo "   5.65 Checking Engine Room Records, Stardust Engine, Corporate, StoreTrainer & Backstage Subdomains..."
    if [ -d "$ENGINEROOM_ROOT/.git" ] && (cd "$ENGINEROOM_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$ENGINEROOM_ROOT" && git pull origin main
    fi
    if [ -d "$STARDUST_ROOT/.git" ] && (cd "$STARDUST_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$STARDUST_ROOT" && git pull origin main
    fi
    if [ -d "$CORPORATE_ROOT/.git" ] && (cd "$CORPORATE_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$CORPORATE_ROOT" && git pull origin main
    fi
    if [ -d "$STORETRAINER_ROOT/.git" ] && (cd "$STORETRAINER_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$STORETRAINER_ROOT" && git pull origin main
    fi
    if [ -d "$BACKSTAGE_ROOT/.git" ] && (cd "$BACKSTAGE_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$BACKSTAGE_ROOT" && git pull origin main
    fi
    if [ ! -d "$PLANETARIUM_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-planetarium from GitHub..."
        mkdir -p "$(dirname "$PLANETARIUM_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-planetarium.git "$PLANETARIUM_ROOT" 2>/dev/null || true
    elif [ -d "$PLANETARIUM_ROOT/.git" ] && (cd "$PLANETARIUM_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$PLANETARIUM_ROOT" && git pull origin main
    fi
    if [ ! -d "$CEDARRUN_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-cedar-run from GitHub..."
        mkdir -p "$(dirname "$CEDARRUN_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-cedar-run.git "$CEDARRUN_ROOT" 2>/dev/null || true
    elif [ -d "$CEDARRUN_ROOT/.git" ] && (cd "$CEDARRUN_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$CEDARRUN_ROOT" && git pull origin main
    fi
    if [ ! -d "$CROSSROADS_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-crossroads from GitHub..."
        mkdir -p "$(dirname "$CROSSROADS_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-crossroads.git "$CROSSROADS_ROOT" 2>/dev/null || true
    elif [ -d "$CROSSROADS_ROOT/.git" ] && (cd "$CROSSROADS_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$CROSSROADS_ROOT" && git pull origin main
    fi
    if [ ! -d "$WAYSTATION_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-waystation from GitHub..."
        mkdir -p "$(dirname "$WAYSTATION_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-waystation.git "$WAYSTATION_ROOT" 2>/dev/null || true
    elif [ -d "$WAYSTATION_ROOT/.git" ] && (cd "$WAYSTATION_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$WAYSTATION_ROOT" && git pull origin main
    fi
    if [ ! -d "$JESSICA_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-jessica from GitHub..."
        mkdir -p "$(dirname "$JESSICA_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-jessica.git "$JESSICA_ROOT" 2>/dev/null || true
    elif [ -d "$JESSICA_ROOT/.git" ] && (cd "$JESSICA_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$JESSICA_ROOT" && git pull origin main
    fi
    if [ ! -d "$UPDATES_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-updates from GitHub..."
        mkdir -p "$(dirname "$UPDATES_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-updates.git "$UPDATES_ROOT" 2>/dev/null || true
    elif [ -d "$UPDATES_ROOT/.git" ] && (cd "$UPDATES_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$UPDATES_ROOT" && git pull origin main
    fi
    if [ ! -d "$GREATBEYOND_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-greatbeyond from GitHub..."
        mkdir -p "$(dirname "$GREATBEYOND_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-greatbeyond.git "$GREATBEYOND_ROOT" 2>/dev/null || true
    elif [ -d "$GREATBEYOND_ROOT/.git" ] && (cd "$GREATBEYOND_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$GREATBEYOND_ROOT" && git pull origin main
    fi
    if [ ! -d "$VALDAURA_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-valdaura from GitHub..."
        mkdir -p "$(dirname "$VALDAURA_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-valdaura.git "$VALDAURA_ROOT" 2>/dev/null || true
    elif [ -d "$VALDAURA_ROOT/.git" ] && (cd "$VALDAURA_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$VALDAURA_ROOT" && git pull origin main
    fi
    if [ ! -d "$PIERALTA_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-pieralta from GitHub..."
        mkdir -p "$(dirname "$PIERALTA_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-pieralta.git "$PIERALTA_ROOT" 2>/dev/null || true
    elif [ -d "$PIERALTA_ROOT/.git" ] && (cd "$PIERALTA_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$PIERALTA_ROOT" && git pull origin main
    fi
    if [ ! -d "$STORE_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-store from GitHub..."
        mkdir -p "$(dirname "$STORE_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-store.git "$STORE_ROOT" 2>/dev/null || true
    elif [ -d "$STORE_ROOT/.git" ] && (cd "$STORE_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$STORE_ROOT" && git pull origin main
    fi
    if [ ! -d "$SETTINGS_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-settings from GitHub..."
        mkdir -p "$(dirname "$SETTINGS_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-settings.git "$SETTINGS_ROOT" 2>/dev/null || true
    elif [ -d "$SETTINGS_ROOT/.git" ] && (cd "$SETTINGS_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$SETTINGS_ROOT" && git pull origin main
    fi
    if [ ! -d "$LAUNCHER_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-launcher from GitHub..."
        mkdir -p "$(dirname "$LAUNCHER_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-launcher.git "$LAUNCHER_ROOT" 2>/dev/null || true
    elif [ -d "$LAUNCHER_ROOT/.git" ] && (cd "$LAUNCHER_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$LAUNCHER_ROOT" && git pull origin main
    fi
    if [ ! -d "$A11Y_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-a11y-studio from GitHub..."
        mkdir -p "$(dirname "$A11Y_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-a11y-studio.git "$A11Y_ROOT" 2>/dev/null || true
    elif [ -d "$A11Y_ROOT/.git" ] && (cd "$A11Y_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$A11Y_ROOT" && git pull origin main
    fi
    if [ ! -d "$RAGGIESOFT_STUDIO_WEB_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-studio from GitHub..."
        mkdir -p "$(dirname "$RAGGIESOFT_STUDIO_WEB_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-studio.git "$RAGGIESOFT_STUDIO_WEB_ROOT" 2>/dev/null || true
    elif [ -d "$RAGGIESOFT_STUDIO_WEB_ROOT/.git" ] && (cd "$RAGGIESOFT_STUDIO_WEB_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$RAGGIESOFT_STUDIO_WEB_ROOT" && git pull origin main
    fi
    if [ ! -d "$RAGGIESOFT_DEV_WEB_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-dev from GitHub..."
        mkdir -p "$(dirname "$RAGGIESOFT_DEV_WEB_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-dev.git "$RAGGIESOFT_DEV_WEB_ROOT" 2>/dev/null || true
    elif [ -d "$RAGGIESOFT_DEV_WEB_ROOT/.git" ] && (cd "$RAGGIESOFT_DEV_WEB_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$RAGGIESOFT_DEV_WEB_ROOT" && git pull origin main
    fi

    echo "   5.7 Checking Executive Systems Architect Dossier (michaelpragsdale.com/www)..."
    if [ ! -d "$PORTFOLIO_ROOT" ]; then
        echo "      > Repository missing. Cloning raggiesoft-portfolio from GitHub..."
        mkdir -p "$(dirname "$PORTFOLIO_ROOT")"
        git clone https://github.com/raggiesoft/raggiesoft-portfolio.git "$PORTFOLIO_ROOT" 2>/dev/null || true
    elif [ -d "$PORTFOLIO_ROOT/.git" ] && (cd "$PORTFOLIO_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$PORTFOLIO_ROOT" && git pull origin main
    fi

    echo "   5.8 Checking Deployment Tools & Nginx Config..."
    if [ -d "$DEPLOYMENT_TOOLS_ROOT/.git" ] && (cd "$DEPLOYMENT_TOOLS_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$DEPLOYMENT_TOOLS_ROOT" && git pull origin main
    fi
    if [ -d "$NGINX_CONFIG_ROOT/.git" ] && (cd "$NGINX_CONFIG_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$NGINX_CONFIG_ROOT" && git pull origin main
    fi

    echo "   5.9 Checking Desktop App Repositories (desktop-apps/storetrainer)..."
    if [ ! -d "$DESKTOP_STORETRAINER_ROOT" ]; then
        echo "      > Repository missing. Cloning storetrainer from GitHub..."
        mkdir -p "$DESKTOP_APPS_ROOT"
        git clone https://github.com/raggiesoft/storetrainer.git "$DESKTOP_STORETRAINER_ROOT" 2>/dev/null || true
    elif [ -d "$DESKTOP_STORETRAINER_ROOT/.git" ] && (cd "$DESKTOP_STORETRAINER_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$DESKTOP_STORETRAINER_ROOT" && git pull origin main
    fi

    echo "   5.10 Checking Private RaggieSoft Delivery Studio Repository (desktop-apps/delivery-studio)..."
    if [ ! -d "$DESKTOP_DELIVERY_STUDIO_ROOT" ]; then
        echo "      > Repository missing. Cloning delivery-studio from GitHub..."
        mkdir -p "$DESKTOP_APPS_ROOT"
        git clone https://github.com/raggiesoft/delivery-studio.git "$DESKTOP_DELIVERY_STUDIO_ROOT" 2>/dev/null || git clone https://github.com/raggiesoft/installer-studio.git "$DESKTOP_DELIVERY_STUDIO_ROOT" 2>/dev/null || true
    elif [ -d "$DESKTOP_DELIVERY_STUDIO_ROOT/.git" ] && (cd "$DESKTOP_DELIVERY_STUDIO_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$DESKTOP_DELIVERY_STUDIO_ROOT" && git pull origin main
    fi

    echo "   5.11 Checking GitHub Profile Spotlight Repository (raggiesoft/raggiesoft)..."
    if [ ! -d "$GITHUB_PROFILE_ROOT" ]; then
        mkdir -p "$SERVER_ROOT"
        git clone https://github.com/raggiesoft/raggiesoft.git "$GITHUB_PROFILE_ROOT" 2>/dev/null || true
    elif [ -d "$GITHUB_PROFILE_ROOT/.git" ] && (cd "$GITHUB_PROFILE_ROOT" && git remote get-url origin &>/dev/null); then
        cd "$GITHUB_PROFILE_ROOT" && git pull origin main
    fi
    
    # Pull public CDN assets down from DigitalOcean Spaces (`rclone sync <remote> <local>`),
    # excluding `.git/` and private `vault/`/`master-wav/` paths so local Git metadata isn't wiped!
    echo "   6. Hauling the heavy boxes (DigitalOcean Spaces)..."
    run_cdn_preflight
    if [ "$CAN_SYNC_CDN" = true ]; then
        "$RCLONE_BIN" sync do-spaces:assets.raggiesoft.com "$ASSETS_ROOT" \
            --config "$RCLONE_CONF" \
            --exclude "/_workspace/**" \
            --exclude "/.git/**" \
            --exclude "**/vault/**" \
            --exclude "**/master-wav/**" \
            --exclude ".DS_Store" \
            --exclude "desktop.ini" \
            --exclude "Thumbs.db" \
            --exclude "._*" \
            "${RCLONE_PERF_FLAGS[@]}"
        if [ $? -ne 0 ]; then
            CDN_SYNC_HAD_ERROR=true
            echo "⚠️  JENNA: DigitalOcean Spaces rclone sync reported an error."
        else
            echo "👱‍♀️ JENNA: All done! Your local files are perfectly synced."
        fi
    else
        echo "👱‍♀️ JENNA: Git pull complete! (DigitalOcean Spaces CDN sync skipped on this WiFi.)"
    fi
    finalize_jenna_exit
}

# ============================================================================
# Mode 2: do_push (`./jenna-sync.sh --push -m "Message" [-t "v1.0.0"]`)
# ============================================================================
function do_push() {
    # AI Agent Constant-Command Inbox (`$HOME/Developer/ai-staging/jenna-commit-msg.txt`):
    # Why? Passing `-m "Different Message Every Time"` mutates the CLI string on every deploy,
    # causing AI IDE command allowlists ("Yes, Always" / "Always Allow") to re-prompt every time!
    # When an AI agent writes `ai-staging/jenna-commit-msg.txt` first and invokes the 100% static,
    # quote-free command `.\raggiesoft-deployment-tools\jenna-sync.cmd --push` (or
    # `./raggiesoft-deployment-tools/jenna-sync.sh --push`), Jenna reads and immediately deletes
    # that one-shot inbox file here so a stale commit message can never linger on disk.
    local SCOPED_MSG_INBOX="$PARENT_ROOT/ai-staging/jenna-commit-msg-${JENNA_SCOPE_KEY}.txt"
    local COMMIT_MSG_INBOX="$PARENT_ROOT/ai-staging/jenna-commit-msg.txt"
    if [[ -z "$COMMIT_MSG" && "$JENNA_SCOPE_KEY" != "all" && -s "$SCOPED_MSG_INBOX" ]]; then
        COMMIT_MSG="$(tr -d '\r' < "$SCOPED_MSG_INBOX" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        rm -f "$SCOPED_MSG_INBOX"
    elif [[ -z "$COMMIT_MSG" && -s "$COMMIT_MSG_INBOX" ]]; then
        COMMIT_MSG="$(tr -d '\r' < "$COMMIT_MSG_INBOX" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        rm -f "$COMMIT_MSG_INBOX"
    fi

    if [ "$JENNA_SCOPE_KEY" != "all" ]; then
        echo "🎯 JENNA SCOPED PUSH: Active scope = ${JENNA_SCOPE_KEY}"
    fi

    # Stage-aware multi-thread concurrency guard:
    # - If another Jenna `--push` is currently in `PRE_SNAPSHOT`, hands off `$COMMIT_MSG` and skips (`exit 0`).
    # - If another Jenna is already in `COMMITTING_AND_PUSHING`, pauses until she finishes, then pushes if needed!
    acquire_jenna_lock "push"

    # Require a commit message (`-m` or `ai-staging/jenna-commit-msg.txt`) or release tag (`-t`)
    if [[ -z "$COMMIT_MSG" && -z "$TAG_NAME" ]]; then
        echo "🛑 JENNA: MISSING COMMIT MESSAGE"
        show_help
        exit 1
    fi
    
    if [[ -z "$COMMIT_MSG" ]]; then
        COMMIT_MSG="Jenna: Automated sync for release $TAG_NAME"
    fi

    update_jenna_lock_state "PRE_SNAPSHOT" "github_preflight"
    run_github_preflight

    # --- PRE-FLIGHT RELEASE TAG COLLISION CHECK ---
    # If `-t "v1.x.y"` was passed, verify neither local `git show-ref --tags` nor remote
    # `git ls-remote --tags` already has that tag before modifying any repository!
    if [ -n "$TAG_NAME" ]; then
        echo "👱‍♀️ JENNA: Validating tag '$TAG_NAME'..."
        if [ -d "$HUB_ROOT" ]; then
            cd "$HUB_ROOT"
            if git show-ref --tags "$TAG_NAME" --quiet || git ls-remote --tags origin | grep -q "refs/tags/$TAG_NAME"; then
                echo "🛑 JENNA: ABORTING! The tag '$TAG_NAME' is already used in the Hub repository."
                exit 1
            fi
        fi
        if [ -d "$CMS_ROOT" ]; then
            cd "$CMS_ROOT"
            if git show-ref --tags "$TAG_NAME" --quiet || git ls-remote --tags origin | grep -q "refs/tags/$TAG_NAME"; then
                echo "🛑 JENNA: ABORTING! The tag '$TAG_NAME' is already used in the CMS repository."
                exit 1
            fi
        fi
        if [ -d "$NARRATIVES_ROOT" ]; then
            cd "$NARRATIVES_ROOT"
            if git show-ref --tags "$TAG_NAME" --quiet || git ls-remote --tags origin | grep -q "refs/tags/$TAG_NAME"; then
                echo "🛑 JENNA: ABORTING! The tag '$TAG_NAME' is already used in the Narratives repository."
                exit 1
            fi
        fi
        if [ -d "$NEBULAE_ROOT" ]; then
            cd "$NEBULAE_ROOT"
            if git show-ref --tags "$TAG_NAME" --quiet || git ls-remote --tags origin | grep -q "refs/tags/$TAG_NAME"; then
                echo "🛑 JENNA: ABORTING! The tag '$TAG_NAME' is already used in the Nebulae repository."
                exit 1
            fi
        fi
        if [ -d "$PORTFOLIO_ROOT/.git" ]; then
            cd "$PORTFOLIO_ROOT"
            if git show-ref --tags "$TAG_NAME" --quiet || (git remote get-url origin &>/dev/null && git ls-remote --tags origin | grep -q "refs/tags/$TAG_NAME"); then
                echo "🛑 JENNA: ABORTING! The tag '$TAG_NAME' is already used in the Portfolio repository."
                exit 1
            fi
        fi
    fi

    # 1. QA Check (WCAG Alt Text + Missing PHP View 404 Guard)
    update_jenna_lock_state "PRE_SNAPSHOT" "qa_and_sitemaps"
    run_integrity_check

    # 0. SYNC SHARED COMPONENTS LIBRARY (`command cp -rf` bypasses any `alias cp='cp -i'` prompt!)
    if target_enabled "hub" || target_enabled "books"; then
        echo "   -> Syncing /components-library to applications..."
        if [ -d "$SERVER_ROOT/components-library" ]; then
            if target_enabled "hub" && [ -d "$HUB_ROOT" ]; then
                command cp -rf "$SERVER_ROOT/components-library/"* "$HUB_ROOT/includes/"
                echo "      ✓ Synced components to raggiesoft-hub"
            fi
            if target_enabled "books" && [ -d "$BOOKS_ROOT" ]; then
                command cp -rf "$SERVER_ROOT/components-library/"* "$BOOKS_ROOT/includes/"
                echo "      ✓ Synced components to raggiesoft-book-library"
            fi
        fi
    fi

    # 2. Orphan & Exposed-Draft Audit
    if target_enabled "hub"; then
        run_orphan_audit
    fi

    # 3. Generate Hub XML Sitemaps, `robots.txt`, & IndexNow Key
    if target_enabled "hub"; then
        generate_sitemap
    fi

    echo "👱‍♀️ JENNA: Shipping it! Message: \"$COMMIT_MSG\""
    if [ -n "$TAG_NAME" ]; then
        echo "          Applying Tag: $TAG_NAME"
    fi
    if [ -n "$FORCE_FLAG" ]; then
        echo "          ⚠️ EXECUTING FORCE PUSH PROTOCOL ⚠️"
    fi
    echo "          $CONNECTION_MSG"

    # --- PRE-PUSH NARRATIVE, ASSET MINIFICATION, PAIGE, & PANDOC EBOOK PIPELINE ---
    # On Windows Git Bash over Parallels SMB (`Y:\`), APFS NFD Unicode filenames in `character-list/`
    # appear decomposed over SMB; only run the heavy Paige/Pandoc narrative pipeline on Windows if
    # `books/*.md` was actually modified, and skip `git add` in `raggiesoft-narratives` on Windows SMB
    # so APFS NFD filenames are never misread as deletions!
    NARRATIVES_DIRTY=true
    if ! target_enabled "narratives"; then
        NARRATIVES_DIRTY=false
    elif [ "$IS_WINDOWS_GIT_BASH" = true ]; then
        if [ ! -d "$NARRATIVES_ROOT/.git" ] || [ -z "$(command git "${GIT_EXTRA_ARGS[@]}" -C "$NARRATIVES_ROOT" status --porcelain -- books/ 2>/dev/null)" ]; then
            NARRATIVES_DIRTY=false
            echo "👱‍♀️ JENNA: Narratives books/ tree is clean on Windows SMB; skipping unchanged Paige/eBook pass."
        fi
    fi

    if [ "$NARRATIVES_DIRTY" = true ]; then
        echo "👱‍♀️ JENNA: Generating AI Context Lumps..."
        if [ -f "$NARRATIVES_ROOT/scripts/lump_narratives.php" ]; then
            php "$NARRATIVES_ROOT/scripts/lump_narratives.php"
            if [ $? -ne 0 ]; then
                echo "⚠️  JENNA: Warning - Failed to generate AI lumps, continuing anyway..."
            fi
        fi
    fi

    echo "      > Building Stardust Engine Assets..."
    # Inline PHP CSS/JS Minifier: concatenates `css/src/*.css`, strips `/* ... */` block comments
    # and extra whitespace via `preg_replace` / `str_replace`, and emits `.min.css` & `.min.js`!
    php -r '
        $dir = "'"$ASSETS_ROOT"'/stardust-engine-library";
        if (is_dir($dir)) {
            $css = "";
            foreach(glob("$dir/css/src/*.css") as $file) { $css .= file_get_contents($file); }
            $css = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $css);
            $css = str_replace(array("\r\n", "\r", "\n", "\t", "  ", "    ", "    "), "", $css);
            file_put_contents("$dir/css/stardust-engine.min.css", $css);
            foreach(glob("$dir/css/src/theme-*.css") as $file) {
                $name = basename($file, ".css");
                $tcss = file_get_contents($file);
                $tcss = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $tcss);
                $tcss = str_replace(array("
", "
", "
", "	", "  ", "    ", "    "), "", $tcss);
                file_put_contents("$dir/css/" . $name . ".min.css", $tcss);
            }
            
            foreach(glob("$dir/js/src/*.js") as $file) {
                $name = basename($file, ".js");
                $js = file_get_contents($file);
                $js = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $js);
                $js = preg_replace("/^[ 	]+/m", "", $js);
                $js = preg_replace("/
+/", "
", $js);
                file_put_contents("$dir/js/" . $name . ".min.js", $js);
            }
        }
    '

    # Invoke Paige (`paige.php`) & `compile_ebooks.php` whenever Narratives changed (or on macOS/Linux):
    if [ "$NARRATIVES_DIRTY" = true ]; then
        update_jenna_lock_state "PRE_SNAPSHOT" "paige_and_ebooks"
        echo "👱‍♀️ JENNA: Calling Paige (paige.php) to compile Narratives & Books..."
        if [ -f "$DEPLOYMENT_TOOLS_ROOT/paige.php" ]; then
            php "$DEPLOYMENT_TOOLS_ROOT/paige.php"
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! Paige reported an error compiling narratives."
                exit 1
            fi
        else
            echo "⚠️  JENNA: Could not find paige.php in raggiesoft-deployment-tools. Skipping compilation."
        fi

        echo "👱‍♀️ JENNA: Generating EPUB and PDF eBooks..."
        if [ -f "$NARRATIVES_ROOT/scripts/compile_ebooks.php" ]; then
            php "$NARRATIVES_ROOT/scripts/compile_ebooks.php"
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! Failed to compile eBooks."
                exit 1
            fi
        else
            echo "⚠️  JENNA: Could not find compile_ebooks.php. Skipping eBook generation."
        fi
    fi

    # 3.85 MANDATORY USAJOBS.GOV 2-PAGE RESUME CAP, STALE-PDF & BUCKET HYGIENE GATE
    # Why run this check BEFORE pushing any repository or syncing S3 CDN?
    #   1. USAJOBS.gov / OPM federal hiring rules disqualify or truncate resumes > 2 pages.
    #   2. Public `raggiesoft-assets/portfolio/documents/resume/` must NEVER contain editable
    #      `.docx`/`.doc` files or private `*-portal.*` phone-enabled resumes.
    #   3. If `mragsdale-resume.md` was edited more recently than `mragsdale-resume.pdf`,
    #      auto-rebuild via `build-resume.sh` (or abort if WeasyPrint/Pandoc are absent)
    #      so the live public PDF can never silently drift behind Markdown edits!
    RESUME_ASSETS_DIR="$ASSETS_ROOT/portfolio/documents/resume"
    if (target_enabled "portfolio" || target_enabled "assets") && [ -d "$RESUME_ASSETS_DIR" ] && [ -f "$RESUME_ASSETS_DIR/verify-pdf-508.py" ]; then
        echo "👱‍♀️ JENNA: Verifying USAJOBS <= 2-Page Resume Cap, Section 508 PDF/UA-1 & Public Bucket Hygiene..."
        if compgen -G "$RESUME_ASSETS_DIR/*.doc*" > /dev/null || compgen -G "$RESUME_ASSETS_DIR/*-portal*" > /dev/null; then
            echo "🛑 JENNA: ABORTING! Private .docx/.doc or *-portal.* resume artifact detected inside public raggiesoft-assets/portfolio/documents/resume/!"
            exit 1
        fi

        if [ -f "$RESUME_ASSETS_DIR/mragsdale-resume.md" ] && [ -f "$RESUME_ASSETS_DIR/mragsdale-resume.pdf" ]; then
            if [ "$RESUME_ASSETS_DIR/mragsdale-resume.md" -nt "$RESUME_ASSETS_DIR/mragsdale-resume.pdf" ]; then
                if command -v pandoc &>/dev/null && command -v weasyprint &>/dev/null; then
                    echo "   -> mragsdale-resume.md is newer than mragsdale-resume.pdf; auto-rebuilding 2-page PDF/UA-1 & portal editions..."
                    if ! "$RESUME_ASSETS_DIR/build-resume.sh"; then
                        echo "🛑 JENNA: ABORTING! Resume rebuild failed USAJOBS 2-page cap or Section 508 verification."
                        exit 1
                    fi
                else
                    echo "🛑 JENNA: ABORTING! mragsdale-resume.md is newer than mragsdale-resume.pdf and pandoc/weasyprint are not installed on this machine."
                    exit 1
                fi
            fi
        fi

        PY_VALIDATOR_BIN="$(command -v python3 || command -v python || true)"
        if [ -n "$PY_VALIDATOR_BIN" ] && [ -f "$RESUME_ASSETS_DIR/mragsdale-resume.pdf" ]; then
            RESUME_CHECK_TARGETS=("$RESUME_ASSETS_DIR/mragsdale-resume.pdf")
            LOCAL_PORTAL_PDF="$WORKSPACE_ROOT/_resume/resumes/mragsdale-resume-portal.pdf"
            LOCAL_PORTAL_DOCX="$WORKSPACE_ROOT/_resume/resumes/mragsdale-resume-portal.docx"
            [ -f "$LOCAL_PORTAL_PDF" ] && RESUME_CHECK_TARGETS+=("$LOCAL_PORTAL_PDF")
            [ -f "$LOCAL_PORTAL_DOCX" ] && RESUME_CHECK_TARGETS+=("$LOCAL_PORTAL_DOCX")
            if ! "$PY_VALIDATOR_BIN" "$RESUME_ASSETS_DIR/verify-pdf-508.py" "${RESUME_CHECK_TARGETS[@]}"; then
                echo "🛑 JENNA: ABORTING! Resume failed Mandatory USAJOBS 2-Page Maximum or Section 508 / PDF/UA-1 gate."
                exit 1
            fi
        fi
    fi

    # ============================================================================
    # HOW JENNA'S 3-BRANCH GIT COMMIT & PUSH IDIOM WORKS (REPEATED PER REPOSITORY):
    #   1. `git add .` (or `git add -A`) stages modified, added, and deleted files.
    #   2. `if ! git diff-index --quiet HEAD --; then`:
    #      `git diff-index --quiet HEAD --` returns exit code `1` (false) when staged
    #      changes exist! `!` flips that to true -> commits with `$COMMIT_MSG` & pushes.
    #   3. `elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then`:
    #      What if we committed locally earlier on airplane/blocked WiFi (`CAN_PUSH_GITHUB=false`)
    #      and now have WiFi again with zero new file edits? `origin/main..HEAD` lists any
    #      local commits ahead of GitHub and pushes them automatically!
    #   4. `else`: Repository is 100% clean & synced—skip in milliseconds!
    # ============================================================================

    # 3.9 PRE-SYNC SHARED CSS/JS ASSETS TO DIGITALOCEAN SPACES CDN FIRST
    # Why sync `common/`, `nebulae/`, and `storetrainer/` BEFORE pushing HTML repos in Step 4?
    # Because `sarah.timer` runs every 5 minutes on NYC1! Uploading `raggiesoft-network.css`
    # and `raggiesoft-network.js` to `do-spaces:assets.raggiesoft.com` FIRST guarantees that
    # when any browser or Cloudflare edge PoP requests a new `?v=...` query string right after
    # an HTML deploy, the updated CSS/JS is ALREADY live on DigitalOcean Spaces (eliminating
    # stale edge-cache race conditions!).
    # Transition concurrency lock from `PRE_SNAPSHOT` -> `COMMITTING_AND_PUSHING`!
    # Any co-thread commit notes recorded while we were in `PRE_SNAPSHOT` are folded
    # into `$COMMIT_MSG` right here before Step 4 commits the first repository, and any
    # new Jenna invocation arriving AFTER this line will pause until we finish!
    if [ -s "$JENNA_LOCK_COMSG_FILE" ]; then
        while IFS= read -r co_line; do
            co_line="${co_line%$'\r'}"
            if [ -n "$co_line" ] && [[ "$COMMIT_MSG" != *"$co_line"* ]]; then
                COMMIT_MSG="$COMMIT_MSG; $co_line"
            fi
        done < "$JENNA_LOCK_COMSG_FILE"
        rm -f "$JENNA_LOCK_COMSG_FILE" 2>/dev/null || true
    fi
    update_jenna_lock_state "COMMITTING_AND_PUSHING" "git_and_cdn_push"

    if target_enabled "assets"; then
        echo "   0. Pre-syncing shared CSS & JS assets to DigitalOcean Spaces CDN before HTML builds..."
        run_cdn_preflight
        if [ "$CAN_SYNC_CDN" = true ]; then
            for PRE_DIR in common nebulae storetrainer; do
                if [ -d "$ASSETS_ROOT/$PRE_DIR" ]; then
                    "$RCLONE_BIN" sync "$ASSETS_ROOT/$PRE_DIR" "do-spaces:assets.raggiesoft.com/$PRE_DIR" \
                        --config "$RCLONE_CONF" \
                        --exclude "._*" \
                        --exclude ".DS_Store" \
                        --s3-acl public-read \
                        "${RCLONE_PERF_FLAGS[@]}"
                fi
            done
        fi
    fi

    # 4. HUB PUSH (`raggiesoft.com/www`)
    if target_enabled "hub" && [ -d "$HUB_ROOT" ]; then
        echo "   1. Packaging the Hub..."
        cd "$HUB_ROOT"
        git add .
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Code committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending commits from a previous run. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending code sent to GitHub."
        else
             echo "      (Hub is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Hub with tag: $TAG_NAME..."
            git tag -a "$TAG_NAME" -m "Release $TAG_NAME"
            git push origin "$TAG_NAME"
            echo "      ✓ Hub Tag sent to GitHub."
        fi
    fi

    # 4.5 CMS PUSH
    if target_enabled "cms" && [ -d "$CMS_ROOT" ]; then
        echo "   -> Packaging the Stardust Engine CMS..."
        cd "$CMS_ROOT"
        git add .
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ CMS code committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending CMS commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending CMS code sent to GitHub."
        else
             echo "      (CMS is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping CMS with tag: $TAG_NAME..."
            git tag -a "$TAG_NAME" -m "Release $TAG_NAME"
            git push origin "$TAG_NAME"
            echo "      ✓ CMS Tag sent to GitHub."
        fi
    fi
    
    # 4.6 NARRATIVES PUSH (Protected against macOS APFS NFD -> Windows SMB Unicode filename skew)
    if target_enabled "narratives" && [ -d "$NARRATIVES_ROOT" ] && [ "$NARRATIVES_DIRTY" = true ]; then
        echo "   -> Packaging the Narratives..."
        cd "$NARRATIVES_ROOT"
        git add .
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Narratives committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending Narratives commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending Narratives code sent to GitHub."
        else
             echo "      (Narratives are clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Narratives with tag: $TAG_NAME..."
            git tag -a "$TAG_NAME" -m "Release $TAG_NAME"
            git push origin "$TAG_NAME"
            echo "      ✓ Narratives Tag sent to GitHub."
        fi
    fi

    # 4.7 NEBULAE PUSH (`nebulae.raggiesoft.com`)
    if target_enabled "nebulae" && [ -d "$NEBULAE_ROOT" ]; then
        echo "   -> Packaging the Nebulae Cosmic Observatory (nebulae.raggiesoft.com)..."
        cd "$NEBULAE_ROOT"
        if [ -f "$NEBULAE_ROOT/package.json" ]; then
            run_non_interactive_npm run build
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! Nebulae Observatory build failed."
                exit 1
            fi
        fi
        git add -A
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Nebulae committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending Nebulae commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending Nebulae code sent to GitHub."
        else
             echo "      (Nebulae is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Nebulae with tag: $TAG_NAME..."
            git tag -a "$TAG_NAME" -m "Release $TAG_NAME"
            git push origin "$TAG_NAME"
            echo "      ✓ Nebulae Tag sent to GitHub."
        fi
    fi

    # 4.75 BOOKS REPO PUSH (`books.raggiesoft.com` — includes fresh route maps & sitemaps generated by `paige.php`!)
    if target_enabled "books" && [ -d "$BOOKS_ROOT" ]; then
        echo "   -> Checking Books Repo..."
        cd "$BOOKS_ROOT"
        git add .
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Books committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending Books commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending Books code sent to GitHub."
        else
             echo "      (Books is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Books with tag: $TAG_NAME..."
            git tag "$TAG_NAME"
            git push origin "$TAG_NAME"
        fi
    fi

    # 4.8 LORE PUSH (`lore.raggiesoft.com` — Next.js 16 + React 19 + Tailwind CSS v4 Static Graph)
    # Note the self-healing Next.js 16 security auto-upgrade pattern:
    #   1. `auto_upgrade_nextjs_if_requested` checks if Next.js has published a required security patch.
    #   2. Runs `npm run build` via `run_non_interactive_npm` (`< /dev/null`).
    #   3. If `$? -ne 0` (`$?` = exit code of the immediately preceding command; `-ne 0` = non-zero / failed),
    #      re-runs `auto_upgrade_nextjs_if_requested` + `npm run build` once before aborting (`exit 1`)!
    if target_enabled "lore" && [ -d "$LORE_ROOT" ]; then
        echo "   -> Packaging the Lore Graph..."
        cd "$LORE_ROOT"
        
        auto_upgrade_nextjs_if_requested
        echo "      > Compiling Static HTML Graph..."
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "      ⚠️  Next.js build requested a retry; re-running automatically..."
            auto_upgrade_nextjs_if_requested
            run_non_interactive_npm run build
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! Next.js static build failed in raggiesoft-lore."
                exit 1
            fi
        fi
        
        git add .
        
        # `! git diff-index --quiet HEAD --` is true when staged/working files differ from `HEAD`:
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Lore committed and sent to GitHub."
        # Otherwise check if local `HEAD` has unpushed commits ahead of `origin/main` (`origin/main..HEAD`):
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending Lore commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending Lore code sent to GitHub."
        else
             echo "      (Lore is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Lore with tag: $TAG_NAME..."
            git tag "$TAG_NAME"
            git push origin "$TAG_NAME"
        fi
    fi

    # 4.9 MUSIC PUSH (`music.raggiesoft.com` — The Listening Room, SvelteKit 2 + Svelte 5 Runes)
    # Runs BOTH `npm run build` (compiles the production SvelteKit bundle & service worker) AND
    # `npm run check` (`svelte-check` static TypeScript/Runes type-checker). If type-checking fails
    # (`$? -ne 0`), Jenna halts immediately (`exit 1`) so broken UI types never ship!
    if target_enabled "music" && [ -d "$MUSIC_ROOT" ]; then
        echo "   -> Packaging Engine Room Records (music.raggiesoft.com)..."
        cd "$MUSIC_ROOT"
        
        echo "      > Compiling dynamic Engine Room Records catalog & static PWA build..."
        run_non_interactive_npm run build
        run_non_interactive_npm run check
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! SvelteKit check failed in raggiesoft-music."
            exit 1
        fi
        
        git add .
        
        if ! git diff-index --quiet HEAD --; then
             git commit -m "$COMMIT_MSG"
             git push $FORCE_FLAG origin main
             echo "      ✓ Music platform committed and sent to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
             echo "      ⚠️  Found pending Music commits. Pushing now..."
             git push $FORCE_FLAG origin main
             echo "      ✓ Pending Music code sent to GitHub."
        else
             echo "      (Music is clean and up to date.)"
             if [ -n "$FORCE_FLAG" ]; then
                 echo "      ⚠️  Force pushing anyway..."
                 git push $FORCE_FLAG origin main
             fi
        fi

        if [ -n "$TAG_NAME" ]; then
            echo "      > Stamping Music with tag: $TAG_NAME..."
            git tag "$TAG_NAME"
            git push origin "$TAG_NAME"
        fi
    fi

    # ============================================================================
    # 4.95–4.99 SPECIALIZED STATIC SUBDOMAIN BUILDS & GIT PUSHES
    # ============================================================================
    # HOW THE GIT GUARD CONDITIONS WORK IN SECTIONS 4.95–4.99:
    #   - `git add -A`: Stages all new, modified, AND deleted files across the repo.
    #   - `! git rev-parse --verify HEAD &>/dev/null`: Handles a brand-new `git init` repo
    #     that has ZERO commits yet (where `HEAD` does not exist yet, so `diff-index HEAD` fails!).
    #   - `if git remote get-url origin &>/dev/null`: Checks whether a GitHub `origin` URL is
    #     configured yet—if yes, pushes with `git push -u` (`-u` = `--set-upstream`, linking local
    #     `main` to `origin/main` for future pulls/pushes); if no, commits cleanly locally!

    # 4.95 ENGINE ROOM RECORDS IMPRINT PUSH (`engineroom.raggiesoft.com` — Astro 6 Static SSG)
    if target_enabled "engineroom" && [ -d "$ENGINEROOM_ROOT" ] && [ -f "$ENGINEROOM_ROOT/package.json" ]; then
        echo "   -> Packaging Engine Room Records Imprint (engineroom.raggiesoft.com)..."
        cd "$ENGINEROOM_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Astro 6 build failed in engineroom.raggiesoft.com."
            exit 1
        fi
        if [ -d "$ENGINEROOM_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Engine Room Records Imprint committed and sent to GitHub."
                else
                    echo "      ✓ Engine Room Records Imprint committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Engine Room Records Imprint code sent to GitHub."
            else
                echo "      (Engine Room Records Imprint is clean and up to date.)"
            fi
        fi
    fi

    # 4.96 THE STARDUST ENGINE PUSH (`stardust.raggiesoft.com` — Nuxt 4 + Vue 3 Static SSG)
    if target_enabled "stardust" && [ -d "$STARDUST_ROOT" ] && [ -f "$STARDUST_ROOT/package.json" ]; then
        echo "   -> Packaging The Stardust Engine (stardust.raggiesoft.com)..."
        cd "$STARDUST_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Nuxt 4 build failed in stardust.raggiesoft.com."
            exit 1
        fi
        if [ -d "$STARDUST_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ The Stardust Engine committed and sent to GitHub."
                else
                    echo "      ✓ The Stardust Engine committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending The Stardust Engine code sent to GitHub."
            else
                echo "      (The Stardust Engine is clean and up to date.)"
            fi
        fi
    fi

    # 4.97 RAGGIESOFT MEDIA CORPORATE HUB PUSH (`corporate.raggiesoft.com` — Bootstrap 5.3.8 Static SSG)
    if target_enabled "corporate" && [ -d "$CORPORATE_ROOT" ] && [ -f "$CORPORATE_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Media Corporate Hub (corporate.raggiesoft.com)..."
        cd "$CORPORATE_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Bootstrap 5.3.8 build failed in corporate.raggiesoft.com."
            exit 1
        fi
        if [ -d "$CORPORATE_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Media Corporate Hub committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Media Corporate Hub committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Media Corporate Hub code sent to GitHub."
            else
                echo "      (RaggieSoft Media Corporate Hub is clean and up to date.)"
            fi
        fi
    fi

    # 4.98 RAGGIESOFT STORETRAINER PUSH (`storetrainer.raggiesoft.com` — Vanilla TypeScript + Classic Win32 CSS)
    if target_enabled "storetrainer-web" && [ -d "$STORETRAINER_ROOT" ] && [ -f "$STORETRAINER_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft StoreTrainer (storetrainer.raggiesoft.com)..."
        cd "$STORETRAINER_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Vanilla TypeScript build failed in storetrainer.raggiesoft.com."
            exit 1
        fi
        if [ -d "$STORETRAINER_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft StoreTrainer committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft StoreTrainer committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft StoreTrainer code sent to GitHub."
            else
                echo "      (RaggieSoft StoreTrainer is clean and up to date.)"
            fi
        fi
    fi

    # 4.99 RAGGIESOFT BACKSTAGE PUSH (`backstage.raggiesoft.com` — Web Awesome Pro + Font Awesome Pro+ SSG & PWA)
    if target_enabled "backstage" && [ -d "$BACKSTAGE_ROOT" ] && [ -f "$BACKSTAGE_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Backstage (backstage.raggiesoft.com)..."
        cd "$BACKSTAGE_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Web Awesome Pro SSG build failed in backstage.raggiesoft.com."
            exit 1
        fi
        if [ -d "$BACKSTAGE_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Backstage committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Backstage committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Backstage code sent to GitHub."
            else
                echo "      (RaggieSoft Backstage is clean and up to date.)"
            fi
        fi
    fi

    # 4.992 ENGINE ROOM RECORDS PLANETARIUM PUSH (`planetarium.raggiesoft.com` — server-side PHP 8.5 + Web Awesome Pro)
    # No npm build: the site is plain PHP. Before committing, Jenna:
    #   1. refreshes `data/shows.json` from The Listening Room catalog (`php bin/sync-catalog.php`),
    #   2. runs `php -l` (PHP's built-in syntax checker) on every `.php` file, aborting on any error.
    if target_enabled "planetarium" && [ -d "$PLANETARIUM_ROOT" ] && [ -f "$PLANETARIUM_ROOT/public/index.php" ]; then
        echo "   -> Packaging Engine Room Records Planetarium (planetarium.raggiesoft.com)..."
        cd "$PLANETARIUM_ROOT"
        if ! php bin/sync-catalog.php < /dev/null; then
            echo "🛑 JENNA: ABORTING! Planetarium show-data sync failed (php bin/sync-catalog.php)."
            exit 1
        fi
        PLANETARIUM_LINT_FAIL=0
        while IFS= read -r -d '' pl_php; do
            if ! php -l "$pl_php" > /dev/null; then
                echo "🛑 JENNA: PHP syntax error in $pl_php"
                PLANETARIUM_LINT_FAIL=1
            fi
        done < <(find "$PLANETARIUM_ROOT" -name '*.php' -not -path '*/.git/*' -print0)
        if [ "$PLANETARIUM_LINT_FAIL" -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! PHP lint failed in planetarium.raggiesoft.com."
            exit 1
        fi
        if [ -d "$PLANETARIUM_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Planetarium committed and sent to GitHub."
                else
                    echo "      ✓ Planetarium committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Planetarium code sent to GitHub."
            else
                echo "      (Planetarium is clean and up to date.)"
            fi
        fi
    fi

    # 4.995 CEDAR RUN LAUNCHPAD PUSH (`cedarrun.raggiesoft.com` — SolidJS + TypeScript + Vite Static SSG)
    if target_enabled "cedarrun" && [ -d "$CEDARRUN_ROOT" ] && [ -f "$CEDARRUN_ROOT/package.json" ]; then
        echo "   -> Packaging Cedar Run Wilderness Launchpad (cedarrun.raggiesoft.com)..."
        cd "$CEDARRUN_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! SolidJS SSG build failed in cedarrun.raggiesoft.com."
            exit 1
        fi
        if [ -d "$CEDARRUN_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Cedar Run Launchpad committed and sent to GitHub."
                else
                    echo "      ✓ Cedar Run Launchpad committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Cedar Run Launchpad code sent to GitHub."
            else
                echo "      (Cedar Run Launchpad is clean and up to date.)"
            fi
        fi
    fi

    # 4.996 RAGGIESOFT STORY CROSSROADS PUSH (`crossroads.raggiesoft.com` — Eleventy v3 + Lit 3 + TypeScript SSG)
    if target_enabled "crossroads" && [ -d "$CROSSROADS_ROOT" ] && [ -f "$CROSSROADS_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Story Crossroads (crossroads.raggiesoft.com)..."
        cd "$CROSSROADS_ROOT"
        if [ ! -d "$CROSSROADS_ROOT/node_modules" ]; then
            echo "      > Installing Eleventy v3 + Lit 3 dependencies non-interactively..."
            run_non_interactive_npm install
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Eleventy v3 + Lit 3 SSG build failed in crossroads.raggiesoft.com."
            exit 1
        fi
        if [ -d "$CROSSROADS_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Story Crossroads committed and sent to GitHub."
                else
                    echo "      ✓ Story Crossroads committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Story Crossroads code sent to GitHub."
            else
                echo "      (Story Crossroads is clean and up to date.)"
            fi
        fi
    fi

    # 4.997 UNCHARTED WAYSTATION PUSH (`waystation.raggiesoft.com` — Mithril.js + TypeScript Hyperscript SSG)
    if target_enabled "waystation" && [ -d "$WAYSTATION_ROOT" ] && [ -f "$WAYSTATION_ROOT/package.json" ]; then
        echo "   -> Packaging The Uncharted Waystation (waystation.raggiesoft.com)..."
        cd "$WAYSTATION_ROOT"
        if [ ! -d "$WAYSTATION_ROOT/node_modules" ]; then
            echo "      > Installing Mithril.js + TypeScript dependencies non-interactively..."
            run_non_interactive_npm install
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Mithril.js SSG build failed in waystation.raggiesoft.com."
            exit 1
        fi
        if [ -d "$WAYSTATION_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Uncharted Waystation committed and sent to GitHub."
                else
                    echo "      ✓ Uncharted Waystation committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Uncharted Waystation code sent to GitHub."
            else
                echo "      (Uncharted Waystation is clean and up to date.)"
            fi
        fi
    fi

    # 4.998 JESSICA SANCTUARY GUIDE PUSH (`jessica.raggiesoft.com` — Preact 10 + Signals + TypeScript + Vite Static SSG)
    if target_enabled "jessica" && [ -d "$JESSICA_ROOT" ] && [ -f "$JESSICA_ROOT/package.json" ]; then
        echo "   -> Packaging Jessica — Keeper of the House (jessica.raggiesoft.com)..."
        cd "$JESSICA_ROOT"
        if [ ! -d "$JESSICA_ROOT/node_modules" ]; then
            echo "      > Installing Preact 10 + Signals + TypeScript dependencies non-interactively..."
            run_non_interactive_npm install
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Preact + Signals SSG build failed in jessica.raggiesoft.com."
            exit 1
        fi
        if [ -d "$JESSICA_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Jessica Sanctuary Guide committed and sent to GitHub."
                else
                    echo "      ✓ Jessica Sanctuary Guide committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Jessica Sanctuary Guide code sent to GitHub."
            else
                echo "      (Jessica Sanctuary Guide is clean and up to date.)"
            fi
        fi
    fi

    # 4.9985 RAGGIESOFT STUDIO UPDATES PUSH (`updates.raggiesoft.com` — Zero-Dependency Node ESM SSG)
    # Also triggers automatically whenever `UPDATES_ROOT` has pending dispatch entries (unless explicitly `--exclude updates`)!
    local UPDATES_HAS_PENDING=false
    if [ -d "$UPDATES_ROOT/.git" ] && [[ "$RESOLVED_EXCLUDE_SET" != *" updates "* ]]; then
        if [ -n "$(git -C "$UPDATES_ROOT" status --porcelain 2>/dev/null)" ] || ! git -C "$UPDATES_ROOT" rev-parse --verify HEAD &>/dev/null; then
            UPDATES_HAS_PENDING=true
        fi
    fi
    if ( target_enabled "updates" || [ "$UPDATES_HAS_PENDING" = true ] ) && [ -d "$UPDATES_ROOT" ] && [ -f "$UPDATES_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Studio Updates — Apartment 3B Dispatch Desk (updates.raggiesoft.com)..."
        cd "$UPDATES_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Studio Updates SSG build failed in updates.raggiesoft.com."
            exit 1
        fi
        if [ -d "$UPDATES_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Studio Updates committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Studio Updates committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Studio Updates code sent to GitHub."
            else
                echo "      (RaggieSoft Studio Updates is clean and up to date.)"
            fi
        fi
    fi

    # 4.9986 THE GREAT BEYOND PUSH (`greatbeyond.raggiesoft.com` — Zero-Dependency Node ESM SSG)
    if target_enabled "greatbeyond" && [ -d "$GREATBEYOND_ROOT" ] && [ -f "$GREATBEYOND_ROOT/package.json" ]; then
        echo "   -> Packaging The Great Beyond — Grand Concourse Zero (greatbeyond.raggiesoft.com)..."
        cd "$GREATBEYOND_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! The Great Beyond SSG build failed in greatbeyond.raggiesoft.com."
            exit 1
        fi
        if [ -d "$GREATBEYOND_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ The Great Beyond committed and sent to GitHub."
                else
                    echo "      ✓ The Great Beyond committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending The Great Beyond code sent to GitHub."
            else
                echo "      (The Great Beyond is clean and up to date.)"
            fi
        fi
    fi

    # 4.9987 REPUBLICA DE VALDAURA PUSH (`valdaura.raggiesoft.com` — 7-Locale Zero-Dependency Node ESM SSG)
    if target_enabled "valdaura" && [ -d "$VALDAURA_ROOT" ] && [ -f "$VALDAURA_ROOT/package.json" ]; then
        echo "   -> Packaging Republica de Valdaura Civic & Language Portal (valdaura.raggiesoft.com)..."
        cd "$VALDAURA_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Republica de Valdaura SSG build failed in valdaura.raggiesoft.com."
            exit 1
        fi
        if [ -d "$VALDAURA_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Republica de Valdaura committed and sent to GitHub."
                else
                    echo "      ✓ Republica de Valdaura committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Republica de Valdaura code sent to GitHub."
            else
                echo "      (Republica de Valdaura is clean and up to date.)"
            fi
        fi
    fi

    # 4.9988 CASTÈLD DE PIERALTA PUSH (`pieralta.raggiesoft.com` — 7-Locale Zero-Dependency Node ESM SSG)
    if target_enabled "pieralta" && [ -d "$PIERALTA_ROOT" ] && [ -f "$PIERALTA_ROOT/package.json" ]; then
        echo "   -> Packaging Castèld de Pieralta Sanctuary & Checkpoint Delta Museum (pieralta.raggiesoft.com)..."
        cd "$PIERALTA_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Castèld de Pieralta SSG build failed in pieralta.raggiesoft.com."
            exit 1
        fi
        if [ -d "$PIERALTA_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Castèld de Pieralta committed and sent to GitHub."
                else
                    echo "      ✓ Castèld de Pieralta committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Castèld de Pieralta code sent to GitHub."
            else
                echo "      (Castèld de Pieralta is clean and up to date.)"
            fi
        fi
    fi

    # 4.9989 RAGGIESOFT OFFICIAL STOREFRONT PUSH (`store.raggiesoft.com` — Headless Fourthwall Node ESM SSG)
    if target_enabled "store" && [ -d "$STORE_ROOT" ] && [ -f "$STORE_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Official Storefront (store.raggiesoft.com)..."
        cd "$STORE_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! RaggieSoft Storefront SSG build failed in store.raggiesoft.com."
            exit 1
        fi
        if [ -d "$STORE_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Storefront committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Storefront committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Storefront code sent to GitHub."
            else
                echo "      (RaggieSoft Storefront is clean and up to date.)"
            fi
        fi
    fi

    # 4.9989B RAGGIESOFT SETTINGS & PREFERENCES API PUSH (`settings.raggiesoft.com` — 9-Locale Zero-Dependency Node ESM SSG)
    if target_enabled "settings" && [ -d "$SETTINGS_ROOT" ] && [ -f "$SETTINGS_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Settings & Preferences API (settings.raggiesoft.com)..."
        cd "$SETTINGS_ROOT"
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! RaggieSoft Settings SSG build failed in settings.raggiesoft.com."
            exit 1
        fi
        if [ -d "$SETTINGS_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Settings committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Settings committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Settings code sent to GitHub."
            else
                echo "      (RaggieSoft Settings is clean and up to date.)"
            fi
        fi
    fi

    # 4.999 RAGGIESOFT LAUNCHER PUSH (`launcher.raggiesoft.com` — Fluent UI Web Components + TypeScript + Vite Static SSG)
    if target_enabled "launcher" && [ -d "$LAUNCHER_ROOT" ] && [ -f "$LAUNCHER_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Launcher Portal (launcher.raggiesoft.com)..."
        cd "$LAUNCHER_ROOT"
        if [ ! -d "$LAUNCHER_ROOT/node_modules" ]; then
            echo "      > Installing Fluent UI Web Components + TypeScript + Vite dependencies non-interactively..."
            run_non_interactive_npm install
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! npm install failed in launcher.raggiesoft.com."
                exit 1
            fi
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Fluent UI Web Components SSG build failed in launcher.raggiesoft.com."
            exit 1
        fi
        if [ -d "$LAUNCHER_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Launcher Portal committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Launcher Portal committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Launcher Portal code sent to GitHub."
            else
                echo "      (RaggieSoft Launcher Portal is clean and up to date.)"
            fi
        fi
    fi

    # 4.9995 RAGGIESOFT ACCESSIBILITY STUDIO SUB-APP BUILD (`raggiesoftstudio.com/accessibility-studio`, `301` target of `a11y.raggiesoft.com` — IBM Carbon + TS + Vite SSG)
    A11Y_SUBAPP_DIRTY=false
    if target_enabled "a11y-web" && [ -d "$A11Y_ROOT" ] && [ -f "$A11Y_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Accessibility Studio Sub-Portal (raggiesoftstudio.com/accessibility-studio)..."
        cd "$A11Y_ROOT"
        if [ -n "$(command git "${GIT_EXTRA_ARGS[@]}" status --porcelain 2>/dev/null)" ] || [ ! -d "$A11Y_ROOT/dist" ]; then
            A11Y_SUBAPP_DIRTY=true
        fi
        if [ ! -d "$A11Y_ROOT/node_modules" ]; then
            echo "      > Installing IBM Carbon Web Components + Styles + TypeScript + Vite dependencies non-interactively..."
            run_non_interactive_npm install
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! npm install failed in subdomains/a11y."
                exit 1
            fi
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! IBM Carbon SSG build failed in subdomains/a11y."
            exit 1
        fi
        if [ -d "$A11Y_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                A11Y_SUBAPP_DIRTY=true
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Accessibility Studio Sub-Portal committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Accessibility Studio Sub-Portal committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Accessibility Studio Sub-Portal code sent to GitHub."
            else
                echo "      (RaggieSoft Accessibility Studio Sub-Portal is clean and up to date.)"
            fi
        fi
    fi

    # 4.9996 RAGGIESOFT STUDIO PORTAL PUSH (`raggiesoftstudio.com` — Astro + Tailwind CSS v4 Static SSG)
    if target_enabled "studio-web" && [ -d "$RAGGIESOFT_STUDIO_WEB_ROOT" ] && [ -f "$RAGGIESOFT_STUDIO_WEB_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Studio Portal (raggiesoftstudio.com — Astro Static SSG)..."
        cd "$RAGGIESOFT_STUDIO_WEB_ROOT"
        if [ ! -d "$RAGGIESOFT_STUDIO_WEB_ROOT/node_modules" ]; then
            echo "      > Installing Astro + Tailwind CSS v4 dependencies non-interactively..."
            run_non_interactive_npm install
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! npm install failed in raggiesoftstudio.com."
                exit 1
            fi
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Astro Static SSG build failed in raggiesoftstudio.com."
            exit 1
        fi
        if [ -d "$RAGGIESOFT_STUDIO_WEB_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Installer Studio Storefront committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Installer Studio Storefront committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Installer Studio Storefront code sent to GitHub."
            else
                echo "      (RaggieSoft Installer Studio Storefront is clean and up to date.)"
            fi
        fi
    fi

    # 4.9997 RAGGIESOFT DEVELOPER HUB PUSH (`raggiesoft.dev` — Alpine.js + TS + Vite Static SSG)
    if target_enabled "dev-web" && [ -d "$RAGGIESOFT_DEV_WEB_ROOT" ] && [ -f "$RAGGIESOFT_DEV_WEB_ROOT/package.json" ]; then
        echo "   -> Packaging RaggieSoft Developer Hub (raggiesoft.dev)..."
        cd "$RAGGIESOFT_DEV_WEB_ROOT"
        if [ ! -d "$RAGGIESOFT_DEV_WEB_ROOT/node_modules" ]; then
            echo "      > Installing Alpine.js + TypeScript + Vite dependencies non-interactively..."
            run_non_interactive_npm install
            if [ $? -ne 0 ]; then
                echo "🛑 JENNA: ABORTING! npm install failed in raggiesoft.dev."
                exit 1
            fi
        fi
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Alpine.js SSG build failed in raggiesoft.dev."
            exit 1
        fi
        if [ -d "$RAGGIESOFT_DEV_WEB_ROOT/.git" ]; then
            git add -A
            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ RaggieSoft Developer Hub committed and sent to GitHub."
                else
                    echo "      ✓ RaggieSoft Developer Hub committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending RaggieSoft Developer Hub code sent to GitHub."
            else
                echo "      (RaggieSoft Developer Hub is clean and up to date.)"
            fi
        fi
    fi


    # 4.10 PORTFOLIO PUSH (`michaelpragsdale.com` — Angular 19 Zoneless Build)
    if target_enabled "portfolio" && [ -d "$PORTFOLIO_ROOT" ]; then
        echo "   -> Packaging Executive Systems Architect Dossier (michaelpragsdale.com)..."
        cd "$PORTFOLIO_ROOT"

        echo "      > Compiling Angular 19 Zoneless static build..."
        run_non_interactive_npm run build
        if [ $? -ne 0 ]; then
            echo "🛑 JENNA: ABORTING! Angular production build failed in raggiesoft-portfolio."
            exit 1
        fi

        if [ -d "$PORTFOLIO_ROOT/.git" ]; then
            # If the local repo was re-initialized without common ancestor (`! git merge-base`),
            # `git reset --soft origin/main` keeps our newly built working files while attaching cleanly onto `origin/main`!
            if git remote get-url origin &>/dev/null; then
                git fetch origin main 2>/dev/null || true
                if git rev-parse --verify origin/main &>/dev/null && ! git merge-base origin/main HEAD &>/dev/null; then
                    echo "      > Grafting Angular 19 Portfolio Dossier onto historical origin/main..."
                    git reset --soft origin/main
                fi
            fi
            git add -A

            if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
                git commit -m "$COMMIT_MSG"
                if git remote get-url origin &>/dev/null; then
                    git push -u $FORCE_FLAG origin main
                    echo "      ✓ Portfolio Dossier committed and sent to GitHub."
                else
                    echo "      ✓ Portfolio Dossier committed locally (awaiting GitHub 'origin' remote)."
                fi
            elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
                echo "      ⚠️  Found pending Portfolio commits. Pushing now..."
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Pending Portfolio code sent to GitHub."
            else
                echo "      (Portfolio Dossier is clean and up to date.)"
                if [ -n "$FORCE_FLAG" ] && git remote get-url origin &>/dev/null; then
                    echo "      ⚠️  Force pushing anyway..."
                    git push -u $FORCE_FLAG origin main
                fi
            fi

            if [ -n "$TAG_NAME" ]; then
                echo "      > Stamping Portfolio with tag: $TAG_NAME..."
                git tag "$TAG_NAME"
                if git remote get-url origin &>/dev/null; then
                    git push origin "$TAG_NAME"
                fi
            fi
        fi
    fi

    # 4.11 DEPLOYMENT TOOLS PUSH (`/raggiesoft-deployment-tools` — syncs Jenna, Sarah, Paige, & Harper to GitHub!)
    if target_enabled "deployment-tools" && [ -d "$DEPLOYMENT_TOOLS_ROOT/.git" ]; then
        echo "   -> Packaging Deployment Tools (/raggiesoft-deployment-tools)..."
        cd "$DEPLOYMENT_TOOLS_ROOT"
        git add .

        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Deployment Tools committed and sent to GitHub."
            else
                echo "      ✓ Deployment Tools committed locally (awaiting GitHub 'origin' remote)."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            echo "      ⚠️  Found pending Deployment Tools commits. Pushing now..."
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending Deployment Tools sent to GitHub."
        else
            echo "      (Deployment Tools are clean and up to date.)"
        fi
    fi

    # 4.12 NGINX CONFIG PUSH (`/nginx-config` — picked up atomically by Sarah's `sync_nginx_vhosts`!)
    if target_enabled "nginx-config" && [ -d "$NGINX_CONFIG_ROOT/.git" ]; then
        echo "   -> Packaging Nginx Configurations (/nginx-config)..."
        cd "$NGINX_CONFIG_ROOT"
        git add .

        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Nginx Configs committed and sent to GitHub."
            else
                echo "      ✓ Nginx Configs committed locally (awaiting GitHub 'origin' remote)."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            echo "      ⚠️  Found pending Nginx Config commits. Pushing now..."
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending Nginx Configs sent to GitHub."
        else
            echo "      (Nginx Configs are clean and up to date.)"
        fi
    fi

    # 4.13 DESKTOP STORETRAINER REPOSITORY PUSH (`/desktop-apps/storetrainer` -> github.com/raggiesoft/storetrainer)
    if target_enabled "storetrainer" && [ -d "$DESKTOP_STORETRAINER_ROOT/.git" ]; then
        echo "   -> Packaging Desktop StoreTrainer Repository (/desktop-apps/storetrainer)..."
        cd "$DESKTOP_STORETRAINER_ROOT"
        # Non-interactive C++20 & RaggieScript (`use storescript;` / `use installer;`) pre-push check
        if [ -f "$DESKTOP_STORETRAINER_ROOT/cpp-v2.0/src/StoreTrainerMain.cpp" ]; then
            local RSSC_BIN=""
            if [ "$IS_WINDOWS_GIT_BASH" = true ]; then
                for cand in \
                    "$DESKTOP_APPS_ROOT/raggiescript/bin/arm64/raggiescript.exe" \
                    "$DESKTOP_APPS_ROOT/raggiescript/bin/x64/raggiescript.exe"; do
                    if [ -x "$cand" ] || [ -f "$cand" ]; then
                        RSSC_BIN="$cand"
                        break
                    fi
                done
            elif [ -x "$DESKTOP_APPS_ROOT/raggiescript/bin/raggiescript" ]; then
                RSSC_BIN="$DESKTOP_APPS_ROOT/raggiescript/bin/raggiescript"
            fi
            if [ -n "$RSSC_BIN" ]; then
                for rssc_file in \
                    "$DESKTOP_STORETRAINER_ROOT/cpp-v2.0/installer-prep/storetrainer-setup.rssc" \
                    "$DESKTOP_STORETRAINER_ROOT"/cpp-v2.0/samples/storescripts/*.rssc; do
                    if [ -f "$rssc_file" ]; then
                        local rssc_arg="$rssc_file"
                        if [ "$IS_WINDOWS_GIT_BASH" = true ] && command -v cygpath &>/dev/null; then
                            rssc_arg="$(cygpath -w "$rssc_file")"
                        fi
                        "$RSSC_BIN" check "$rssc_arg" >/dev/null
                        if [ $? -ne 0 ]; then
                            echo "🛑 JENNA: ABORTING! RaggieScript check failed on $rssc_file."
                            exit 1
                        fi
                    fi
                done
            fi
        fi

        git add -A

        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ StoreTrainer Desktop repo committed and sent to GitHub."
            else
                echo "      ✓ StoreTrainer Desktop repo committed locally."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            echo "      ⚠️  Found pending StoreTrainer Desktop commits. Pushing now..."
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending StoreTrainer Desktop commits sent to GitHub."
        else
            echo "      (StoreTrainer Desktop repo is clean and up to date.)"
        fi
    fi

    # 4.14 DESKTOP ACCESSIBILITY STUDIO IDE REPOSITORY PUSH (`/desktop-apps/accessibility-studio` -> github.com/raggiesoft/accessibility-studio)
    if target_enabled "accessibility-studio" && [ -d "$DESKTOP_A11Y_STUDIO_ROOT/.git" ]; then
        echo "   -> Packaging RaggieSoft Accessibility Studio IDE Repository (/desktop-apps/accessibility-studio)..."
        cd "$DESKTOP_A11Y_STUDIO_ROOT"
        if [ -f "$DESKTOP_A11Y_STUDIO_ROOT/RaggieSoftAccessibilityStudio.slnx" ]; then
            local DOTNET_BIN=""
            if [ -n "${LOCALAPPDATA:-}" ] && [ -x "$(cygpath -u "$LOCALAPPDATA/Microsoft/dotnet/dotnet.exe" 2>/dev/null)" ]; then
                export PATH="$(cygpath -u "$LOCALAPPDATA/Microsoft/dotnet"):$PATH"
                DOTNET_BIN="$(cygpath -u "$LOCALAPPDATA/Microsoft/dotnet/dotnet.exe")"
            elif [ -x "$HOME/.dotnet/dotnet" ]; then
                export PATH="$HOME/.dotnet:$PATH"
                DOTNET_BIN="$HOME/.dotnet/dotnet"
            elif command -v dotnet &>/dev/null; then
                DOTNET_BIN="dotnet"
            elif [ -x "/opt/homebrew/bin/dotnet" ]; then
                DOTNET_BIN="/opt/homebrew/bin/dotnet"
            fi
            if [ -n "$DOTNET_BIN" ]; then
                # Cross-OS Parallels Guard: Purge opposite-OS `obj/` directories (`C:\` / `Y:\` vs `/Users/`)
                # across all `accessibility-studio` subprojects before running `dotnet build`!
                local A11Y_NEEDS_RESTORE=false
                local A11Y_SUB_OBJ
                for A11Y_SUB_OBJ in "$DESKTOP_A11Y_STUDIO_ROOT"/src/*/obj "$DESKTOP_A11Y_STUDIO_ROOT"/tests/*/obj; do
                    if [ -d "$A11Y_SUB_OBJ" ]; then
                        if { [ "$IS_WINDOWS_GIT_BASH" != true ] && grep -rqE '[A-Za-z]:\\' "$A11Y_SUB_OBJ" 2>/dev/null; } || \
                           { [ "$IS_WINDOWS_GIT_BASH" = true ] && grep -rq '/Users/' "$A11Y_SUB_OBJ" 2>/dev/null; }; then
                            rm -rf "$A11Y_SUB_OBJ"
                            A11Y_NEEDS_RESTORE=true
                        fi
                    fi
                done
                if [ ! -f "$DESKTOP_A11Y_STUDIO_ROOT/src/AccessibilityStudio.WinForms/obj/project.assets.json" ] || \
                   [ ! -f "$DESKTOP_A11Y_STUDIO_ROOT/src/AccessibilityStudio.Core/obj/project.assets.json" ] || \
                   [ ! -f "$DESKTOP_A11Y_STUDIO_ROOT/src/RaggieSoft.HelpViewer/obj/project.assets.json" ] || \
                   ! grep -q 'net11\.0' "$DESKTOP_A11Y_STUDIO_ROOT/src/AccessibilityStudio.Core/obj/project.assets.json" 2>/dev/null || \
                   ! grep -q 'net11\.0' "$DESKTOP_A11Y_STUDIO_ROOT/src/AccessibilityStudio.WinForms/obj/project.assets.json" 2>/dev/null; then
                    A11Y_NEEDS_RESTORE=true
                fi
                if [ "$A11Y_NEEDS_RESTORE" = true ]; then
                    DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 "$DOTNET_BIN" restore "$DESKTOP_A11Y_STUDIO_ROOT/RaggieSoftAccessibilityStudio.slnx" --disable-build-servers -p:NuGetAudit=false --verbosity quiet
                fi
                DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 "$DOTNET_BIN" build "$DESKTOP_A11Y_STUDIO_ROOT/RaggieSoftAccessibilityStudio.slnx" --no-restore --disable-build-servers -m:1 -p:NuGetAudit=false --verbosity quiet
                if [ $? -ne 0 ]; then
                    echo "🛑 JENNA: ABORTING! RaggieSoft Accessibility Studio .NET 11 build failed."
                    exit 1
                fi
            fi
        fi

        git add -A

        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ Accessibility Studio IDE repo committed and sent to GitHub."
            else
                echo "      ✓ Accessibility Studio IDE repo committed locally."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            echo "      ⚠️  Found pending Accessibility Studio IDE commits. Pushing now..."
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending Accessibility Studio IDE commits sent to GitHub."
        else
            echo "      (Accessibility Studio IDE repo is clean and up to date.)"
        fi
    fi

    # 4.15 PRIVATE RAGGIESOFT DELIVERY STUDIO REPOSITORY PUSH (`/desktop-apps/delivery-studio`)
    # Note: Legacy vendor interoperability tools remain strictly offline/private and are NEVER pushed by Jenna.
    if target_enabled "delivery-studio" && [ -d "$DESKTOP_DELIVERY_STUDIO_ROOT/.git" ]; then
        echo "   -> Packaging Private RaggieSoft Delivery Studio Repository (/desktop-apps/delivery-studio)..."
        cd "$DESKTOP_DELIVERY_STUDIO_ROOT"
        git add -A

        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ delivery-studio repo committed and sent to GitHub."
            else
                echo "      ✓ delivery-studio repo committed locally."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            echo "      ⚠️  Found pending delivery-studio commits. Pushing now..."
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending delivery-studio commits sent to GitHub."
        else
            echo "      (delivery-studio repo is clean and up to date.)"
        fi
    fi

    # 4.16 GITHUB PROFILE SPOTLIGHT REPOSITORY PUSH (`/raggiesoft-servers/raggiesoft-github-profile` -> github.com/raggiesoft/raggiesoft)
    if target_enabled "github-profile" && [ -d "$GITHUB_PROFILE_ROOT/.git" ]; then
        echo "   -> Packaging GitHub Profile Spotlight Repository (raggiesoft/raggiesoft)..."
        cd "$GITHUB_PROFILE_ROOT"
        git add -A
        if ! git diff-index --quiet HEAD -- 2>/dev/null || ! git rev-parse --verify HEAD &>/dev/null; then
            git commit -m "$COMMIT_MSG"
            if git remote get-url origin &>/dev/null; then
                git push -u $FORCE_FLAG origin main
                echo "      ✓ GitHub Profile README committed and sent to GitHub."
            else
                echo "      ✓ GitHub Profile README committed locally."
            fi
        elif git remote get-url origin &>/dev/null && ( ! git rev-parse --verify origin/main &>/dev/null || [ "$(git log origin/main..HEAD 2>/dev/null)" ] ); then
            git push -u $FORCE_FLAG origin main
            echo "      ✓ Pending GitHub Profile README commits sent to GitHub."
        else
            echo "      (GitHub Profile README repo is clean and up to date.)"
        fi
    fi

    # 5. ASSETS REPOSITORY PUSH (`raggiesoft-assets` -> GitHub) + 6. DIGITALOCEAN SPACES CDN SYNC
    if target_enabled "assets" && [ -d "$ASSETS_ROOT" ]; then
        echo "   2. Packaging the Assets Repository..."
        cd "$ASSETS_ROOT"
        
        echo "      > Building Stardust Engine Assets..."
        # Re-verify `.min.css` and `.min.js` right before staging `raggiesoft-assets`
        php -r '
            $dir = "'"$ASSETS_ROOT"'/stardust-engine-library";
            if (is_dir($dir)) {
                $css = "";
                foreach(glob("$dir/css/src/*.css") as $file) { $css .= file_get_contents($file); }
                $css = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $css);
                $css = str_replace(array("\r\n", "\r", "\n", "\t", "  ", "    ", "    "), "", $css);
                file_put_contents("$dir/css/stardust-engine.min.css", $css);
                foreach(glob("$dir/css/src/theme-*.css") as $file) {
                    $name = basename($file, ".css");
                    $tcss = file_get_contents($file);
                    $tcss = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $tcss);
                    $tcss = str_replace(array("
", "
", "
", "	", "  ", "    ", "    "), "", $tcss);
                    file_put_contents("$dir/css/" . $name . ".min.css", $tcss);
                }
                
                foreach(glob("$dir/js/src/*.js") as $file) {
                    $name = basename($file, ".js");
                    $js = file_get_contents($file);
                    $js = preg_replace("!/\*[^*]*\*+([^/][^*]*\*+)*/!", "", $js);
                    $js = preg_replace("/^[ \t]+/m", "", $js);
                    $js = preg_replace("/\n+/", "\n", $js);
                    file_put_contents("$dir/js/" . $name . ".min.js", $js);
                }
            }
        '
        
        echo "      > Indexing files (Verbose mode active)..."
        git add -v .
        
        if ! git diff-index --quiet HEAD --; then
            echo "      > Committing changes..."
            git commit -m "$COMMIT_MSG"
            echo "      > Pushing to remote..."
            git push $FORCE_FLAG --progress origin main
            echo "      ✓ Workspace synced to GitHub."
        elif [ "$(git log origin/main..HEAD 2>/dev/null)" ]; then
            echo "      ⚠️  Found pending commits. Pushing now..."
            git push $FORCE_FLAG --progress origin main
            echo "      ✓ Pending workspace changes sent to GitHub."
        else
            echo "      (Assets repo looks unchanged.)"
            if [ -n "$FORCE_FLAG" ]; then
                echo "      ⚠️  Force pushing anyway..."
                git push $FORCE_FLAG --progress origin main
            fi
        fi
        
        # 6. DIGITALOCEAN SPACES CDN SYNC (`rclone sync "$ASSETS_ROOT" do-spaces:assets.raggiesoft.com`)
        update_jenna_lock_state "COMMITTING_AND_PUSHING" "cdn_rclone_and_purge"
        echo "   3. Beaming public web assets to the CDN (Vaults & Master-WAVs excluded)..."
        run_cdn_preflight
        if [ "$CAN_SYNC_CDN" = true ]; then
            "$RCLONE_BIN" sync "$ASSETS_ROOT" do-spaces:assets.raggiesoft.com \
                --config "$RCLONE_CONF" \
                --exclude "/_workspace/**" \
                --exclude "/ai-staging/**" \
                --exclude "**/ai-staging/**" \
                --exclude "**/installaware/**" \
                --exclude "**/*msicode*/**" \
                --exclude "*.mia" \
                --exclude "*.miaf" \
                --exclude "*.miap" \
                --exclude "*.mpr" \
                --exclude "*.rul" \
                --exclude "*.ism" \
                --exclude "*.wse" \
                --exclude "*.wsi" \
                --exclude "*.aip" \
                --exclude "/.git/**" \
                --exclude "**/vault/**" \
                --exclude "**/vault-*/**" \
                --exclude "**/master-wav/**" \
                --exclude ".gitignore" \
                --exclude ".DS_Store" \
                --exclude "desktop.ini" \
                --exclude "Thumbs.db" \
                --exclude "._*" \
                --s3-acl public-read \
                "${RCLONE_PERF_FLAGS[@]}"
            if [ $? -ne 0 ]; then
                CDN_SYNC_HAD_ERROR=true
                echo "⚠️  JENNA: DigitalOcean Spaces rclone sync reported an error."
            else
                echo "👱‍♀️ JENNA: Success! All public assets are synced 1:1 on the CDN (stale files pruned), and your local vaults remain safely off DigitalOcean Spaces. Sarah will pick this up shortly."
                CF_CLI_BIN=""
                if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
                    if [ -n "$APPDATA" ] && [ -f "$(cygpath -u "$APPDATA")/npm/cf" ]; then
                        CF_CLI_BIN="$(cygpath -u "$APPDATA")/npm/cf"
                    elif command -v cf >/dev/null 2>&1; then
                        CF_CLI_BIN="$(type -P cf)"
                    fi
                else
                    if command -v cf >/dev/null 2>&1; then
                        CF_CLI_BIN="$(type -P cf)"
                    elif command -v cloudflare >/dev/null 2>&1; then
                        CF_CLI_BIN="$(type -P cloudflare)"
                    fi
                fi

                if [ -n "$CF_CLI_BIN" ]; then
                    echo "👱‍♀️ JENNA: Purging Cloudflare edge caches (assets.raggiesoft.com + primary web zones)..."
                    CF_PURGE_TMP="${TMPDIR:-/tmp}/jenna-cf-purge-$$.json"
                    printf '{"purge_everything":true}\n' > "$CF_PURGE_TMP"
                    CF_PURGE_ARG="$CF_PURGE_TMP"
                    if [[ "$OSTYPE" == "msys" || "$OSTYPE" == "cygwin" ]]; then
                        CF_PURGE_ARG="$(cygpath -w "$CF_PURGE_TMP")"
                    fi
                    for CF_ZONE_SPEC in \
                        "979ea3c457a16391f3788e6638240e61:raggiesoft.com + assets.raggiesoft.com" \
                        "6f94bbbadae52531c939a58c42500221:raggiesoftstudio.com" \
                        "f3605214b95221ff04b9ed83120a0f1b:raggiesoft.dev" \
                        "00e401676b786ca147b1194e8ed6f981:michaelpragsdale.com"; do
                        CF_ZID="${CF_ZONE_SPEC%%:*}"
                        CF_ZLABEL="${CF_ZONE_SPEC#*:}"
                        if run_with_timeout 30 "$CF_CLI_BIN" cache purge --zone "$CF_ZID" --body "@$CF_PURGE_ARG" --force --quiet >/dev/null 2>&1; then
                            echo "      ✓ Purged Cloudflare edge cache: $CF_ZLABEL"
                        else
                            echo "      ℹ️  Skipped Cloudflare purge for $CF_ZLABEL (cf auth offline or timed out)."
                        fi
                    done
                    rm -f "$CF_PURGE_TMP"
                fi
            fi
        else
            echo "👱‍♀️ JENNA: Finished! Code/narratives are committed (and pushed if GitHub was reachable); CDN sync was skipped because DigitalOcean Spaces is blocked on this WiFi."
        fi
    else
        echo "   -> (Assets & DigitalOcean Spaces sync skipped — outside active --only / --exclude scope.)"
    fi

    # Wake Sarah over SSH for immediate live server deployment & ping IndexNow search engines ONLY when web/server/asset repos were pushed!
    if [ "$CAN_PUSH_GITHUB" = true ] && (any_web_or_server_target_enabled || target_enabled "assets"); then
        trigger_remote_sarah_deploy
        submit_indexnow_pings
    fi
    finalize_jenna_exit
}

# ============================================================================
# 4. UNIFIED CLI ARGUMENT PARSER & ACTION DISPATCHER
# ============================================================================
ACTION=""
COMMIT_MSG=""
TAG_NAME=""
FORCE_FLAG=""

# Parse flags one-by-one (`shift` advances `$2 -> $1`; flags with a value like `-m "msg"` call `shift` twice!)
while [[ "$#" -gt 0 ]]; do
    case $1 in
        --push) ACTION="push" ;;
        --pull) ACTION="pull" ;;
        --audit) ACTION="audit" ;;
        --status) ACTION="status" ;;
        --indexnow) ACTION="indexnow" ;;
        --force) FORCE_FLAG="--force" ;;
        --only|--scope) ONLY_TARGETS="${ONLY_TARGETS:+$ONLY_TARGETS,}$2"; shift ;;
        --only=*|--scope=*) ONLY_TARGETS="${ONLY_TARGETS:+$ONLY_TARGETS,}${1#*=}" ;;
        --exclude|--skip) EXCLUDE_TARGETS="${EXCLUDE_TARGETS:+$EXCLUDE_TARGETS,}$2"; shift ;;
        --exclude=*|--skip=*) EXCLUDE_TARGETS="${EXCLUDE_TARGETS:+$EXCLUDE_TARGETS,}${1#*=}" ;;
        --msg|-m) COMMIT_MSG="$2"; shift ;;
        --msg-file)
            if [[ -f "$2" ]]; then
                COMMIT_MSG="$(tr -d '\r' < "$2" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
            fi
            shift
            ;;
        --tag|-t) TAG_NAME="$2"; shift ;;
        *) echo "👱‍♀️ JENNA: I don't recognize the command '$1'."; show_help; exit 1 ;;
    esac
    shift
done

init_target_scope

# `-P` = live progress readout, `--transfers=8` = 8 parallel S3 file streams at once
RCLONE_PERF_FLAGS=(-P --transfers=8 --contimeout=5s --timeout=15s --retries=1 --low-level-retries=1 "${RCLONE_TLS_FLAGS[@]}")
CONNECTION_MSG="🚀 AUTOMATIC PRE-FLIGHT MODE: 5-second GitHub & CDN connection tests active."

# Route execution to the selected mode function
case "$ACTION" in
    pull) do_pull ;;
    push) do_push ;;
    audit) run_integrity_check; if target_enabled "hub"; then run_orphan_audit; fi ;;
    status) show_jenna_status ;;
    indexnow) submit_indexnow_pings ;;
    *) show_help ;;
esac
