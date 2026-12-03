#!/usr/bin/env bash
# LiquidDE installer: downloads, builds and installs the LiquidDE parts on a KDE Plasma 6 desktop.
#
#   Liquid Shell     dock, top bar and the liquidglass KWin effect   (github.com/Marakusa/liquid-dock)
#   Rounded Corners  rounded window corners (KWin effect, by Matin Lotfaliei)
#                                                    (github.com/matinlotfali/KDE-Rounded-Corners)
#   Scouter          file manager                                     (github.com/Marakusa/scouter)
#   TideDrop         end-to-end encrypted shared clipboard and file sending between your
#                    devices, through your own server               (github.com/Marakusa/tidedrop)
#   Liquid Settings  settings app                                     (github.com/Marakusa/liquid-settings)
#   Liquid Glass     global theme: colours, Kvantum, icons, wallpaper (github.com/Marakusa/liquid-glass-theme)
#
# Run it as your normal user; it asks for sudo only to install packages and the built apps.
# Run with --help for the options.
set -euo pipefail

GITHUB="https://github.com"
SRC_DIR="${LIQUIDDE_SRC:-${XDG_DATA_HOME:-$HOME/.local/share}/liquidde/src}"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
SCRIPT_URL="https://marakusa.github.io/lde/install.sh"

# How to run this script again: from the file, or with curl when it was piped into bash.
if [[ -f ${BASH_SOURCE[0]:-} ]]; then RERUN="bash ${BASH_SOURCE[0]}"; else RERUN="curl -fsSL $SCRIPT_URL | bash -s --"; fi

# Install order matters: the theme's panel layout uses the top bar from Liquid Shell, and its
# KWin tweaks configure Rounded Corners, if they're there.
ALL_PARTS=(dock corners scouter tidedrop settings theme)

declare -A REPO=(
    [dock]=Marakusa/liquid-dock
    [corners]=matinlotfali/KDE-Rounded-Corners
    [scouter]=Marakusa/scouter
    [tidedrop]=Marakusa/tidedrop
    [settings]=Marakusa/liquid-settings
    [theme]=Marakusa/liquid-glass-theme
)
declare -A NAME=(
    [dock]="Liquid Shell (dock, top bar, glass effect)"
    [corners]="KDE Rounded Corners (window corners effect)"
    [scouter]="Scouter (file manager)"
    [tidedrop]="TideDrop (shared clipboard)"
    [settings]="Liquid Settings (settings app)"
    [theme]="Liquid Glass (Plasma theme)"
)

YES=0 DEPS=1 UNINSTALL=0 AUTO_REBUILD=1
ONLY="" SKIP=""
THEME_ARGS=()

usage() {
    cat <<EOF
Usage: bash install.sh [options] [-- theme options]

Downloads, builds and installs LiquidDE: Liquid Shell (dock, top bar and glass effect),
KDE Rounded Corners, Scouter, TideDrop (shared clipboard), Liquid Settings and the Liquid Glass
theme. Run it again to update everything.

  -y, --yes           Don't ask questions (install dependencies, start the dock at login)
      --no-deps       Don't install build dependencies with the package manager
      --no-auto-rebuild
                      Don't rebuild the KWin effects automatically after KWin/Qt updates
      --only LIST     Only these parts, comma separated: ${ALL_PARTS[*]}
      --skip LIST     Everything except these parts
      --src DIR       Where to keep the sources (default: $SRC_DIR)
      --uninstall     Remove the selected parts again
  -h, --help          Show this help

Anything after -- goes to the theme's own installer, for example:
  bash install.sh -- --layout --tweaks

Examples:
  bash install.sh                     # everything
  bash install.sh --only dock,corners # rebuild the KWin effects by hand
  bash install.sh --skip theme        # the apps, but keep your current theme
EOF
}

# ---------------------------------------------------------------- output helpers

