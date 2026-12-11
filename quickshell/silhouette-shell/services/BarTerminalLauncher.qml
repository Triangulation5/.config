pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Detects a supported terminal and runs bar commands in it, leaving output
 * visible until the user presses Enter.
 */
Singleton {
    id: root

    property string terminal: ""
    property string probeOutput: ""
    property var pendingCommand: []

    readonly property string probeScript: [
        "for t in \"${KITTY_WINDOW_ID:+kitty}\" \"${GHOSTTY_RESOURCES_DIR:+ghostty}\" \"${ALACRITTY_SOCKET:+alacritty}\" \"${TERM_PROGRAM:-}\" \"${TERMINAL:-}\"; do",
        "  [ -n \"$t\" ] || continue",
        "  name=$(printf '%s' \"${t##*/}\" | tr '[:upper:]' '[:lower:]')",
        "  case \"$name\" in st|kitty|ghostty|alacritty) p=$(command -v \"$t\" 2>/dev/null) || continue; printf '%s\\n' \"$p\"; exit 0;; esac",
        "done",
        "case \"${TERM:-}\" in xterm-kitty) t=kitty;; xterm-ghostty) t=ghostty;; alacritty) t=alacritty;; st-*) t=st;; *) t=;; esac",
        "if [ -n \"$t\" ]; then p=$(command -v \"$t\" 2>/dev/null) && { printf '%s\\n' \"$p\"; exit 0; }; fi",
        "for t in kitty ghostty alacritty st; do p=$(command -v \"$t\" 2>/dev/null) && { printf '%s\\n' \"$p\"; exit 0; }; done",
        "exit 127"
    ].join("\n")

    readonly property string commandRunner:
        "\"$@\"; status=$?; printf '\\n\\n[exit %s] Press Enter to close this terminal...' \"$status\"; IFS= read -r _; exit \"$status\""

    function launch(command) {
        if (!command || command.length === 0)
            return;
        if (root.terminal) {
            root.open(command);
            return;
        }
        root.pendingCommand = command.slice();
        if (!probe.running)
            probe.running = true;
    }

    function open(command) {
        var terminalName = root.terminal.substring(root.terminal.lastIndexOf("/") + 1);
        var args = ["sh", "-c", root.commandRunner, "bar-terminal"].concat(command);
        var invocation = [root.terminal];
        if (terminalName !== "kitty")
            invocation.push("-e");
        Quickshell.execDetached(invocation.concat(args));
    }

    Process {
        id: probe
        command: ["sh", "-c", root.probeScript]
        stdout: StdioCollector {
            onStreamFinished: root.probeOutput = this.text
        }
        onExited: function(exitCode) {
            var path = root.probeOutput.trim();
            root.probeOutput = "";
            if (exitCode !== 0 || path.length === 0) {
                console.warn("No supported terminal found (st, kitty, ghostty, alacritty)");
                root.pendingCommand = [];
                return;
            }
            root.terminal = path;
            if (root.pendingCommand.length > 0) {
                var command = root.pendingCommand;
                root.pendingCommand = [];
                root.open(command);
            }
        }
    }
}
