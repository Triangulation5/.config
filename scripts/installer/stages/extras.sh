# shellcheck shell=bash
# stages/extras.sh: optional third-party tools. Outside the config transaction:
# these are other projects' installers, and this installer cannot undo what
# they do. They run after the commit, so a failure here never rolls back the
# dotfiles.

# rishot is installed by running its own installer:
#
#     curl -fsSL <RISHOT_URL> | sh
#
# That is what this stage runs, with one difference: the script is downloaded
# to a file first and run from there. Piping curl into sh starts executing
# while the download is still arriving, so a dropped connection can run a
# truncated script. A file that downloaded completely either runs whole or
# not at all, and a failed download is reported as a failed download.
stage_rishot() {
    local tmp bytes sum="" rc=0

    if [ "$WANT_RISHOT" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi
    if [ "$DRY_RUN" = "1" ]; then
        would_do run "curl -fsSL $RISHOT_URL | sh"
        return "$ST_OK"
    fi
    if ! command -v curl >/dev/null 2>&1; then
        err "curl is needed to fetch the rishot installer"
        return "$ST_FAIL"
    fi

    tmp="$(mktemp)" || { err "could not create a temporary file"; return "$ST_FAIL"; }
    temp_register "$tmp"

    note "downloading $RISHOT_URL"
    if ! curl -fsSL --retry 2 -o "$tmp" -- "$RISHOT_URL"; then
        err "could not download the rishot installer"
        return "$ST_FAIL"
    fi
    bytes="$(wc -c < "$tmp" | tr -d ' ')"
    if [ "${bytes:-0}" -eq 0 ]; then
        err "the rishot installer downloaded empty"
        return "$ST_FAIL"
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        sum="$(sha256sum "$tmp" | cut -c1-16)"
    fi
    dim "$bytes bytes${sum:+, sha256 $sum...}; running it with sh"

    OUTSIDE_TXN_CHANGES=1
    # Its stdin is the terminal when there is one, so any question it asks
    # reaches you; otherwise it gets none rather than ours.
    if tty_available; then
        sh "$tmp" < /dev/tty || rc=$?
    else
        sh "$tmp" < /dev/null || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        err "the rishot installer exited with status $rc"
        return "$ST_FAIL"
    fi

    if command -v rishot >/dev/null 2>&1; then
        STAGE_DETAIL="installed"
        return "$ST_OK"
    fi
    warn "its installer finished, but rishot is not on PATH yet"
    note "open a new shell, or look for where that installer put it."
    STAGE_DETAIL="installed, not on PATH yet"
    return "$ST_WARN"
}

# Flatpak apps from Flathub: Sioyek (on by default) and RetroArch (opt-in).
# Per-user installs (--user) on purpose: no root, nothing touches the system, and
# each comes out with one command. flatpak itself is a core package, so this
# stage only needs it on PATH. The Flathub remote is added once, for both.
#
# WANT_SIOYEK is 1 (asked for), 0 (declined) or auto (nobody asked, so the
# default applies). With auto and no flatpak the stage skips quietly: a default
# should not turn a --no-deps run into a [ Failed ] and an exit status of 3.
#
# Sioyek's Flathub build is granted ~/.config/sioyek and Documents only, so the
# deployed sioyek config is picked up as it is; PDFs elsewhere need an override
# (printed at the end).
stage_flatpaks() {
    local id remote_done=0
    local -a apps=() installed=() failed=()

    case "$WANT_SIOYEK" in 1|auto) apps+=("$SIOYEK_ID") ;; esac
    if [ "$WANT_RETROARCH" = "1" ]; then apps+=("$RETROARCH_ID"); fi
    if [ "${#apps[@]}" -eq 0 ]; then
        STAGE_DETAIL="none requested"
        return "$ST_SKIP"
    fi

    if [ "$DRY_RUN" = "1" ]; then
        would_do run "flatpak remote-add --user --if-not-exists flathub $FLATHUB_URL"
        for id in "${apps[@]}"; do
            would_do run "flatpak install --user -y --noninteractive flathub $id"
        done
        STAGE_DETAIL="${apps[*]}"
        return "$ST_OK"
    fi

    if ! command -v flatpak >/dev/null 2>&1; then
        if [ "${#apps[@]}" -eq 1 ] && [ "$WANT_SIOYEK" = "auto" ]; then
            STAGE_DETAIL="flatpak is not installed, so Sioyek was skipped"
            return "$ST_SKIP"
        fi
        err "flatpak is not installed. It is in the core package list; check the package step,"
        err "or install it and re-run with --with-sioyek / --with-retroarch."
        return "$ST_FAIL"
    fi

    for id in "${apps[@]}"; do
        if flatpak info "$id" >/dev/null 2>&1; then
            installed+=("$id")
            dim "already installed: $id"
            continue
        fi
        OUTSIDE_TXN_CHANGES=1
        if [ "$remote_done" = "0" ]; then
            note "adding the Flathub remote (for your user only)"
            if ! flatpak remote-add --user --if-not-exists flathub "$FLATHUB_URL" < /dev/null; then
                err "could not add the Flathub remote (network?)"
                return "$ST_FAIL"
            fi
            remote_done=1
        fi
        note "installing $id from Flathub"
        if progress_run "Installing $id from Flathub" \
               flatpak install --user -y --noninteractive flathub "$id"; then
            installed+=("$id")
        else
            err "flatpak could not install $id"
            failed+=("$id")
        fi
    done

    if [ "${#failed[@]}" -eq 0 ]; then
        STAGE_DETAIL="${installed[*]}"
        return "$ST_OK"
    fi
    if [ "${#installed[@]}" -eq 0 ]; then
        STAGE_DETAIL="failed: ${failed[*]}"
        return "$ST_FAIL"
    fi
    STAGE_DETAIL="installed ${installed[*]}; failed ${failed[*]}"
    return "$ST_WARN"
}

