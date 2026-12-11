#!/bin/sh
set -eu

kind=${1:-}
pane=${2:-}

case "$kind" in
    activity) summary="Activity in tmux" ;;
    bell) summary="Bell in tmux" ;;
    *) exit 2 ;;
esac

case "$pane" in
    %*[!0-9]*|"%"|"") exit 2 ;;
    %*) ;;
    *) exit 2 ;;
esac

session=$(tmux display-message -p -t "$pane" '#{session_name}') || exit 0
window=$(tmux display-message -p -t "$pane" '#{window_index}: #{window_name}') || exit 0
command=$(tmux display-message -p -t "$pane" '#{pane_current_command}') || exit 0

notify-send -a tmux -i utilities-terminal "$summary" "$session · $window · $command"
