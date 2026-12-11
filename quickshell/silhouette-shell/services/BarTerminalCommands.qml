pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Lazily indexes executable commands on PATH for the dwm-style bar launcher.
 */
Singleton {
    id: root

    property var entries: []
    property string output: ""
    property bool loaded: false

    readonly property string scanner:
        Quickshell.env("HOME") + "/.config/quickshell/silhouette-shell/utils/launcher/commands.py"

    function refresh() {
        if (root.loaded || scan.running)
            return;
        scan.command = ["python3", root.scanner];
        scan.running = true;
    }

    function applyOutput(raw) {
        var commands = JSON.parse(raw);
        var entries = [];
        for (var i = 0; i < commands.length; i++) {
            var command = commands[i];
            entries.push({
                id: "terminal-command:" + command.name,
                name: command.name,
                genericName: "Terminal command",
                keywords: ["terminal", "command", "cli"],
                command: [command.path],
                terminalCommand: true
            });
        }
        root.entries = entries;
        root.loaded = true;
    }

    Process {
        id: scan
        command: []
        stdout: StdioCollector {
            onStreamFinished: root.output = this.text
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                console.warn("Could not scan PATH for bar terminal commands (exit " + exitCode + ")");
                return;
            }
            try {
                root.applyOutput(root.output);
            } catch (error) {
                console.warn("Could not parse bar terminal command list:", error);
            }
            root.output = "";
        }
    }
}