if [[ -t 1 ]]; then
    B=$'\e[1m' DIM=$'\e[2m' RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m' R=$'\e[0m'
else
    B="" DIM="" RED="" GRN="" YEL="" BLU="" R=""
fi
step() { printf '\n%s==>%s %s%s%s\n' "$BLU" "$R" "$B" "$*" "$R"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '    %s✓%s %s\n' "$GRN" "$R" "$*"; }
warn() { printf '    %s!%s %s\n' "$YEL" "$R" "$*" >&2; }
die()  { printf '%serror:%s %s\n' "$RED" "$R" "$*" >&2; exit 1; }

# ask "Question?" [y|n]: the second argument is the default answer (and the answer with --yes).
# Reads from the terminal, so it also works when the script is piped into bash.
ask() {
    local def="${2:-y}" hint reply
    [[ $def == y ]] && hint="[Y/n]" || hint="[y/N]"
    if (( YES )) || ! { : </dev/tty; } 2>/dev/null; then
        [[ $def == y ]]
        return
    fi
    read -r -p "    $1 $hint " reply </dev/tty || reply=""
    reply="${reply:-$def}"
    [[ ${reply,,} == y* ]]
}

have() { command -v "$1" >/dev/null 2>&1; }

# Runs a command that may prompt with the terminal as its input, so a prompt never reads the
# script itself when it's piped into bash (curl ... | bash).
with_tty() {
    if { : </dev/tty; } 2>/dev/null; then "$@" </dev/tty; else "$@" </dev/null; fi
}

# ---------------------------------------------------------------- options

while (( $# )); do
    case "$1" in
        -y|--yes) YES=1 ;;
        --no-deps) DEPS=0 ;;
        --no-auto-rebuild) AUTO_REBUILD=0 ;;
        --only) ONLY="${2:?--only needs a list}"; shift ;;
        --only=*) ONLY="${1#*=}" ;;
        --skip) SKIP="${2:?--skip needs a list}"; shift ;;
        --skip=*) SKIP="${1#*=}" ;;
        --src) SRC_DIR="${2:?--src needs a directory}"; shift ;;
        --src=*) SRC_DIR="${1#*=}" ;;
        --uninstall) UNINSTALL=1 ;;
        -h|--help) usage; exit 0 ;;
        --) shift; THEME_ARGS=("$@"); break ;;
        *) usage >&2; echo >&2; die "unknown option: $1" ;;
    esac
    shift
done

PARTS=()
for p in "${ALL_PARTS[@]}"; do
    if [[ -n $ONLY && ",$ONLY," != *",$p,"* ]]; then continue; fi
    if [[ ",$SKIP," == *",$p,"* ]]; then continue; fi
    PARTS+=("$p")
