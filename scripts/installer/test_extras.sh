#!/usr/bin/env bash
#
# A failed fetch of the pinned GRUB theme release must not fall back to running
# whatever revision happens to be in an existing checkout as root.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT

. "$here/stages/extras.sh"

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

# Test st build dependencies for Fedora and Gentoo
PM=dnf
fedora_deps="$(st_build_deps)"
for dep in gcc make libX11-devel libXft-devel fontconfig-devel harfbuzz-devel; do
    case " $fedora_deps " in
        *" $dep "*) ;;
        *) echo "st_build_deps missing $dep for Fedora" >&2; exit 1 ;;
    esac
done

PM=emerge
gentoo_deps="$(st_build_deps)"
for atom in sys-devel/gcc dev-build/make x11-libs/libX11 x11-libs/libXft media-libs/fontconfig media-libs/harfbuzz; do
    case " $gentoo_deps " in
        *" $atom "*) ;;
        *) echo "st_build_deps missing $atom for Gentoo" >&2; exit 1 ;;
    esac
done

# Rustup is opt-in and its selected stage uses HTTPS-only curl options.
ST_OK=0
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

printf '%s\n' ok
