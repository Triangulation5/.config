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
 * A workspace with windows open on it also carries dwm's occupied mark,
 * drawn the way dwm's `drawbar()` draws it: a small square tucked into the
 * top-left corner of the tag cell (`boxs = font_h / 9` in from the corner,
 * `boxw = font_h / 6 + 2` on a side), an outline normally and filled when
 * the focused window is on that tag — here, the lit tag. (`Flags.barOccupiedTags`,
 * dwm-style bar only — `BarMode.dwmStyle` gates it here on top of the flag, so
 * the setting can never reach the pill even if this block is ever reused
 * there.) dwm also inverts the mark and the tag for urgent windows; the bar
 * has no urgency feed, so that half is left out rather than faked. The mark
 * overlays the chip's padding, so it appearing never shifts the row.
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

    /** Occupied marks: the user's switch, and only ever in dwm style. */
    readonly property bool marks: BarMode.dwmStyle && Flags.barOccupiedTags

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

            /** Windows open on this workspace, per Workspacerules' live counts. */
            readonly property bool occupied: (Workspacerules.windowsByWorkspace[String(modelData)] || 0) > 0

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

            /**
             * dwm's occupied rectangle, from `drawbar()` in dwm.c:
             * `drw_rect(drw, x + boxs, boxs, boxw, boxw, filled, invert)` with
             * `boxs = fonts->h / 9` and `boxw = fonts->h / 6 + 2` — a small
             * square in the tag cell's top-left corner, outlined in the tag's
             * fg, filled when the focused client is on the tag (the lit tag
             * here). The 12px tag font stands in for dwm's font height, and
             * the whole expression scales by `s` so the proportions hold.
             */
            Rectangle {
                visible: root.marks && tag.occupied
                readonly property real boxs: 12 * root.s / 9
                width: 12 * root.s / 6 + 2 * root.s
                height: width
                x: chip.x + boxs
                y: chip.y + boxs
                radius: 0
                color: tag.lit ? BarStyle.accentInk : "transparent"
                border.width: tag.lit ? 0 : Math.max(1, Math.round(root.s))
                border.color: BarStyle.fg
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Hyprland.dispatch('hl.dsp.focus({workspace="' + String(tag.modelData) + '"})')
            }
        }
    }
}
