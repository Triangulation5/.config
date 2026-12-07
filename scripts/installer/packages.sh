# shellcheck shell=bash
# packages.sh: package names per distro family. Declares data; does nothing
# when sourced. Names differ per family because they genuinely differ
# (libnotify vs libnotify-bin, python3-dbus vs python-dbus). Selected at
# run time through the CORE_${FAMILY} / FULL_${FAMILY} namerefs in
# stages/deps.sh, so a new family is one new pair of arrays here.
#
# These are plain arrays read through namerefs, which shellcheck cannot follow.
# shellcheck disable=SC2034

# Core packages: what the session and the shell actually call out to, plus the
# terminal tools (tmux, w3m, fastfetch) and media/app tools (mpd, mpv, flatpak).
# Hyprland tools and D-Bus/Polkit utilities are included only for Linux families
# that run this shell; names vary (for example Debian splits dbus-bin and
# polkitd, while Alpine/OpenRC needs the elogind and OpenRC packages).
# shellcheck disable=SC2034 # selected through the CORE_${FAMILY} nameref
CORE_fedora=(hyprland-git quickshell hyprsunset grim jq curl python3
    brightnessctl ddcutil cava playerctl cliphist wl-clipboard libnotify slurp
    NetworkManager neovim bluez upower polkit dbus-tools glib2
    wireplumber xdg-utils ffmpeg ImageMagick python3-dbus xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_arch=(hyprland hyprsunset grim jq curl python brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify slurp networkmanager neovim bluez upower
    wireplumber xdg-utils ffmpeg imagemagick python-dbus polkit dbus glib2 xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_debian=(hyprland hyprsunset grim jq curl python3 brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify-bin slurp network-manager neovim bluez upower
    wireplumber xdg-utils ffmpeg imagemagick python3-dbus polkitd dbus-bin libglib2.0-bin
    xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_suse=(hyprland hyprsunset grim jq curl python3 brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify-tools slurp NetworkManager neovim bluez upower
    wireplumber xdg-utils ffmpeg ImageMagick python3-dbus-python polkit dbus-1 dbus-1-tools
    glib2-tools xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_gentoo=(gui-wm/hyprland gui-apps/quickshell gui-apps/hyprsunset
    gui-apps/grim app-misc/jq
    net-misc/curl dev-lang/python app-misc/brightnessctl app-misc/ddcutil
    media-sound/cava media-sound/playerctl app-misc/cliphist
    gui-apps/wl-clipboard x11-libs/libnotify gui-apps/slurp
    net-misc/networkmanager app-editors/neovim net-wireless/bluez sys-power/upower
    sys-apps/dbus sys-auth/polkit dev-util/glib-utils sys-auth/elogind media-video/wireplumber
    x11-misc/xdg-utils media-video/ffmpeg
    media-gfx/imagemagick dev-python/dbus-python gui-libs/xdg-desktop-portal
    gui-libs/xdg-desktop-portal-gtk gui-apps/xdg-desktop-portal-hyprland
    app-misc/tmux www-client/w3m app-misc/fastfetch sys-apps/flatpak
    media-sound/mpd media-sound/mpc media-video/mpv)
# shellcheck disable=SC2034
CORE_alpine=(hyprland hyprsunset grim jq curl python3 brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify slurp networkmanager neovim bluez upower
    wireplumber xdg-utils ffmpeg imagemagick py3-dbus polkit-elogind polkit-openrc
    dbus dbus-openrc glib
    xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_void=(hyprsunset grim jq curl python3 brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify slurp NetworkManager neovim bluez upower
    wireplumber xdg-utils ffmpeg ImageMagick python3-dbus quickshell polkit-elogind dbus glib
    xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_artix=(hyprland hyprsunset grim jq curl python brightnessctl ddcutil cava playerctl
    cliphist wl-clipboard libnotify slurp networkmanager neovim bluez upower
    wireplumber xdg-utils ffmpeg imagemagick python-dbus polkit dbus glib2 xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# Nothing to guess from. The generic names are listed so the report is concrete
# and the user can map them to whatever their package manager calls them.
# shellcheck disable=SC2034
CORE_unknown=(hyprland quickshell jq curl python3 brightnessctl ddcutil cava
    playerctl cliphist wl-clipboard libnotify slurp networkmanager neovim bluez upower
    wireplumber xdg-utils ffmpeg imagemagick xdg-desktop-portal
    xdg-desktop-portal-gtk xdg-desktop-portal-hyprland
    tmux w3m fastfetch flatpak mpd mpc mpv)
# shellcheck disable=SC2034
CORE_freebsd=("${CORE_unknown[@]}")
# shellcheck disable=SC2034
CORE_openbsd=("${CORE_unknown[@]}")
# shellcheck disable=SC2034
CORE_netbsd=("${CORE_unknown[@]}")
# shellcheck disable=SC2034
CORE_dragonfly=("${CORE_unknown[@]}")
# shellcheck disable=SC2034
CORE_darwin=("${CORE_unknown[@]}")

# --full: the daily apps on top of the core (mpd is core now), plus yazi's helpers so the file
# manager previews instead of erroring on every file type.
# shellcheck disable=SC2034
FULL_fedora=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler-utils 7zip
    fd-find ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_arch=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler p7zip fd
    ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_debian=(nautilus firefox-esr yazi ncmpcpp btop ffmpegthumbnailer poppler-utils
    p7zip-full fd-find ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_suse=(nautilus MozillaFirefox yazi ncmpcpp btop ffmpegthumbnailer poppler-tools
    p7zip fd ripgrep fzf zoxide bat chafa)
# yazi is GURU's; the rest are ::gentoo. poppler's `utils` USE flag (on by
# default) is what provides pdftoppm for yazi's PDF previews.
# Two deliberate choices on Gentoo:
#   app-arch/7zip     app-arch/p7zip was last-rited and removed (2026-08-15); 7zip
#                     is its replacement and provides the 7zz yazi looks for.
#   www-client/firefox-bin
#                     the source build compiles Rust and LLVM for hours and wants
#                     many GB of RAM; the binary package is the dependable choice.
# shellcheck disable=SC2034
FULL_gentoo=(gnome-base/nautilus www-client/firefox-bin app-misc/yazi
    media-sound/ncmpcpp sys-process/btop media-video/ffmpegthumbnailer
    app-text/poppler app-arch/7zip sys-apps/fd sys-apps/ripgrep
    app-shells/fzf app-shells/zoxide sys-apps/bat media-gfx/chafa)
# Alpine does not package p7zip; the upstream 7zip package provides both 7z
# and 7zz, which is what yazi looks for.
# shellcheck disable=SC2034
FULL_alpine=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler-utils 7zip fd
    ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_void=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler-utils p7zip
    fd ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_artix=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler p7zip fd
    ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_unknown=(nautilus firefox yazi ncmpcpp btop ffmpegthumbnailer poppler p7zip fd
    ripgrep fzf zoxide bat chafa)
# shellcheck disable=SC2034
FULL_freebsd=("${FULL_unknown[@]}")
# shellcheck disable=SC2034
FULL_openbsd=("${FULL_unknown[@]}")
# shellcheck disable=SC2034
FULL_netbsd=("${FULL_unknown[@]}")
# shellcheck disable=SC2034
FULL_dragonfly=("${FULL_unknown[@]}")
# shellcheck disable=SC2034
FULL_darwin=("${FULL_unknown[@]}")


# COPR projects enabled before the package step (Fedora only; dnf copr enable).
#   lionheartp/Hyprland     hyprland-git, which provides hyprctl, plus the hypr* libraries
#   errornointernet/quickshell   quickshell, which Fedora does not ship
# hyprland-git conflicts with the plain hyprland package: if that is installed
# from another repo, dnf refuses and the package is reported as skipped.
COPR_fedora=(lionheartp/Hyprland errornointernet/quickshell)
# yazi is not in Fedora's repos; its own docs point at this COPR (maintained by
# Peter Li). Only enabled with --full, the one list that installs yazi.
COPR_fedora_full=(lihaohong/yazi)

# The package that carries hyprctl. hyprctl is not packaged on its own anywhere:
# it ships inside the compositor package. Void has none (see report_missing).
declare -A HYPRLAND_PKG=(
    [fedora]=hyprland-git [arch]=hyprland [artix]=hyprland [debian]=hyprland [suse]=hyprland
    [alpine]=hyprland [gentoo]=gui-wm/hyprland
)

# The package for a shell the user picked (--shell bash|zsh). The name is the
# same on every family except Gentoo, which wants the category.
shell_package() {
    case "$FAMILY:$1" in
        gentoo:bash) printf '%s' "app-shells/bash" ;;
        gentoo:zsh)  printf '%s' "app-shells/zsh" ;;
        *)           printf '%s' "$1" ;;
    esac
}

terminal_package() {
    case "$1:$2" in
        st:*)       ;;
        kitty:gentoo) printf '%s' "x11-terms/kitty" ;;
        ghostty:gentoo) printf '%s' "gui-apps/ghostty" ;;
        kitty:*|ghostty:*) printf '%s' "$1" ;;
    esac
}