# ---- Evangelion GRUB theme -----------------------------------------------------
#
# This changes the bootloader, so it is the most careful stage in the installer:
#
#   * It only runs where GRUB 2 is actually in use. The themes are GRUB-only.
#   * It runs a third party's script as root, so it is pinned to a release tag
#     (EVA_REF), not whatever is on the default branch today, and it says which
#     commit it is running.
#   * Upstream's install.sh is interactive (it asks for a theme and a profile).
#     The profile was already chosen in the plan, so it is run with --no-apply,
#     which installs the `eva` command and the theme catalog without applying
#     anything, and the theme is then applied directly with `eva set`. You are
#     asked once, not twice.
#   * /etc/default/grub is copied into the run's backup directory first. The
#     config transaction does not cover the bootloader; `sudo eva uninstall`
#     (upstream's own undo) does.

# GRUB 2 present: its directory, and the tool that regenerates its config.
grub_present() {
    { [ -d /boot/grub ] || [ -d /boot/grub2 ]; } || return 1
    command -v grub-mkconfig >/dev/null 2>&1 || command -v grub2-mkconfig >/dev/null 2>&1
}

# Get EVA_DIR to the pinned tag: clone it, or move an existing clone onto it.
eva_fetch_repo() {
    if [ ! -e "$EVA_DIR" ]; then
        mkdir -p -- "$(dirname -- "$EVA_DIR")" || return 1
        note "cloning $EVA_REPO_URL ($EVA_REF) into $EVA_DIR"
        # No git credential prompt: it would be hidden behind the spinner.
        progress_run "Cloning Evangelion $EVA_REF" \
            env GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --branch "$EVA_REF" \
                -- "$EVA_REPO_URL" "$EVA_DIR"
        return
    fi
    if [ -d "$EVA_DIR/.git" ]; then
        note "checking out pinned Evangelion release $EVA_REF"
        if progress_run "Fetching Evangelion $EVA_REF" \
               env GIT_TERMINAL_PROMPT=0 git -C "$EVA_DIR" fetch --quiet --depth 1 origin \
                   "refs/tags/$EVA_REF:refs/tags/$EVA_REF" \
           && git -C "$EVA_DIR" checkout --quiet --detach "$EVA_REF"; then
               if [ -z "$(git -C "$EVA_DIR" status --porcelain)" ]; then
                   return 0
               fi
               err "$EVA_DIR has local changes; refusing to run an unverified installer as root"
               return 1
        fi
        err "could not check out pinned release $EVA_REF in $EVA_DIR; refusing to run its installer as root"
        return 1
    fi
    err "$EVA_DIR exists and is not a git checkout; move it away or remove it"
    return 1
}

