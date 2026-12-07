#!/usr/bin/env bash
#
# A failed fetch of the pinned GRUB theme release must not fall back to running
# whatever revision happens to be in an existing checkout as root.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

. "$here/stages/extras.sh"
. "$here/stages/deps.sh"
. "$here/packages.sh"
. "$here/distro.sh"

EVA_DIR="$tmp/Evangelion"
EVA_REF=v2.1.0
EVA_REPO_URL=https://example.invalid/Evangelion.git
mkdir -p "$EVA_DIR/.git"

note() { :; }
warn() { :; }
err() { :; }
progress_run() { return 1; }

if eva_fetch_repo; then
    echo "failed pinned-tag fetch unexpectedly accepted the existing checkout" >&2
    exit 1
fi

# Test st build dependencies for Fedora and Gentoo.
PM=dnf
fedora_deps="$(st_build_deps)"
[[ "$fedora_deps" = "gcc libX11-devel libXft-devel libXrender-devel fontconfig-devel make imlib2-devel" ]]

PM=emerge
gentoo_deps="$(st_build_deps)"
for atom in sys-devel/gcc dev-build/make x11-libs/libX11 x11-libs/libXft media-libs/fontconfig media-libs/harfbuzz media-libs/imlib2; do
    case " $gentoo_deps " in
        *" $atom "*) ;;
        *) echo "st_build_deps missing $atom for Gentoo" >&2; exit 1 ;;
    esac
done

assert_st_dep() {
    local manager="$1" package="$2" deps
    PM="$manager"
    deps="$(st_build_deps)"
    case " $deps " in
        *" $package "*) ;;
        *) echo "st_build_deps missing $package for $manager" >&2; exit 1 ;;
    esac
}
assert_st_dep pacman imlib2
assert_st_dep apt libimlib2-dev
assert_st_dep zypper imlib2-devel
assert_st_dep apk imlib2-dev
assert_st_dep xbps imlib2-devel
assert_st_dep pkg imlib2
assert_st_dep pkg_add imlib2
assert_st_dep pkgin imlib2
assert_st_dep brew imlib2

[[ " ${CORE_fedora[*]} " != *" kitty "* ]]
[[ "$(terminal_package st fedora)" = "" ]]
[[ "$(terminal_package kitty fedora)" = "kitty" ]]
[[ "$(terminal_package ghostty fedora)" = "ghostty" ]]
[[ "$(terminal_package kitty gentoo)" = "x11-terms/kitty" ]]
[[ "$(terminal_package ghostty gentoo)" = "gui-apps/ghostty" ]]

ST_OK=0
NO_DEPS=0
FULL=0
FAMILY=fedora
PM=dnf
SUDO=sudo
SHELL_CHOICE=keep
DRY_RUN=1
TERMINAL_CHOICE=kitty
dry_run_commands=()
would_do() { dry_run_commands+=("$2"); }
stage_packages
[[ " ${dry_run_commands[*]} " == *" kitty "* ]]
[[ " ${dry_run_commands[*]} " != *" ghostty "* ]]
TERMINAL_CHOICE=ghostty
dry_run_commands=()
stage_packages
[[ " ${dry_run_commands[*]} " == *" ghostty "* ]]
[[ " ${dry_run_commands[*]} " != *" kitty "* ]]

# Rustup is opt-in and its selected stage uses HTTPS-only curl options.
ST_FAIL=1
ST_SKIP=2
DRY_RUN=0
WANT_RUSTUP=0
STAGE_DETAIL=""
if stage_rustup; then
    echo "rustup unexpectedly ran when not requested" >&2
    exit 1
fi
[ "$STAGE_DETAIL" = "not requested" ]

WANT_RUSTUP=1
DRY_RUN=1
ASSUME_YES=1
RUSTUP_URL=https://sh.rustup.rs
NIBBLER_INSTALL_URL=https://raw.githubusercontent.com/rooklift/nibbler/master/files/scripts/install.sh
dry_run_command=""
would_do() { dry_run_command="$2"; }
stage_rustup
case "$dry_run_command" in
    "curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs | sh -s -- -y") ;;
    *) echo "unexpected rustup dry-run command: $dry_run_command" >&2; exit 1 ;;
esac

DRY_RUN=0
OUTSIDE_TXN_CHANGES=0
temp_registered=""
temp_register() { temp_registered="$1"; }
tty_available() { return 1; }
curl() {
    curl_arguments="$*"
    while [ "$#" -gt 0 ]; do
        if [ "$1" = "-o" ]; then
            printf '#!/bin/sh\n' > "$2"
            return
        fi
        shift
    done
    return 1
}
sh() {
    [ -s "$1" ] && [ "$2" = "-y" ]
}
stage_rustup
case "$curl_arguments" in
    *"--proto =https --tlsv1.2 -fsSL --retry 2 -o "*" -- https://sh.rustup.rs") ;;
    *) echo "unexpected rustup curl arguments: $curl_arguments" >&2; exit 1 ;;
esac
[ "$OUTSIDE_TXN_CHANGES" = "1" ]
[ "$STAGE_DETAIL" = "installed; open a new shell to use Rust" ]
rm -f -- "$temp_registered"

WANT_CHESS=0
if stage_chess; then
    echo "chess tools unexpectedly ran when not requested" >&2
    exit 1
fi
[ "$STAGE_DETAIL" = "not requested" ]

WANT_CHESS=1
DRY_RUN=1
dry_run_commands=()
would_do() { dry_run_commands+=("$2"); }
stage_chess
[[ " ${dry_run_commands[*]} " == *"cargo install chess-tui"* ]]
[[ " ${dry_run_commands[*]} " == *"$NIBBLER_INSTALL_URL"* ]]
case "$STAGE_DETAIL" in
    *"install a UCI engine separately"*) ;;
    *) echo "chess plan omitted the separate engine requirement" >&2; exit 1 ;;
esac

TERMINAL_CHOICE=st
NO_DEPS=0
PM=dnf
SUDO=sudo
ST_DIR="$tmp/Projects/suckless/st"
ST_REPO_URL=https://github.com/Triangulation5/st.git
DRY_RUN=1
dry_run_commands=()
stage_st
[[ " ${dry_run_commands[*]} " == *"gcc libX11-devel libXft-devel libXrender-devel fontconfig-devel make"* ]]
[[ " ${dry_run_commands[*]} " == *"git clone --depth 1 https://github.com/Triangulation5/st.git $ST_DIR"* ]]
[[ " ${dry_run_commands[*]} " == *"sudo make -C $ST_DIR clean install"* ]]

printf '%s\n' ok
