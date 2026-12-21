pragma Singleton

import QtQuick
import Quickshell

/**
 * Keeps per-monitor pill auto-hide reserve state alive while the pill tree is
 * unloaded for the bar. The shared reserve panel reads this after a mode swap.
 */
Singleton {
    id: root

    property var pillCollapsed: ({})

    function setPillCollapsed(mon: string, collapsed: bool): void {
        var next = {};
        for (var key in root.pillCollapsed)
            next[key] = root.pillCollapsed[key];
        next[mon] = collapsed;
        root.pillCollapsed = next;
    }
}
