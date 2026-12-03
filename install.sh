#!/usr/bin/env bash
# LiquidDE installer: downloads, builds and installs the LiquidDE parts on a KDE Plasma 6 desktop.
#
#   Liquid Shell     dock, top bar and the liquidglass KWin effect   (github.com/Marakusa/liquid-dock)
#   Rounded Corners  rounded window corners (KWin effect, by Matin Lotfaliei)
#                                                    (github.com/matinlotfali/KDE-Rounded-Corners)
#   Scouter          file manager                                     (github.com/Marakusa/scouter)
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
ALL_PARTS=(dock corners scouter settings theme)

declare -A REPO=(
    [dock]=Marakusa/liquid-dock
    [corners]=matinlotfali/KDE-Rounded-Corners
    [scouter]=Marakusa/scouter
    [settings]=Marakusa/liquid-settings
    [theme]=Marakusa/liquid-glass-theme
)
declare -A NAME=(
    [dock]="Liquid Shell (dock, top bar, glass effect)"
    [corners]="KDE Rounded Corners (window corners effect)"
    [scouter]="Scouter (file manager)"
    [settings]="Liquid Settings (settings app)"
    [theme]="Liquid Glass (Plasma theme)"
)

YES=0 DEPS=1 UNINSTALL=0
ONLY="" SKIP=""
THEME_ARGS=()