done
for p in ${ONLY//,/ } ${SKIP//,/ }; do
    [[ -n ${REPO[$p]:-} ]] || die "unknown part '$p' (choose from: ${ALL_PARTS[*]})"
done
(( ${#PARTS[@]} )) || die "nothing to do: --only/--skip left no parts"

wants() { [[ " ${PARTS[*]} " == *" $1 "* ]]; }
needs_build() { wants dock || wants corners || wants scouter || wants tidedrop || wants settings; }
srcdir() { printf '%s/%s' "$SRC_DIR" "${REPO[$1]##*/}"; }

# ---------------------------------------------------------------- checks

preflight() {
    [[ $(uname -s) == Linux ]] || die "LiquidDE runs on Linux with KDE Plasma 6."
    (( EUID != 0 )) || die "run this as your normal user, not root (it uses sudo where it needs to)."
    have git || die "git is missing. Install it with your package manager and run this again."
    have sudo || die "sudo is missing; it's needed to install the apps into /usr."
    have pacman || die "for now LiquidDE's installer supports Arch-based distributions only (Arch, CachyOS, EndeavourOS, Manjaro)."

    if have plasmashell; then
        local ver major
        ver="$(plasmashell --version 2>/dev/null | awk '{print $2}')"
        major="${ver%%.*}"
        if [[ $major =~ ^[0-9]+$ ]] && (( major < 6 )); then
            die "found Plasma $ver; LiquidDE needs Plasma 6."
        fi
        ok "KDE Plasma ${ver:-6}"
    else
        warn "plasmashell not found. LiquidDE is made for KDE Plasma 6."
        ask "Continue anyway?" n || exit 1
    fi

    if { wants dock || wants corners; } && [[ ${XDG_SESSION_TYPE:-} != wayland ]]; then
        warn "This isn't a Wayland session (XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-unset})."
        warn "The dock, its glass effect and the rounded corners are built for Plasma (Wayland); pick it at the login screen."
    fi
}

# ---------------------------------------------------------------- dependencies

# Build dependencies of the selected parts (Arch package names).
pacman_pkgs() {
    local pk=(base-devel git cmake ninja extra-cmake-modules
              qt6-base qt6-declarative qt6-svg qt6-shadertools qt6-tools)
    wants dock && pk+=(kwin wayland wayland-protocols plasma-wayland-protocols libepoxy
                       vulkan-headers vulkan-icd-loader kconfig kcoreaddons kwindowsystem kio
                       kservice plasma-activities-stats layer-shell-qt libplasma plasma-workspace)
    wants corners && pk+=(kwin kconfigwidgets ki18n kcmutils libepoxy libxcb libdrm wayland
                          vulkan-headers)
    wants scouter && pk+=(ki18n kxmlgui kparts kconfigwidgets kcolorscheme kiconthemes kbookmarks
                          solid kitemviews kwidgetsaddons kdbusaddons kfilemetadata baloo
                          baloo-widgets kcompletion kjobwidgets kio kservice)
    wants tidedrop && pk+=(libsodium qtkeychain-qt6 qt6-websockets kcoreaddons kconfig ki18n
                           kguiaddons knotifications kstatusnotifieritem prison)
    wants settings && pk+=(kcoreaddons ki18n kconfig kconfigwidgets kcolorscheme kiconthemes
                           kwindowsystem kdbusaddons kservice kio solid networkmanager-qt bluez-qt
                           pulseaudio-qt libkscreen)
    printf '%s\n' "${pk[@]}" | sort -u
}

install_deps() {
    needs_build || return 0
    step "Build dependencies"
    if (( ! DEPS )); then
        info "Skipped (--no-deps). CMake will name anything that's missing."
        return 0
    fi

    local -a pkgs missing
    mapfile -t pkgs < <(pacman_pkgs)
    mapfile -t missing < <(pacman -T "${pkgs[@]}" || true)
    if (( ${#missing[@]} == 0 )); then ok "All installed"; return 0; fi
    info "Missing: ${missing[*]}"
    ask "Install them with pacman?" y || { warn "Not installing; the build may fail."; return 0; }
    local confirm=(); (( YES )) && confirm=(--noconfirm)
    with_tty sudo pacman -S --needed "${confirm[@]}" "${missing[@]}"
}

# The theme installs the WhiteSur GTK theme, icons and cursors and Apple's SF fonts
# (apple-sf-fonts) from the AUR with yay. yay is in the CachyOS, EndeavourOS and Manjaro
# repositories; on plain Arch it's built from the AUR (yay-bin).
install_yay() {
    wants theme || return 0
    step "AUR helper (yay)"
    if have yay; then ok "yay is installed"; return 0; fi
    if (( ! DEPS )); then
        warn "Skipped (--no-deps). Without yay the theme builds WhiteSur from git and skips the SF fonts."
        return 0
    fi
    info "The theme installs WhiteSur and Apple's SF fonts from the AUR with yay."
    if ! ask "Install yay?" y; then
        warn "Without yay the theme builds WhiteSur from git and skips the SF fonts."
        return 0
    fi

    local confirm=(); (( YES )) && confirm=(--noconfirm)
    if pacman -Si yay >/dev/null 2>&1; then
        with_tty sudo pacman -S --needed "${confirm[@]}" yay
    else
        info "yay isn't in your repositories; building yay-bin from the AUR"
        with_tty sudo pacman -S --needed "${confirm[@]}" base-devel git
        local tmp; tmp="$(mktemp -d)"
        if git clone --quiet --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"; then
            (cd "$tmp/yay-bin" && with_tty makepkg -si "${confirm[@]}") || true
        fi
        rm -rf -- "$tmp"
    fi
    if have yay; then
        ok "yay is installed"
    else
        warn "Couldn't install yay. The theme builds WhiteSur from git and skips the SF fonts."
    fi
}

# ---------------------------------------------------------------- sources

fetch() {
    local part="$1" dir; dir="$(srcdir "$1")"
    mkdir -p "$SRC_DIR"
    if [[ -d $dir/.git ]]; then
        info "Updating $dir"
        git -C "$dir" pull --ff-only --quiet \
            || warn "couldn't update ${REPO[$part]} (local changes?); building what's there."
    else
        info "Cloning $GITHUB/${REPO[$part]}"
        git clone --quiet "$GITHUB/${REPO[$part]}.git" "$dir"
    fi
}

build_and_install() {
    local dir; dir="$(srcdir "$1")"
    info "Building (this takes a few minutes)"
    cmake -S "$dir" -B "$dir/build" -G Ninja \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DBUILD_TESTING=OFF \
        >"$dir/build.log" 2>&1 || { tail -n 30 "$dir/build.log" >&2; die "configuring ${REPO[$1]} failed (full log: $dir/build.log)"; }
    cmake --build "$dir/build" >>"$dir/build.log" 2>&1 \
        || { tail -n 30 "$dir/build.log" >&2; die "building ${REPO[$1]} failed (full log: $dir/build.log)"; }
    info "Installing into /usr (sudo)"
    sudo cmake --install "$dir/build" >>"$dir/build.log" 2>&1 \
        || { tail -n 30 "$dir/build.log" >&2; die "installing ${REPO[$1]} failed (full log: $dir/build.log)"; }
}

kwin_effect() { # kwin_effect load|unload EFFECT_ID
    have dbus-send || return 1
    dbus-send --session --print-reply --dest=org.kde.KWin /Effects \
        "org.kde.kwin.Effects.${1}Effect" "string:$2" >/dev/null 2>&1 || return 1
    dbus-send --session --dest=org.kde.KWin /KWin org.kde.KWin.reconfigure >/dev/null 2>&1 || true
}

# ---------------------------------------------------------------- parts

install_dock() {
    fetch dock
    build_and_install dock

    if kwin_effect load liquidglass; then
        ok "Loaded the liquidglass effect into KWin"
    else
        warn "Couldn't load the effect into the running KWin; it loads at your next login."
    fi

    if pgrep -x liquid-dock >/dev/null; then
        info "The dock is already running; log out and back in to get the new version."
    elif [[ -n ${WAYLAND_DISPLAY:-} ]]; then
        (setsid liquid-dock </dev/null >/dev/null 2>&1 &) && ok "Started the dock"
    fi

    local autostart="$CONFIG/autostart/org.kde.liquiddock.desktop"
    if [[ -f $autostart ]]; then
        ok "The dock starts at login"
    elif ask "Start the dock at login?" y; then
        mkdir -p "$CONFIG/autostart"
        if cp /usr/share/applications/org.kde.liquiddock.desktop "$autostart" 2>/dev/null; then
            ok "The dock starts at login"
        else
            warn "Couldn't find org.kde.liquiddock.desktop in /usr/share/applications to add to autostart."
        fi
    fi
}

install_app() { fetch "$1"; build_and_install "$1"; ok "Installed"; }

# TideDrop: the tidedropd daemon (clipboard sync, tray icon, file sending) and the "Send to
# TideDrop" entry in Dolphin's and Scouter's context menus. It starts at login from
# /etc/xdg/autostart; the top bar and Liquid Settings start it through D-Bus too.
install_tidedrop() {
    fetch tidedrop
    build_and_install tidedrop

    # Restart a running daemon so it's the new version.
    if pgrep -x tidedropd >/dev/null; then
        pkill -x tidedropd || true
        for _ in {1..30}; do pgrep -x tidedropd >/dev/null || break; sleep 0.1; done
    fi
    if [[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]]; then
        (setsid tidedropd </dev/null >/dev/null 2>&1 &) && ok "Started TideDrop"
    fi
    info "TideDrop needs a TideDrop server (yours, or one you've been invited to):"
    info "see $GITHUB/${REPO[tidedrop]}#server. Set it up in Liquid Settings → TideDrop."
}

install_corners() {
    fetch corners
    build_and_install corners
    # Enabled by default once installed; this turns it on in the running KWin too.
    if kwin_effect load kwin4_effect_shapecorners; then
        ok "Loaded the Rounded Corners effect into KWin"
    else
        warn "Couldn't load Rounded Corners into the running KWin; it loads at your next login."
    fi
    info "Settings: System Settings → Window Management → Desktop Effects → Rounded Corners."
}

install_theme() {
    fetch theme
    local args=("${THEME_ARGS[@]}")
    (( YES )) && args=(-y "${args[@]}")
    # The dock's autostart is handled above, so the theme installer doesn't need --dock.
    with_tty bash "$(srcdir theme)/install.sh" "${args[@]}"
}

uninstall_cmake() {
    local dir; dir="$(srcdir "$1")"
    if [[ -f $dir/build/install_manifest.txt ]]; then
        sudo xargs -d '\n' rm -f -- <"$dir/build/install_manifest.txt"
        sudo rm -f "$dir/build/install_manifest.txt"
        ok "Removed the installed files"
    else
        warn "No install manifest in $dir/build, so nothing to remove (was it installed with this script?)"
    fi
}

uninstall_part() {
    step "Removing ${NAME[$1]}"
    case "$1" in
        dock)
            rm -f "$CONFIG/autostart/org.kde.liquiddock.desktop"
            pkill -x liquid-dock 2>/dev/null || true
            kwin_effect unload liquidglass || true
            uninstall_cmake dock
            info "Remove the Liquid Shell Top Bar panel yourself if you added it (right-click it → Remove Panel)."
            ;;
        corners)
            kwin_effect unload kwin4_effect_shapecorners || true
            uninstall_cmake corners
            ;;
        scouter|settings) uninstall_cmake "$1" ;;
        tidedrop)
            pkill -x tidedropd 2>/dev/null || true
            uninstall_cmake tidedrop
            info "This device is still in your TideDrop group. To leave it, run TideDrop again and choose"
            info "Leave, or remove this device from another one. Its keys are in KWallet (folder TideDrop)."
            ;;
        theme)
            if [[ -f "$(srcdir theme)/install.sh" ]]; then
                with_tty bash "$(srcdir theme)/install.sh" --uninstall
                info "Your earlier settings were backed up in $CONFIG/liquid-glass-backup/."
            else
                warn "Theme sources not found in $SRC_DIR; nothing to remove."
            fi
            ;;
    esac
}

# ---------------------------------------------------------------- automatic effect rebuilds

# KWin only loads effects built against its exact version, and the effects use Qt's private API,
# so a KWin or Qt update leaves the dock without glass and windows with square corners until the
# effects are rebuilt. This installs a small root helper that rebuilds them when KWin or Qt
# changed, run by a pacman hook right after such an update and by a systemd service at boot,
# before the login screen (catches updates installed some other way, or a failed rebuild).

REBUILD_BIN=/usr/local/bin/liquidde-rebuild-effects
REBUILD_CONF=/etc/liquidde/effects.conf
REBUILD_UNIT=/etc/systemd/system/liquidde-effects.service
REBUILD_HOOK=/etc/pacman.d/hooks/90-liquidde-effects.hook
REBUILD_STAMP=/var/lib/liquidde/effects.stamp
EFFECT_PARTS=(dock corners)

# sudo_write MODE FILE: writes stdin to FILE as root.
sudo_write() {
    sudo mkdir -p "$(dirname "$2")"
    sudo tee "$2" >/dev/null
    sudo chmod "$1" "$2"
}

rebuild_helper() {
    cat <<'EOF'
#!/usr/bin/env bash
# liquidde-rebuild-effects: rebuilds LiquidDE's KWin effects when KWin or Qt changed.
# Installed by LiquidDE's install.sh; run by a pacman hook after KWin/Qt updates and by
# liquidde-effects.service at boot. The sources are built as their owner and installed as root.
#
#   liquidde-rebuild-effects                 rebuild if KWin or Qt changed since the last build
#   liquidde-rebuild-effects --force         rebuild now
#   liquidde-rebuild-effects --mark-current  record the current versions as built
set -uo pipefail

CONF=/etc/liquidde/effects.conf
STAMP=/var/lib/liquidde/effects.stamp

mode="${1:-check}"
case "$mode" in check|--force|--mark-current) ;; *) echo "usage: $0 [--force|--mark-current]" >&2; exit 2 ;; esac
(( EUID == 0 )) || { echo "run it as root: sudo $0 $*" >&2; exit 1; }
[[ -r $CONF ]] || { echo "$CONF is missing; nothing to rebuild."; exit 0; }
OWNER="" DIRS=()
# shellcheck source=/dev/null
source "$CONF"

# The version a CMake package was installed with, from its <Name>ConfigVersion*.cmake file.
cmake_version() {
    local f
    for f in /usr/lib*/cmake/"$1"/"$1"ConfigVersion*.cmake /usr/lib/*/cmake/"$1"/"$1"ConfigVersion*.cmake; do
        [[ -f $f ]] || continue
        grep -ho 'set(PACKAGE_VERSION "[^"]*")' "$f" | head -n 1 | cut -d'"' -f2
        return
    done
}
current="kwin=$(cmake_version KWin) qt=$(cmake_version Qt6Core)"

if [[ $mode == --mark-current ]]; then
    mkdir -p "${STAMP%/*}" && echo "$current" >"$STAMP"
    exit 0
fi
if [[ $mode == check && -f $STAMP && $(<"$STAMP") == "$current" ]]; then
    echo "LiquidDE effects are up to date ($current)."
    exit 0
fi

exec 9>/run/liquidde-effects.lock
flock 9

home="$(getent passwd "$OWNER" | cut -d: -f6)"
as_owner() { runuser -u "$OWNER" -- env HOME="$home" "$@"; }
build() {
    as_owner cmake -S "$1" -B "$1/build" >>"$1/build.log" 2>&1 &&
        as_owner cmake --build "$1/build" >>"$1/build.log" 2>&1
}

echo "Rebuilding LiquidDE's KWin effects for $current"
failed=0
for dir in "${DIRS[@]}"; do
    [[ -d $dir/build ]] || continue
    name="${dir##*/}"
    as_owner sh -c ': >"$1"' sh "$dir/build.log"
    if ! build "$dir"; then
        # A new KWin sometimes needs a newer effect; try the latest source once.
        echo "  $name: build failed, updating the source and trying again"
        if ! { as_owner git -C "$dir" pull --ff-only --quiet >>"$dir/build.log" 2>&1 && build "$dir"; }; then
            echo "  $name: failed; see $dir/build.log"
            tail -n 15 "$dir/build.log" | sed 's/^/    /'
            failed=1
            continue
        fi
    fi
    if cmake --install "$dir/build" >>"$dir/build.log" 2>&1; then
        echo "  $name: rebuilt"
    else
        echo "  $name: installing failed; see $dir/build.log"
        failed=1
    fi
done

(( failed )) && exit 1
mkdir -p "${STAMP%/*}" && echo "$current" >"$STAMP"
echo "Done. The effects load the next time KWin starts (log out and back in)."
EOF
}

