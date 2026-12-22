#!/usr/bin/env bash
set -euo pipefail

# Directories to search for tmux sessions.
DIRS=(
    "$HOME"
    "$HOME/Projects"
    "$HOME/Documents"
    "$HOME/Downloads"
)

expand_env_vars() {
    local input=$1
    local result=""
    local var_name

    while [[ "$input" =~ ^([^$]*)(\$\{([A-Za-z_][A-Za-z0-9_]*)\}|\$([A-Za-z_][A-Za-z0-9_]*))(.*)$ ]]; do
        result+="${BASH_REMATCH[1]}"
        var_name="${BASH_REMATCH[3]:-${BASH_REMATCH[4]}}"
        if [[ -v "$var_name" ]]; then
            result+="${!var_name}"
        else
            result+="${BASH_REMATCH[2]}"
        fi
        input="${BASH_REMATCH[5]}"
    done

    printf '%s%s\n' "$result" "$input"
}

show_help() {
    cat <<'EOF'
Usage: ts [OPTIONS] [DIRECTORY]

With no options or directory, choose a directory interactively. Enter a path
to start or switch to its tmux session.

Options:
  -s, --sessions       Choose a running tmux session. Enter switches to it,
                       Ctrl-R renames it, and Ctrl-K kills it after confirmation.
  -c, --create         Create DIRECTORY, including missing parent directories,
                       then start or switch to its tmux session. With no
                       DIRECTORY, choose or type a path; Ctrl-O uses that path.
  -h, --help           Show this help and exit.

In the regular directory picker, Ctrl-O uses the typed path directly and
Alt-C creates it. Directory creation requires confirmation.
EOF
}

switch_to_session() {
    if [[ -n "${TMUX:-}" ]]; then
        tmux switch-client -t "=$1"
    else
        exec tmux attach-session -t "=$1"
    fi
}