usage() {
    cat <<EOF
Usage: bash install.sh [options] [-- theme options]

Downloads, builds and installs LiquidDE: Liquid Shell (dock, top bar and glass effect),
KDE Rounded Corners, Scouter, Liquid Settings and the Liquid Glass theme. Run it again to update everything.

  -y, --yes           Don't ask questions (install dependencies, start the dock at login)
      --no-deps       Don't install build dependencies with the package manager
      --only LIST     Only these parts, comma separated: ${ALL_PARTS[*]}
      --skip LIST     Everything except these parts
      --src DIR       Where to keep the sources (default: $SRC_DIR)
      --uninstall     Remove the selected parts again
  -h, --help          Show this help

Anything after -- goes to the theme's own installer, for example:
  bash install.sh -- --layout --tweaks

Examples:
  bash install.sh                     # everything
  bash install.sh --only dock,corners # rebuild the KWin effects after a KWin update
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
needs_build() { wants dock || wants corners || wants scouter || wants settings; }
srcdir() { printf '%s/%s' "$SRC_DIR" "${REPO[$1]##*/}"; }

# ---------------------------------------------------------------- checks

preflight() {
    [[ $(uname -s) == Linux ]] || die "LiquidDE runs on Linux with KDE Plasma 6."
    (( EUID != 0 )) || die "run this as your normal user, not root (it uses sudo where it needs to)."
    have git || die "git is missing. Install it with your package manager and run this again."
    have sudo || die "sudo is missing; it's needed to install the apps into /usr."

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

# Arch / CachyOS / EndeavourOS / Manjaro: package names.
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
    wants settings && pk+=(kcoreaddons ki18n kconfig kconfigwidgets kcolorscheme kiconthemes
                           kwindowsystem kdbusaddons kservice kio solid networkmanager-qt bluez-qt
                           pulseaudio-qt libkscreen)
    printf '%s\n' "${pk[@]}" | sort -u
}

# Fedora / openSUSE: the CMake packages each project looks for, as cmake(...) provides,
# so the same list works on both.
cmake_pkgs() {
    local pk=(ECM Qt6Core Qt6Gui Qt6GuiPrivate Qt6Widgets Qt6Svg Qt6DBus Qt6Concurrent
              Qt6ShaderTools Qt6Qml Qt6Quick Qt6QuickControls2)
    wants dock && pk+=(KF6Config KF6CoreAddons KF6WindowSystem KF6KIO KF6Service KWin
                       PlasmaActivitiesStats LayerShellQt Plasma LibNotificationManager)
    wants corners && pk+=(Qt6CorePrivate KF6ConfigWidgets KF6I18n KF6KCMUtils KWin KWinDBusInterface)
    wants scouter && pk+=(KF6CoreAddons KF6I18n KF6KIO KF6XmlGui KF6Parts KF6ConfigWidgets
                          KF6ColorScheme KF6IconThemes KF6Bookmarks KF6Solid KF6WindowSystem
                          KF6ItemViews KF6WidgetsAddons KF6DBusAddons KF6FileMetaData KF6Baloo
                          KF6BalooWidgets KF6Completion KF6JobWidgets KF6Service)
    wants settings && pk+=(KF6CoreAddons KF6I18n KF6Config KF6ConfigWidgets KF6ColorScheme
                           KF6IconThemes KF6WindowSystem KF6DBusAddons KF6Service KF6KIO KF6Solid
                           KF6NetworkManagerQt KF6BluezQt KF6PulseAudioQt KF6Screen)
    printf '%s\n' "${pk[@]}" | sort -u
}

install_deps() {
    needs_build || return 0
    step "Build dependencies"
    if (( ! DEPS )); then
        info "Skipped (--no-deps). CMake will name anything that's missing."
        return 0
    fi

    local -a pkgs missing extra
    if have pacman; then
        mapfile -t pkgs < <(pacman_pkgs)
        mapfile -t missing < <(pacman -T "${pkgs[@]}" || true)
        if (( ${#missing[@]} == 0 )); then ok "All installed"; return 0; fi
        info "Missing: ${missing[*]}"
        ask "Install them with pacman?" y || { warn "Not installing; the build may fail."; return 0; }
        local confirm=(); (( YES )) && confirm=(--noconfirm)
        with_tty sudo pacman -S --needed "${confirm[@]}" "${missing[@]}"

    elif have dnf; then
        mapfile -t pkgs < <(cmake_pkgs | sed 's/.*/cmake(&)/')
        extra=(git gcc-c++ cmake ninja-build qt6-qtbase-private-devel
               'pkgconfig(wayland-server)' 'pkgconfig(epoxy)' 'pkgconfig(vulkan)'
               'pkgconfig(xcb)' 'pkgconfig(libdrm)')
        info "Installing the development packages with dnf (it skips what's already there)."
        ask "Continue?" y || { warn "Not installing; the build may fail."; return 0; }
        local opts=()
        (( YES )) && opts+=(-y)
        dnf --version 2>/dev/null | grep -q dnf5 && opts+=(--skip-unavailable)
        with_tty sudo dnf install "${opts[@]}" "${extra[@]}" "${pkgs[@]}" \
            || warn "dnf couldn't install everything; carrying on, CMake will say what's missing."

    elif have zypper; then
        mapfile -t pkgs < <(cmake_pkgs | sed 's/.*/cmake(&)/')
        extra=(git gcc-c++ cmake ninja qt6-gui-private-devel
               'pkgconfig(wayland-server)' 'pkgconfig(epoxy)' 'pkgconfig(vulkan)'
               'pkgconfig(xcb)' 'pkgconfig(libdrm)')
        info "Installing the development packages with zypper (it skips what's already there)."
        ask "Continue?" y || { warn "Not installing; the build may fail."; return 0; }
        local opts=(); (( YES )) && opts=(--non-interactive)
        with_tty sudo zypper "${opts[@]}" install "${extra[@]}" "${pkgs[@]}" \
            || warn "zypper couldn't install everything; carrying on, CMake will say what's missing."

    else
        warn "No supported package manager found (pacman, dnf or zypper)."
        info "Install a C++ compiler, git, cmake, ninja and the development files for these"
        info "CMake packages, then run this again with --no-deps:"
        cmake_pkgs | paste -sd' ' | fold -s -w 88 | sed 's/^/      /'
        ask "Try building anyway?" n || exit 1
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

# ---------------------------------------------------------------- main

# Everything runs from main, called on the last line: when the script is piped into bash,
# bash has then read all of it before any command starts.
main() {
printf '%sLiquidDE%s %s- Liquid Glass, without the ass%s\n' "$B" "$R" "$DIM" "$R"

if (( UNINSTALL )); then
    for p in "${PARTS[@]}"; do uninstall_part "$p"; done
    printf '\nDone. The sources are still in %s; delete that folder if you like.\n' "$SRC_DIR"
    exit 0
fi

step "Checking the system"
preflight
info "Installing: $(for p in "${PARTS[@]}"; do printf '%s; ' "${NAME[$p]}"; done | sed 's/; $//')"
info "Sources go to $SRC_DIR"
ask "Go ahead?" y || exit 0

install_deps

for p in "${PARTS[@]}"; do
    step "${NAME[$p]}"
    case "$p" in
        dock) install_dock ;;
        corners) install_corners ;;
        scouter|settings) install_app "$p" ;;
        theme) install_theme ;;
    esac
done

step "Done"
if wants dock; then
    cat <<EOF
    ${B}Top bar:${R} if the theme didn't set up your panels, restart Plasma with
        systemctl --user restart plasma-plasmashell
    then right-click the desktop → Add Panel → Liquid Shell Top Bar, and remove your old top panel.

EOF
fi
if wants dock || wants corners; then
    cat <<EOF
    ${B}After every KWin update${R} rebuild the KWin effects; KWin won't load ones built for
    another version (no glass on the dock, square window corners):
        $RERUN --only dock,corners

EOF
fi
wants scouter && info "Scouter is in your app menu (or run: scouter)."
wants settings && info "Liquid Settings is in your app menu (or run: liquid-settings)."
info "Log out and back in once so everything picks up the new look."
info "To update later, run this again: ${RERUN% -s --}"
}

main
