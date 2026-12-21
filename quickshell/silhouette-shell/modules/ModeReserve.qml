pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.services

/**
 * The one persistent layer-shell reservation shared by the pill and the bar.
 * Keeping its surface mapped across swaps prevents a frame with no exclusive
 * zone while either mode's visual tree is being replaced.
 */
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: reserve
        required property var modelData

        readonly property real s: modelData ? (modelData.height / 1080) * Flags.uiScale : 1
        readonly property real reserveHeight: BarSwap.reserveHeight(s)
        readonly property real gameBarHeight: 34 * s

        screen: modelData
        color: "transparent"
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: {
            if (Flags.gameMode && !Flags.barEnabled)
                return reserve.gameBarHeight;
            if (!BarSwap.pillOwnsReserve)
                return 0;
            if (Flags.barBottom && BarSwap.swapping && BarSwap.progress < BarSwap.handoff)
                return 0;
            if (BarSwap.swapping)
                return reserve.reserveHeight;
            return ModeReserve.pillCollapsed[modelData.name] ? 0 : reserve.reserveHeight;
        }
        implicitHeight: Flags.gameMode && !Flags.barEnabled
            ? gameBarHeight
            : reserveHeight
        aboveWindows: true

        anchors { top: true; left: true; right: true }

        mask: emptyReserve
        Region { id: emptyReserve }
    }
}