if [[ "${1:-}" == "--_rename-session" ]]; then
    [[ $# -ge 2 ]] || { printf 'Error: missing session name.\n' >&2; exit 2; }
    session_name=$2
    new_name=""
    read -r -p "New name for '$session_name': " new_name </dev/tty || exit 0
    [[ -n "$new_name" ]] || exit 0
    tmux rename-session -t "=$session_name" "$new_name"
    exit 0
fi

if [[ "${1:-}" == "--_kill-session" ]]; then
    [[ $# -ge 2 ]] || { printf 'Error: missing session name.\n' >&2; exit 2; }
    session_name=$2
    confirm=""
    read -r -p "Kill session '$session_name'? [y/N] " confirm </dev/tty || exit 0
    [[ "$confirm" == [yY] ]] || exit 0
    tmux kill-session -t "=$session_name"
    exit 0
fi

if [[ "${1:-}" == "--_create-suggestions" ]]; then
    query=${2:-}
    [[ -n "$query" ]] || exit 0
    display_query=$query
    expanded_query=$(expand_env_vars "$query")
    case "$expanded_query" in
        "~")
            expanded_query=$HOME
            ;;
        "~/"*)
            expanded_query="$HOME/${expanded_query#"~/"}"
            ;;
    esac

    if [[ "$display_query" == */* ]]; then
        if [[ "$display_query" == */ ]]; then
            search_root="${expanded_query%/}"
            display_prefix=$display_query
        else
            search_root="${expanded_query%/*}"
            display_prefix="${display_query%/*}/"
        fi
        [[ -n "$search_root" ]] || search_root=/
        if [[ -d "$search_root" ]]; then
            fd --type d --max-depth 1 . "$search_root" 2>/dev/null |
                sort -u |
                while IFS= read -r candidate; do
                    candidate="${candidate%/}"
                    printf '%s%s\n' "$display_prefix" "${candidate##*/}"
                done
        fi
    else
        fd --type d --max-depth 1 . "${DIRS[@]}" 2>/dev/null |
            sort -u |
            while IFS= read -r candidate; do
                case "$candidate" in
                    "$HOME"/*)
                        printf '~/%s\n' "${candidate#"$HOME"/}"
                        ;;
                    "$HOME")
                        printf '~\n'
                        ;;
                    *)
                        printf '%s\n' "$candidate"
                        ;;
                esac
            done
    fi
    exit 0
fi

sessions_mode=false
create_directory_mode=false
while (($#)); do
    case "$1" in
        -h|--help)
            show_help
            exit 0
            ;;
        -s|--sessions)
            sessions_mode=true
            shift
            ;;
        -c|--create)
            create_directory_mode=true
            shift
            ;;
        --)
            shift
            break
            ;;
        -*)
            printf 'Error: unknown option: %s\n' "$1" >&2
            printf 'Run ts --help for usage.\n' >&2
            exit 2
            ;;
        *)
            break
            ;;
    esac
done

if [[ "$sessions_mode" == true && $# -gt 0 ]]; then
    printf 'Error: --sessions cannot be combined with a directory argument.\n' >&2
    exit 2
fi
if [[ "$sessions_mode" == true && "$create_directory_mode" == true ]]; then
    printf 'Error: --sessions cannot be combined with --create.\n' >&2
    exit 2
fi
if [[ "$sessions_mode" == false && $# -gt 1 ]]; then
    printf 'Error: provide at most one directory.\n' >&2
    exit 2
fi

if [[ "$sessions_mode" == true ]]; then
    command -v fzf >/dev/null 2>&1 || {
        printf 'Error: fzf is not installed.\n' >&2
        exit 1
    }

    sessions_status=0
    sessions=$(tmux list-sessions -F '#{session_name}' 2>/dev/null) || sessions_status=$?
    if [[ "$sessions_status" -ne 0 || -z "$sessions" ]]; then
        printf 'Error: no running tmux sessions found.\n' >&2
        exit 1
    fi

    printf -v script_path_escaped '%q' "$0"
    fzf_status=0
    selected_name=$(
        printf '%s\n' "$sessions" |
            fzf \
                --height=100% \
                --layout=reverse \
                --info=hidden \
                --prompt='tmux session > ' \
                --bind="ctrl-r:execute(bash $script_path_escaped --_rename-session {})+reload(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)" \
                --bind="ctrl-k:execute(bash $script_path_escaped --_kill-session {})+reload(tmux list-sessions -F '#{session_name}' 2>/dev/null || true)"
    ) || fzf_status=$?

    case "$fzf_status" in
        0)
            ;;
        1|130)
            exit 0
            ;;
        *)
            exit "$fzf_status"
            ;;
    esac

    [[ -n "$selected_name" ]] || exit 0
    switch_to_session "$selected_name"
    exit 0
fi

# Resolve and validate the selected directory.
if [[ $# -ge 1 ]]; then
    selected=$1
else
    command -v fzf >/dev/null 2>&1 || {
        printf 'Error: fzf is not installed.\n' >&2
        exit 1
    }

    command -v fd >/dev/null 2>&1 || {
        printf 'Error: fd is not installed.\n' >&2
        exit 1
    }

    printf -v script_path_escaped '%q' "$0"
    fzf_status=0
    if [[ "$create_directory_mode" == true ]]; then
        fzf_output=$(
            fzf \
                --print-query \
                --height=100% \
                --layout=reverse \
                --info=hidden \
                --prompt='tmux create directory > ' \
                --scheme=path \
                --bind="start:reload(printf '')" \
                --bind="change:reload(bash $script_path_escaped --_create-suggestions {q})" \
                --bind="ctrl-o:become(bash $script_path_escaped -c -- {q})"
        ) || fzf_status=$?
    else
        fzf_output=$(
            fd --type d --max-depth 1 . "${DIRS[@]}" 2>/dev/null |
                sort -u |
                fzf \
                    --print-query \
                    --height=100% \
                    --layout=reverse \
                    --info=hidden \
                    --prompt='tmux session > ' \
                    --scheme=path \
                    --bind="alt-c:become(bash $script_path_escaped -c -- {q})" \
                    --bind="ctrl-o:become(bash $script_path_escaped -- {q})"
        ) || fzf_status=$?
    fi

    case "$fzf_status" in
        0)
            mapfile -t fzf_lines <<< "$fzf_output"
            selected="${fzf_lines[1]:-${fzf_lines[0]:-}}"
            ;;
        1)
            mapfile -t fzf_lines <<< "$fzf_output"
            selected="${fzf_lines[0]:-}"
            ;;
        130)
            exit 0
            ;;
        *)
            exit "$fzf_status"
            ;;
    esac
fi

# Exit if the picker was cancelled or no directory was selected.
[[ -n "$selected" ]] || exit 0

selected=$(expand_env_vars "$selected")

# Expand a leading ~ and normalize to an absolute path.
case "$selected" in
    "~")
        selected=$HOME
        ;;
    "~/"*)
        selected="$HOME/${selected#"~/"}"
        ;;
    /*)
        ;;
    *)
        selected="$PWD/$selected"
        ;;
esac

# Create the selected path only when explicitly requested.
if [[ "$create_directory_mode" == true ]]; then
    if [[ -d "$selected" ]]; then
        confirm_prompt="Start or switch to tmux session for '$selected'? [y/N] "
    else
        confirm_prompt="Create directory and tmux session at '$selected'? [y/N] "
    fi
    confirm=""
    read -r -p "$confirm_prompt" confirm </dev/tty || exit 0
    [[ "$confirm" == [yY] ]] || exit 0

    if ! mkdir -p -- "$selected"; then
        printf 'Error: could not create directory: %s\n' "$selected" >&2
        exit 1
    fi
fi

# Ensure the selected path is a directory.
if [[ ! -d "$selected" ]]; then
    printf 'Error: not a directory: %s\n' "$selected" >&2
    exit 1
fi

# Resolve symlinks and obtain the physical absolute path.
selected=$(cd "$selected" && pwd -P)

# Build a valid tmux session name from the full directory path.
# Using the full path avoids collisions between directories with
# identical basenames in different locations.
selected_name=$(
    printf '%s' "$selected" |
        sed "s|^$HOME|~|" |
        tr '/.:' '___' |
        tr -cd '[:alnum:]_-' |
        tr -s '_'
)

# Ensure the session name is not empty.
if [[ -z "$selected_name" ]]; then
    printf 'Error: could not generate a session name for: %s\n' "$selected" >&2
    exit 1
fi

# Create the session only if it does not already exist.
# Leave the initial window unnamed so tmux can automatically
# rename it based on the foreground command.
if ! tmux has-session -t "=$selected_name" 2>/dev/null; then
    runner_shell="${SHELL:-}"
    if [[ ! -x "$runner_shell" ]]; then
        runner_shell="$(command -v zsh || command -v bash || command -v sh)"
    fi
    tmux new-session -d \
        -s "$selected_name" \
        -c "$selected" \
        "$runner_shell"
fi

switch_to_session "$selected_name"