stage_grub_theme() {
    local rev="" bk="$BACKUP_DIR/grub" rc=0

    if [ "$WANT_GRUB_THEME" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi
    if ! grub_present; then
        warn "GRUB 2 was not found (no /boot/grub or /boot/grub2, or no grub-mkconfig)."
        note "The Evangelion themes are GRUB 2 only, so nothing was changed."
        STAGE_DETAIL="GRUB not detected"
        return "$ST_WARN"
    fi

    if [ "$DRY_RUN" = "1" ]; then
        would_do run "git clone --depth 1 --branch $EVA_REF $EVA_REPO_URL $EVA_DIR"
        would_do run "cp /etc/default/grub $bk/default-grub"
        would_do run "cd $EVA_DIR && $SUDO ./install.sh --no-apply"
        would_do run "$SUDO eva set seele $GRUB_PROFILE"
        STAGE_DETAIL="SEELE $GRUB_PROFILE, $EVA_REF"
        return "$ST_OK"
    fi

    if ! command -v git >/dev/null 2>&1; then
        err "git is needed to fetch the Evangelion GRUB theme"
        return "$ST_FAIL"
    fi
    priv_check || return "$ST_FAIL"

    # A copy of the one file the theme installer edits, before anything runs.
    if ! mkdir -p -- "$bk"; then
        err "could not create $bk; not touching the bootloader"
        return "$ST_FAIL"
    fi
    if [ -f /etc/default/grub ] && ! cp -p -- /etc/default/grub "$bk/default-grub"; then
        err "could not save /etc/default/grub to $bk; not touching the bootloader"
        return "$ST_FAIL"
    fi
    note "saved /etc/default/grub to $bk"

    eva_fetch_repo || return "$ST_FAIL"
    if [ ! -f "$EVA_DIR/install.sh" ]; then
        err "$EVA_DIR/install.sh not found; is that the Evangelion repository?"
        return "$ST_FAIL"
    fi
    rev="$(git -C "$EVA_DIR" describe --tags --always 2>/dev/null || true)"

    OUTSIDE_TXN_CHANGES=1
    note "running Evangelion ${rev:-$EVA_REF} as root (this edits your GRUB configuration)"
    # Its stdin is the terminal when there is one, so a sudo password prompt or
    # a question from the installer can be answered; otherwise it gets none.
    if tty_available; then
        ( cd -- "$EVA_DIR" && priv_run ./install.sh --no-apply < /dev/tty ) || rc=$?
    else
        ( cd -- "$EVA_DIR" && priv_run ./install.sh --no-apply < /dev/null ) || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        err "the Evangelion installer exited with status $rc"
        note "Nothing was applied. /etc/default/grub is saved in $bk"
        return "$ST_FAIL"
    fi

    note "applying SEELE ($GRUB_PROFILE)"
    if tty_available; then
        priv_run eva set seele "$GRUB_PROFILE" < /dev/tty || rc=$?
    else
        priv_run eva set seele "$GRUB_PROFILE" < /dev/null || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        err "could not apply the SEELE theme (status $rc)"
        note "Try it by hand: $SUDO eva set seele $GRUB_PROFILE      (list: eva list)"
        note "Undo anything it changed with: $SUDO eva uninstall"
        return "$ST_FAIL"
    fi

    STAGE_DETAIL="SEELE $GRUB_PROFILE, ${rev:-$EVA_REF}"
    return "$ST_OK"
}

# Helper to locate staged installer scripts across various execution layouts
find_installer_stage_script() {
    local name="$1" d
    for d in \
        "${INSTALLER_DIR:-}/stages" \
        "$(dirname "${BASH_SOURCE[0]}")" \
        "${SRC_DIR:-}/scripts/installer/stages" \
        "${SRC_DIR:-}/installer/stages" \
        "${XDG_CONFIG_HOME:-$HOME/.config}/scripts/installer/stages"; do
        if [ -n "$d" ] && [ -f "$d/$name" ]; then
            printf '%s' "$d/$name"
            return 0
        fi
    done
    return 1
}

# ---- Pi agent harness -----------------------------------------------------------
stage_pi_harness() {
    local script rc=0
    if [ "$WANT_PI_HARNESS" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi

    if [ "$DRY_RUN" = "1" ]; then
        would_do run "stages/harness.sh install"
        STAGE_DETAIL="dry run"
        return "$ST_OK"
    fi

    if ! script="$(find_installer_stage_script "harness.sh")"; then
        err "could not find stages/harness.sh"
        return "$ST_FAIL"
    fi

    OUTSIDE_TXN_CHANGES=1
    note "running Pi agent harness installer ($script)"
    if tty_available; then
        bash "$script" install < /dev/tty || rc=$?
    else
        bash "$script" install < /dev/null || rc=$?
    fi

    if [ "$rc" -ne 0 ]; then
        err "the Pi agent harness installer exited with status $rc"
        return "$ST_FAIL"
    fi

    STAGE_DETAIL="installed"
    return "$ST_OK"
}

# ---- Ollama setup & model selector ---------------------------------------------
stage_ollama() {
    local script rc=0
    if [ "$WANT_OLLAMA" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi

    if [ "$DRY_RUN" = "1" ]; then
        would_do run "stages/ollama.sh --dry-run"
        STAGE_DETAIL="dry run"
        return "$ST_OK"
    fi

    if ! script="$(find_installer_stage_script "ollama.sh")"; then
        err "could not find stages/ollama.sh"
        return "$ST_FAIL"
    fi

    OUTSIDE_TXN_CHANGES=1
    note "running Ollama setup script ($script)"
    local -a args=()
    if [ "$ASSUME_YES" = "1" ]; then
        args+=("--yes")
    fi

    if tty_available; then
        bash "$script" "${args[@]}" < /dev/tty || rc=$?
    else
        bash "$script" "${args[@]}" < /dev/null || rc=$?
    fi

    if [ "$rc" -ne 0 ]; then
        err "the Ollama setup script exited with status $rc"
        return "$ST_FAIL"
    fi

    STAGE_DETAIL="completed"
    return "$ST_OK"
}

# ---- Rust toolchain ------------------------------------------------------------
# Download the official installer completely before executing it, so a failed
# transfer cannot run a truncated script. Rustup installs into the user's home.
stage_rustup() {
    local tmp rc=0

    if [ "$WANT_RUSTUP" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi
    if [ "$DRY_RUN" = "1" ]; then
        if [ "$ASSUME_YES" = "1" ]; then
            would_do run "curl --proto '=https' --tlsv1.2 -fsSL $RUSTUP_URL | sh -s -- -y"
        else
            would_do run "curl --proto '=https' --tlsv1.2 -fsSL $RUSTUP_URL | sh"
        fi
        STAGE_DETAIL="Rust toolchain"
        return "$ST_OK"
    fi
    if ! command -v curl >/dev/null 2>&1; then
        err "curl is needed to fetch the rustup installer"
        return "$ST_FAIL"
    fi

    tmp="$(mktemp)" || { err "could not create a temporary file"; return "$ST_FAIL"; }
    temp_register "$tmp"

    note "downloading the rustup installer from $RUSTUP_URL"
    if ! curl --proto '=https' --tlsv1.2 -fsSL --retry 2 -o "$tmp" -- "$RUSTUP_URL"; then
        err "could not download the rustup installer"
        return "$ST_FAIL"
    fi
    if [ ! -s "$tmp" ]; then
        err "the rustup installer downloaded empty"
        return "$ST_FAIL"
    fi

    OUTSIDE_TXN_CHANGES=1
    note "running the rustup installer for your user"
    local -a args=()
    if [ "$ASSUME_YES" = "1" ]; then
        args+=("-y")
    fi
    if tty_available; then
        sh "$tmp" "${args[@]}" < /dev/tty || rc=$?
    else
        sh "$tmp" "${args[@]}" < /dev/null || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        err "the rustup installer exited with status $rc"
        return "$ST_FAIL"
    fi

    if [ -d "${HOME:-}/.cargo/bin" ]; then
        PATH="${HOME}/.cargo/bin:$PATH"
        export PATH
    fi
    STAGE_DETAIL="installed; open a new shell to use Rust"
    return "$ST_OK"
}

# ---- chess tools ---------------------------------------------------------------
# chess-tui is installed from crates.io; Nibbler uses its documented Linux
# installer. Both are opt-in, and neither installs a chess engine.
stage_chess() {
    local tmp rc=0 saved_rustup wrapper="" doas_path

    if [ "$WANT_CHESS" != "1" ]; then
        STAGE_DETAIL="not requested"
        return "$ST_SKIP"
    fi
    if [ "$DRY_RUN" = "1" ]; then
        if ! command -v cargo >/dev/null 2>&1 && [ ! -x "${HOME:-}/.cargo/bin/cargo" ]; then
            would_do run "curl --proto '=https' --tlsv1.2 -fsSL $RUSTUP_URL | sh"
        fi
        would_do run "cargo install chess-tui"
        would_do run "curl --proto '=https' --tlsv1.2 -fsSL $NIBBLER_INSTALL_URL | bash"
        STAGE_DETAIL="chess-tui and Nibbler; install a UCI engine separately"
        return "$ST_OK"
    fi
    if [ "$(uname -s 2>/dev/null)" != "Linux" ]; then
        err "the Nibbler installer is Linux-only"
        return "$ST_FAIL"
    fi
    case "$(uname -m 2>/dev/null)" in
        x86_64|amd64) ;;
        *) err "Nibbler's prebuilt Linux installer supports x86_64 only"; return "$ST_FAIL" ;;
    esac
    if ! command -v curl >/dev/null 2>&1; then
        err "curl is needed to fetch the chess tools"
        return "$ST_FAIL"
    fi
    if ! command -v unzip >/dev/null 2>&1; then
        err "unzip is needed by the Nibbler installer; install it and re-run with --with-chess"
        return "$ST_FAIL"
    fi
    if [ "$(id -u 2>/dev/null || echo 1)" -ne 0 ] \
        && ! command -v sudo >/dev/null 2>&1 \
        && ! command -v doas >/dev/null 2>&1; then
        err "Nibbler's installer needs root privilege; install sudo or doas and re-run with --with-chess"
        return "$ST_FAIL"
    fi

    if [ -x "${HOME:-}/.cargo/bin/cargo" ]; then
        PATH="${HOME}/.cargo/bin:$PATH"
        export PATH
    fi
    if ! command -v cargo >/dev/null 2>&1; then
        saved_rustup="$WANT_RUSTUP"
        WANT_RUSTUP=1
        stage_rustup || rc=$?
        WANT_RUSTUP="$saved_rustup"
        if [ "$rc" -ne 0 ]; then
            err "Rust setup is required to install chess-tui"
            return "$ST_FAIL"
        fi
    fi

    OUTSIDE_TXN_CHANGES=1
    if ! progress_run "Installing chess-tui" cargo install chess-tui; then
        err "cargo could not install chess-tui"
        return "$ST_FAIL"
    fi

    tmp="$(mktemp)" || { err "could not create a temporary file"; return "$ST_FAIL"; }
    temp_register "$tmp"
    note "downloading Nibbler's Linux installer from $NIBBLER_INSTALL_URL"
    if ! curl --proto '=https' --tlsv1.2 -fsSL --retry 2 -o "$tmp" -- "$NIBBLER_INSTALL_URL"; then
        err "could not download the Nibbler installer"
        return "$ST_FAIL"
    fi
    if [ ! -s "$tmp" ]; then
        err "the Nibbler installer downloaded empty"
        return "$ST_FAIL"
    fi

    if [ "$(id -u 2>/dev/null || echo 1)" -eq 0 ]; then
        wrapper="$(mktemp -d)" || { err "could not create a sudo compatibility wrapper"; return "$ST_FAIL"; }
        temp_register "$wrapper"
        printf '#!/bin/sh\nexec "$@"\n' > "$wrapper/sudo" || return "$ST_FAIL"
        chmod +x "$wrapper/sudo" || return "$ST_FAIL"
    elif ! command -v sudo >/dev/null 2>&1; then
        wrapper="$(mktemp -d)" || { err "could not create a sudo compatibility wrapper"; return "$ST_FAIL"; }
        temp_register "$wrapper"
        printf '#!/bin/sh\nexec doas "$@"\n' > "$wrapper/sudo" || return "$ST_FAIL"
        chmod +x "$wrapper/sudo" || return "$ST_FAIL"
    fi

    note "running Nibbler's installer (it installs under /opt and creates system launcher entries)"
    if [ "$ASSUME_YES" = "1" ] && [ -d /opt/nibbler ]; then
        printf 'y\n' | PATH="${wrapper:+$wrapper:}$PATH" bash "$tmp" || rc=$?
    elif tty_available; then
        PATH="${wrapper:+$wrapper:}$PATH" bash "$tmp" < /dev/tty || rc=$?
    else
        PATH="${wrapper:+$wrapper:}$PATH" bash "$tmp" < /dev/null || rc=$?
    fi
    if [ "$rc" -ne 0 ]; then
        err "the Nibbler installer exited with status $rc"
        return "$ST_FAIL"
    fi

    note "Install a UCI chess engine separately. Stockfish is one option: https://stockfishchess.org/"
    note "You can also use another compatible engine, such as Leela Chess Zero."
    STAGE_DETAIL="chess-tui and Nibbler installed; chess engine is separate"
    return "$ST_OK"
}

# ---- custom Simple Terminal (st) ----------------------------------------------
# Cloned to ST_DIR and installed system-wide with make; the install target needs root.
st_build_deps() {
    case "$PM" in
        emerge) echo "sys-devel/gcc dev-build/make x11-libs/libX11 x11-libs/libXft media-libs/fontconfig media-libs/harfbuzz media-libs/freetype media-libs/imlib2 sys-libs/ncurses" ;;
        dnf)    echo "gcc libX11-devel libXft-devel libXrender-devel fontconfig-devel make imlib2-devel" ;;
        pacman) echo "base-devel gcc make libx11 libxft fontconfig harfbuzz freetype2 ncurses imlib2" ;;
        apt)    echo "build-essential gcc make pkg-config libx11-dev libxft-dev libfontconfig1-dev libharfbuzz-dev libfreetype-dev ncurses-bin libimlib2-dev" ;;
        zypper) echo "gcc make pkg-config libX11-devel libXft-devel fontconfig-devel harfbuzz-devel freetype2-devel ncurses-utils imlib2-devel" ;;
        apk)    echo "build-base gcc make pkgconf libx11-dev libxft-dev fontconfig-dev harfbuzz-dev freetype-dev ncurses imlib2-dev" ;;
        xbps)   echo "base-devel gcc make pkg-config libX11-devel libXft-devel fontconfig-devel harfbuzz-devel freetype-devel ncurses imlib2-devel" ;;
        pkg)    echo "gcc gmake pkgconf libX11 libXft fontconfig harfbuzz ncurses imlib2" ;;
        pkg_add) echo "gcc gmake pkgconf libX11 libXft fontconfig harfbuzz imlib2" ;;
        pkgin)  echo "gcc gmake pkg-config libX11 libXft fontconfig harfbuzz ncurses imlib2" ;;
        brew)   echo "gcc make pkg-config fontconfig harfbuzz imlib2" ;;
        *)      echo "" ;;
    esac
}

