pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import qs.services
import qs.modules.bar

/**
 * Workspace tags: one number per workspace on this monitor, the active one
 * blocked. The lit tag is a flat accent block with the digit in the ink that
 * reads on it — dwm's own blocked tag, squared off rather than rounded — and the
 * idle tags are bare dim numbers beside it. Clicking a tag focuses its workspace.
 *
 * Every tag keeps the block's padding even though only the lit one draws, and
 * each digit keeps the width it needs at the emphasized weight. That way the
 * row holds its places when the active workspace changes instead of shuffling;
 * it is also why the row's own spacing is tight, since each tag already carries
 * its padding.
 *
 * The numbers come from Workspacerules.byMonitor, not Quickshell's
 * `Hyprland.workspaces` model, which collapses every workspace onto id 0 on the
 * Hyprland 0.56 pairing (see Workspacerules). The active one is read from the
 * monitor model, the same source the pill's own dots light from.
 */
Row {
    id: root

    property string screenName: ""
    property real s: 1.1

    /** Tight: each tag carries a block's own padding on either side of the digit. */
    spacing: 2 * s

    readonly property var range: Workspacerules.byMonitor[screenName] || []

    readonly property string activeName: {
        var mons = Hyprland.monitors.values;
        for (var i = 0; i < mons.length; i++)
            if (mons[i].name === screenName)
                return mons[i].activeWorkspace ? mons[i].activeWorkspace.name : "";
        return "";
    }

    Repeater {
        model: root.range

        /**
         * A chip squared off into dwm's tag block. An idle tag passes a
         * transparent fill rather than none, which still counts as the chip being
         * on — that is what reserves its padding so the row never shifts.
         */
        delegate: Item {
            id: tag

            required property var modelData

            readonly property bool lit: String(modelData) === root.activeName

            width: chip.implicitWidth
            height: chip.implicitHeight

            Chip {
                id: chip

                s: root.s
                radius: 0
                fill: tag.lit ? BarStyle.accent : "transparent"
                edge: "transparent"

                TextMetrics {
                    id: tagMetrics
                    font.family: Theme.font
                    font.pixelSize: 12 * root.s
                    font.weight: Font.DemiBold
                    text: String(tag.modelData)
                }

                Text {
                    text: tag.modelData
                    color: tag.lit ? BarStyle.accentInk : BarStyle.dim
                    font.family: Theme.font
                    font.pixelSize: 12 * root.s
                    font.weight: tag.lit ? Font.DemiBold : Font.Normal
                    width: tagMetrics.advanceWidth
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Hyprland.dispatch('hl.dsp.focus({workspace="' + String(tag.modelData) + '"})')
            }
        }
    }
}