rebuild_service() {
    cat <<EOF
[Unit]
Description=Rebuild LiquidDE's KWin effects after a KWin or Qt update
# Before the login screen, so the effects are ready at login. Only builds when KWin or Qt
# changed since the last build; otherwise it's done in a moment.
Before=display-manager.service
After=local-fs.target

[Service]
Type=oneshot
ExecStart=$REBUILD_BIN
TimeoutStartSec=20min

[Install]
WantedBy=multi-user.target
EOF
}

rebuild_hook() {
    cat <<EOF
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = kwin
Target = qt6-base

[Action]
Description = Rebuilding LiquidDE's KWin effects for the new KWin/Qt...
When = PostTransaction
Exec = $REBUILD_BIN
EOF
}

# The effect sources that are installed (their build has an install manifest).
installed_effect_dirs() {
    local p dir
    for p in "${EFFECT_PARTS[@]}"; do
        dir="$(srcdir "$p")"
        [[ -f $dir/build/install_manifest.txt ]] && printf '%s\n' "$dir"
    done
    return 0
}

# Sets up, updates or removes the automatic rebuilds to match the effects that are installed.
sync_auto_rebuild() {
    local -a dirs
    mapfile -t dirs < <(installed_effect_dirs)

    if (( ${#dirs[@]} == 0 )); then
        [[ -e $REBUILD_CONF || -e $REBUILD_BIN ]] || return 0
        if have systemctl; then sudo systemctl disable --quiet liquidde-effects.service 2>/dev/null || true; fi
        sudo rm -f "$REBUILD_BIN" "$REBUILD_CONF" "$REBUILD_UNIT" "$REBUILD_HOOK" "$REBUILD_STAMP"
        sudo rmdir "${REBUILD_CONF%/*}" "${REBUILD_STAMP%/*}" 2>/dev/null || true
        have systemctl && sudo systemctl daemon-reload
        ok "Removed the automatic effect rebuilds"
        return 0
    fi

    if [[ ! -e $REBUILD_CONF ]]; then
        (( AUTO_REBUILD )) || { info "Automatic rebuilds are off (--no-auto-rebuild)."; return 0; }
        info "KWin only loads effects built for its exact version, so a KWin or Qt update"
        info "turns the glass and rounded corners off until they're rebuilt."
        ask "Rebuild them automatically after KWin and Qt updates?" y || {
            info "OK. After a KWin update, run: $RERUN --only dock,corners"
            return 0
        }
    fi

    {
        echo "# Written by LiquidDE's install.sh; read by $REBUILD_BIN."
        printf 'OWNER=%q\n' "$(id -un)"
        printf 'DIRS=('; printf ' %q' "${dirs[@]}"; printf ' )\n'
    } | sudo_write 644 "$REBUILD_CONF"
    rebuild_helper | sudo_write 755 "$REBUILD_BIN"
    sudo "$REBUILD_BIN" --mark-current   # what's installed now was just built

    if have systemctl; then
        rebuild_service | sudo_write 644 "$REBUILD_UNIT"
        sudo systemctl daemon-reload
        sudo systemctl enable --quiet liquidde-effects.service
        ok "Effects are checked at boot and rebuilt if KWin or Qt changed"
    else
        warn "No systemd, so no check at boot; run 'sudo $REBUILD_BIN' after KWin updates."
    fi
    if have pacman; then
        rebuild_hook | sudo_write 644 "$REBUILD_HOOK"
        ok "Effects are rebuilt right after pacman updates KWin or Qt"
    fi
}

# ---------------------------------------------------------------- main

# Everything runs from main, called on the last line: when the script is piped into bash,
# bash has then read all of it before any command starts.
main() {
printf '%sLiquidDE%s %s- Liquid Glass, without the ass%s\n' "$B" "$R" "$DIM" "$R"

if (( UNINSTALL )); then
    for p in "${PARTS[@]}"; do uninstall_part "$p"; done
    if wants dock || wants corners; then step "Automatic effect rebuilds"; sync_auto_rebuild; fi
    printf '\nDone. The sources are still in %s; delete that folder if you like.\n' "$SRC_DIR"
    exit 0
fi

step "Checking the system"
preflight
info "Installing: $(for p in "${PARTS[@]}"; do printf '%s; ' "${NAME[$p]}"; done | sed 's/; $//')"
info "Sources go to $SRC_DIR"
ask "Go ahead?" y || exit 0

install_deps
install_yay

for p in "${PARTS[@]}"; do
    step "${NAME[$p]}"
    case "$p" in
        dock) install_dock ;;
        corners) install_corners ;;
        scouter|settings) install_app "$p" ;;
        tidedrop) install_tidedrop ;;
        theme) install_theme ;;
    esac
done

if wants dock || wants corners; then
    step "Automatic effect rebuilds"
    sync_auto_rebuild
fi

step "Done"
if wants dock; then
    cat <<EOF
    ${B}Top bar:${R} if the theme didn't set up your panels, restart Plasma with
        systemctl --user restart plasma-plasmashell
    then right-click the desktop → Add Panel → Liquid Shell Top Bar, and remove your old top panel.

EOF
fi
if { wants dock || wants corners; } && [[ -e $REBUILD_CONF ]]; then
    info "The KWin effects rebuild themselves after KWin and Qt updates. To rebuild them by hand:"
    info "    sudo $REBUILD_BIN --force"
    echo
fi
wants scouter && info "Scouter is in your app menu (or run: scouter)."
wants tidedrop && info "TideDrop: set it up in Liquid Settings → TideDrop, or from its icon in the top bar."
wants settings && info "Liquid Settings is in your app menu (or run: liquid-settings)."
info "Log out and back in once so everything picks up the new look."
info "To update later, run this again: ${RERUN% -s --}"
}

main
