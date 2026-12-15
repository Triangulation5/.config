pragma Singleton

import QtQuick
import "../../../utils/settings/rows.js" as Rows
import qs.modules.settingsapp.config

/**
 * Bar & Island: the shell's status edge. The pill's own geometry, the notch look
 * and game mode, plus the switch that replaces the pill with the minimal DWM-style
 * bar in modules/bar and the choice of which edge that bar owns. These are flags
 * the shell reads live, so a change here is visible at once — including a whole
 * presentation swap.
 *
 * It imports `qs.config` for one row only, the notch style, which is a pair of
 * flags rather than one — see its comment.
 *
 * The pill's own geometry rows take their bounds, step and default from the table
 * shared with the shell's Pill group (utils/settings/fields.js — read through
 * `row()` below), so the two UIs cannot offer different ranges for one flag.
 */
QtObject {
    readonly property string name: "Bar & Island"
    readonly property string icon: "\u25AD"
    readonly property string keywords: "pill bar island notch game mode pointer hover collapse auto hide strip wake minimal dwm status chips colour color font text size type scale top bottom edge placement occupied rectangle mark indicator windows tags open workspaces"

    /**
     * One row for the flag `field`, with its bounds, step and default taken from
     * the shared table. `extra` carries what the table deliberately does not —
     * `unit`, `displayScale` and the like are how a control formats a value, not
     * what the field accepts.
     */
    function row(field, type, label, caption, unit, extra) {
        return Rows.flag(field, type, label, caption, unit, extra);
    }

    readonly property var groups: [
        { card: "Minimal bar", rows: [
            { key: "barEnabled", type: "toggle", label: "Minimal bar",
              caption: "Replace the pill with a plain dwm-style status strip across the top or bottom edge; the pill is rebuilt when this is switched back off",
              reset: false },
            { key: "barTerminalCommands", type: "toggle", label: "Terminal commands",
              caption: "Can be enabled anytime; adds PATH commands to the minimal bar launcher only, opening them in your detected terminal",
              reset: false },
            { key: "barBottom", type: "toggle", label: "Bottom edge",
              caption: "Anchor the minimal bar to the bottom edge instead of the top; tiled windows keep the strip's band free on that side",
              reset: false },
            { key: "barHeight", type: "slider", label: "Bar height",
              min: 18, max: 40, step: 1, unit: "px",
              caption: "Height of the minimal bar strip, before display scaling", reset: 35 },
            { key: "barStyle", type: "segmented", label: "Bar style",
              caption: "Palette follows the shell theme (the live wallpaper palette included), Accent fills the strip with the palette accent, Plain drops the backdrop",
              options: ["theme", "accent", "plain"], names: ["Palette", "Accent", "Plain"], reset: "theme" },
            { key: "barChips", type: "toggle", label: "Block chips",
              caption: "Sit the status readouts on a subtle rounded backdrop; the lit workspace tag keeps its own flat block either way", reset: false },
            { key: "barOccupiedTags", type: "toggle", label: "Occupied tag marks",
              caption: "Draw dwm's small rectangle under workspaces that have windows open on them; only shown on the minimal bar, never on the pill",
              reset: true },
            { key: "barFontScale", type: "slider", label: "Bar text size",
              min: 0.8, max: 1.8, step: 0.05, unit: "%", displayScale: 100,
              caption: "Scales every readout on the minimal bar — tags, window title, status blocks and clock. The strip's height is Bar height, above", reset: 1.0 }
        ]},
        { card: "Pill", rows: [
            row("topGap", "slider", "Pill gap",
                "Space above the pill as a fraction of the shipped 8px; lower moves it up. The notch style sets this to -0.2", ""),
            row("appGap", "slider", "App gap",
                "Gap between the pill and tiled windows; 0 tucks them flush underneath", ""),
            row("pillOpacity", "slider", "Pill opacity", "", "%", { displayScale: 100 }),
            /**
             * The pill's frost is a layer rule in the Hyprland config, not a
             * flag: toggling it adds or removes that rule, which is what the
             * shell does.
             */
            { source: "deco", field: "pillBlur", type: "toggle", label: "Pill blur",
              caption: "Frosts the pill body; needs opacity under 100% to show", reset: true },
            { key: "autoHide", type: "toggle", label: "Auto hide",
              caption: "Retract the pill off the top edge until the pointer touches it", reset: false },
            { key: "pillAutoStripH", type: "slider", label: "Wake strip",
              min: 1, max: 20, step: 1, unit: "px",
              caption: "Thickness of the top-edge strip that wakes the pill back down while auto hide is on", reset: 5 }
        ]},
        { card: "Notch", rows: [
            /**
             * The one row in this app that writes two flags. Style and gap are a
             * pair in the look, so the shell's own Appearance surface writes both
             * (`Flags.topGap = on ? -0.2 : 0.7`): the gap is what pulls the island
             * flush against the screen edge, and flush is the whole point of a
             * notch. Writing the style alone grows the ears and squares the top
             * corners but leaves the pill floating where it was, which reads as
             * "the toggle did nothing".
             *
             * A pair is not a thing this app's row model has, so the row carries
             * `get`/`set` instead of a bare `key` — and both writes still go
             * through Sources, the same door every other row uses. Moving Pill gap
             * afterwards stays free: the shell re-pairs them only when the style
             * itself changes.
             */
            { key: "notchStyle", type: "toggle", label: "Show as notch",
              caption: "Flush-topped island with flared ears; moves Pill gap with it",
              get: function () { return Sources.read({ key: "notchStyle" }); },
              set: function (v) {
                  Sources.write({ key: "notchStyle" }, v);
                  Sources.write({ key: "topGap" }, v ? -0.2 : 0.7);
              },
              reset: false },
            row("notchFlare", "slider", "Notch flare", "Flare offset pushed out on both notch ears", "px")
        ]},
        { card: "Gaming", rows: [
            { key: "gameMode", type: "toggle", label: "Game mode",
              caption: "Flat strip, no animations, no popups while a game is focused", reset: false }
        ]}
    ]
}