stage_st() {
    local deps

    if [ "$TERMINAL_CHOICE" != "st" ]; then
        STAGE_DETAIL="$TERMINAL_CHOICE selected"
        return "$ST_SKIP"
    fi

    deps="$(st_build_deps)"
    if [ "$NO_DEPS" != "1" ] && [ -n "$deps" ] && [ -n "$PM" ]; then
        if [ "$PM" = "emerge" ]; then
            local -a atoms=() resolved_atoms=()
            local atom
            read -r -a atoms <<< "$deps"
            for atom in "${atoms[@]}"; do
                if [ "$atom" = "dev-build/make" ]; then
                    if gentoo_installed "dev-build/make" || gentoo_installed "sys-devel/make"; then
                        continue
                    elif ! gentoo_atom_available "dev-build/make" && gentoo_atom_available "sys-devel/make"; then
                        resolved_atoms+=("sys-devel/make")
                        continue
                    fi
                fi
                resolved_atoms+=("$atom")
            done
            if [ "$DRY_RUN" = "1" ]; then
                would_do run "$SUDO emerge --ask=n ${resolved_atoms[*]}"
            else
                install_packages_gentoo "${resolved_atoms[@]}" \
                    || warn "could not install every st build dependency; the build may fail"
            fi
        else
            # shellcheck disable=SC2086
            if [ "$DRY_RUN" = "1" ]; then
                would_do run "$(pm_plan $deps)"
            else
                pm_install_quiet "Installing st build dependencies" $deps \
                    || warn "could not install every st build dependency; the build may fail"
            fi
        fi
    fi

    if [ "$DRY_RUN" != "1" ] && [ "$PM" = "dnf" ] && ! command -v gcc >/dev/null 2>&1; then
        err "gcc is required to build st but is not installed"
        return "$ST_FAIL"
    fi

    if [ "$DRY_RUN" = "1" ]; then
        would_do run "git clone --depth 1 $ST_REPO_URL $ST_DIR"
        would_do run "$SUDO make -C $ST_DIR clean install"
        STAGE_DETAIL="dry run (deps + build)"
        return "$ST_OK"
    fi

    if ! command -v git >/dev/null 2>&1; then
        err "git is needed to fetch st"
        return "$ST_FAIL"
    fi

    if [ ! -e "$ST_DIR" ]; then
        mkdir -p -- "$(dirname -- "$ST_DIR")" || return "$ST_FAIL"
        progress_run "Cloning st" \
            env GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 -- "$ST_REPO_URL" "$ST_DIR" \
            || { err "could not clone $ST_REPO_URL"; return "$ST_FAIL"; }
    elif [ -d "$ST_DIR/.git" ]; then
        progress_run "Updating st" env GIT_TERMINAL_PROMPT=0 git -C "$ST_DIR" pull --quiet --ff-only \
            || warn "could not update $ST_DIR; building it as it is"
    else
        err "$ST_DIR exists and is not a git checkout; move it away or remove it"
        return "$ST_FAIL"
    fi

    OUTSIDE_TXN_CHANGES=1
    priv_run make -C "$ST_DIR" clean install \
        || { err "make clean install failed for st"; return "$ST_FAIL"; }
    STAGE_DETAIL="installed to /usr/local/bin/st"
    return "$ST_OK"
}
