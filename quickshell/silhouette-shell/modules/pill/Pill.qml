pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Hyprland
import Quickshell.Services.SystemTray
import qs.services
import qs.components.icons
import qs.modules.pill.widgets
import qs.modules.pill.widgets.osd
import qs.modules.recording
import qs.modules.settings
import qs.modules.pill.surfaces
import qs.modules.pill.visualizers
import qs.components.layout
import qs.modules.controlcenter
import qs.modules.launcher

/**
 * The pill body. One element carries every state. Width/height driven by `state`
 * (rest, hover/pinned, mixer, calendar) with a no-overshoot easing so surfaces
 * grow out of the pill in place. Surfaces are stacked absolutely and cross-fade.
 *
 * Hover comes from a passive HoverHandler, pin from a passive TapHandler, so
 * neither swallows pointer events from the surfaces stacked above: workspace
 * dots, the clock target, tray icons and the mixer faders get their own clicks
 * and drags.
 */
Item {
    id: pill

    property real s: 1.1
    property string screenName: ""
    property var barWindow
    property string surface: ""

    /**
     * Date a hover-strip click asked the calendar to open focused on, or null
     * to open on the real today. Cleared whenever the calendar surface closes,
     * so a later open from the clock, a keybind or IPC lands on today unless a
     * fresh date click set it again.
     */
    property var calendarFocusDate: null
    onCalendarOpenChanged: if (!calendarOpen) calendarFocusDate = null

    /**
     * Toast swipe offset and fade, written by Toast while dragging and applied
     * by PillOverlay (the pill sits inside a soft-edged mask slot there). Once
     * the last card is flung the pill sits behind the mask at zero opacity; it
     * snaps home unseen and only the fade animates back.
     */
    property real swipeX: 0
    property real swipeY: 0
    property real swipeFade: 1
    Behavior on swipeFade {
        enabled: !toastLoader.active
        NumberAnimation { duration: Motion.standard; easing.type: Motion.easeStandard }
    }
    onToastActiveChanged: if (!toastActive) { swipeX = 0; swipeY = 0; swipeFade = 1; }

    property bool hovered: false
    property bool pinned: false
    property bool forcePinned: false

    /**
     * True while the overlay is hiding the pill over fullscreen content
     * (`pillHidden`). While hidden the rest face must not fade in: the pill
     * collapses toward rest geometry as it fades out, and without this gate
     * the clock text fades in at the tail of the close and ghosts over the
     * fullscreen content.
     */
    property bool hidden: false

    /** True renders the pill as a notch-style bar (ears out, square top corners); false keeps the rounded pill. */
    property bool notchStyle: Flags.notchStyle

    /**
     * Notch <-> pill style transition progress: 1 renders the notch look (ears
     * out, square top corners), 0 the pill look. Toggling the style animates
     * this on the same quick, decisive glide the screen corners use (a touch
     * faster) so the ears deflate downward and the top corners re-round in one
     * crisp motion - mirrored when returning to notch.
     */
    property real notchProgress: notchStyle ? 1 : 0

    Behavior on notchProgress {
        NumberAnimation {
            duration: 380
            easing.type: Motion.easeStandard
        }
    }

    readonly property bool held: pinned || forcePinned
    readonly property bool mixerOpen: surface === "mixer"
    readonly property bool calendarOpen: surface === "calendar"
    readonly property bool launcherOpen: surface === "launcher"
    readonly property bool clipboardOpen: surface === "clipboard"
    readonly property bool wallpaperOpen: surface === "wallpaper"
    readonly property bool powerOpen: surface === "power"
    readonly property bool mediaOpen: surface === "media"
    readonly property bool linkOpen: surface === "link"
    readonly property bool settingsOpen: surface === "settings"
    readonly property bool keybindsOpen: surface === "keybinds"
    readonly property bool workspacesOpen: surface === "workspaces"
    readonly property bool stashOpen: surface === "stash"
    readonly property bool spaceappsOpen: surface === "spaceapps"
    readonly property bool recorderOpen: surface === "recorder"
    readonly property bool appearanceOpen: surface === "appearance"
    readonly property bool updatesOpen: surface === "updates"
    readonly property bool displayOpen: surface === "display"
    readonly property bool inputOpen: surface === "input"
    readonly property bool lookOpen: surface === "look"
    readonly property bool idlelockOpen: surface === "idlelock"
    readonly property bool animationOpen: surface === "animation"
    readonly property bool fontpickerOpen: surface === "fontpicker"
    readonly property bool weatherOpen: surface === "weather"
    readonly property bool timerOpen: surface === "timer"
    readonly property bool settingsLike: settingsOpen || appearanceOpen || updatesOpen
        || lookOpen || inputOpen || displayOpen || animationOpen || idlelockOpen
        || fontpickerOpen
    /**
     * True while any valid media source exists: a playing or paused player
     * with a track loaded (Players.has). Gates the hover media bud, so a
     * paused track still shows its card — you can glance at what's loaded —
     * while a stopped, closed, or vanished player (Players.has false) drops
     * the widget instead of leaving a stale card on screen.
     */
    readonly property bool hasMedia: Players.has

    /**
     * True once the bud has been closed from the media surface: the card then
     * stops claiming hover space until a new source plays or hover mode begins.
     * A plain flag, never a write to the Loader's own `active` — assigning that
     * would destroy its `active: hasMedia` binding outright and the bud could
     * never return.
     *
     * This is not an idle reclaim. The cleaner used to set it too, and no longer
     * does: the bud feeds the hover row's implicitWidth, so rebuilding it on the
     * next hover re-cut the row mid-morph. See the note in `_cleanupIdleSurfaces`.
     */
    property bool mediaBudIdle: false

    /**
     * The media source dropped out while the media surface owned the pill: a
     * pause keeps the surface up (Players.has stays true — the paused card is
     * still the live now-playing view, and the OSD drops track flashes over
     * it, see Osd.mediaOpen), so the pill never yanks away to a toast. Only
     * when the source itself is gone — stopped, closed, killed (Players.has
     * false) — does the surface drop, so the pill morphs back to its normal
     * state instead of parking on a stale card. Driven purely by state changes
     * - no timers or timeouts.
     */
    onHasMediaChanged: {
        /** A new source always warrants a fresh bud, whatever the cleaner reclaimed. */
        mediaBudIdle = false;
        if (!hasMedia && mediaOpen)
            pill.requestClose();
    }

    /**
     * Subview the link surface should land on when next opened. The wifi glance
     * sets "wifi" to drill straight to the network list; the inbox glance and
     * toast set "main". Reset once the surface closes so IPC opens land on main.
     */
    property string linkInitialView: "main"

    readonly property var netDevices: (typeof Networking !== "undefined" && Networking && Networking.devices) ? Networking.devices.values : []
    readonly property var wifiDev: netDevices.find(function(d) { return d && d.type === DeviceType.Wifi }) || null
    readonly property bool wifiOn: (typeof Networking !== "undefined" && Networking) ? Networking.wifiEnabled : false
    readonly property var wifiNets: (wifiDev && wifiDev.networks) ? wifiDev.networks.values : []
    readonly property var wifiActive: wifiNets.find(function(n) { return n && n.connected }) || null
    readonly property real wifiLevel: (wifiActive && wifiActive.signalStrength) || 0
    readonly property bool surfaceOpen: surface.length > 0
    property bool hoverLatch: false
    /**
     * Set when something asked the pill to get out of the way while the pointer
     * was still on it (the launcher on its way out). The hover face then waits
     * for a fresh pointer enter: a pointer that never moved must not re-latch
     * the very hover the dismissal just dropped, or the face pops straight back
     * up over whatever the launcher had just launched.
     */
    property bool hoverDismissed: false
    /**
     * Set while a pin/peek, pointer latch or the wallpaper's staged close holds
     * the pill at hover. `wallCloseHold` counts here even though it is a hover
     * landing with no pointer behind it: the pill really is expanded for that
     * beat, so the rest face must stay hidden and the OSD must keep its inline
     * chips off exactly as it would for a real hover.
     */
    readonly property bool expanded: surfaceOpen || held || hoverLatch || wallCloseHold

    /**
     * True while the open surface is waiting on an external auth dialog (the
     * updater's pkexec password prompt). The shell drops its modal grab for this
     * so the polkit window underneath is clickable and typeable, instead of the
     * backdrop swallowing the reach for it and dismissing the whole pill.
     */
    readonly property bool authPending: updatesOpen && Updates.applying

    /**
     * The special workspace shown on this pill's monitor, surfaced as a plain word
     * in place of the clock so it is obvious you are looking at the minimized stash
     * or the private space rather than your real desktop. Empty in the normal case.
     */
    readonly property string specialView: {
        var ms = Hyprland.monitors.values;
        for (var i = 0; i < ms.length; i++) {
            if (ms[i] && ms[i].name === pill.screenName) {
                var o = ms[i].lastIpcObject;
                var sw = (o && o.specialWorkspace) ? o.specialWorkspace.name : "";
                if (sw === "special:minimized") return "Minimized";
                if (sw === "special:private") return "Private";
                if (sw === "special:stash") return "Stash";
                if (sw && sw.indexOf("special:") === 0) {
                    var id = sw.slice("special:".length);
                    var sl = Spaces.list;
                    for (var j = 0; j < sl.length; j++)
                        if (sl[j] && sl[j].id === id)
                            return sl[j].name;
                    return id.charAt(0).toUpperCase() + id.slice(1);
                }
                return "";
            }
        }
        return "";
    }
    readonly property bool toastActive: Notifs.popups.length > 0
    readonly property bool osdActive: osd.flashing
    /**
     * Whether the flashing OSD may hold the pill over fullscreen content
     * (everything but the workspace switcher); the overlay reads this when
     * deciding whether to summon over fullscreen.
     */
    readonly property bool osdHoldsOverFullscreen: osd.holdsOverFullscreen

    /** The overlay cuts a workspace flash short when the monitor goes fullscreen. */
    function dismissWorkspaceOsd() {
        osd.dismissWorkspace();
    }

    /**
     * Quick-record overlays belong only to the focused monitor the keybind
     * targeted, so a single chooser and a single countdown toast appear. The
     * standalone chooser is suppressed while the morphing recorder surface owns the
     * pill; the countdown toast yields to the surface too (the surface shows its
     * own in-bar countdown there).
     */
    readonly property bool quickHere: ScreenRec.quickMon === screenName
    readonly property bool quickChoosing: quickHere && ScreenRec.quickChoosing && !surfaceOpen
    readonly property bool quickCounting: quickHere && ScreenRec.counting && !recorderOpen

    readonly property real restW: Flags.pillRestW * s
    readonly property real restH: Flags.pillRestH * s
    readonly property real hoverPad: Flags.pillHoverPad * s
    readonly property real hoverW: hoverFace.hoverRow.implicitWidth + 3 * hoverPad
    readonly property real hoverH: Flags.pillHoverH * s
    readonly property real mixerH: Flags.pillMixerH * s
    readonly property real launcherW: Flags.pillLauncherW * s
    readonly property real launcherH: Flags.pillLauncherH * s
    readonly property real clipboardW: Flags.pillClipboardW * s
    readonly property real clipboardH: Flags.pillClipboardH * s
    readonly property real wallpaperW: Flags.pillWallpaperW * s
    readonly property real wallpaperH: Flags.pillWallpaperH * s
    readonly property real powerW: Flags.pillPowerW * s
    readonly property real powerH: Flags.pillPowerH * s
    readonly property real mediaW: (Players.pickable.length > 1 ? 460 : 390) * s
    readonly property real mediaH: Flags.pillMediaH * s
    readonly property real batteryW: Flags.pillBatteryW * s
    readonly property real settingsW: Flags.pillSettingsW * s
    readonly property real keybindsW: Flags.pillKeybindsW * s
    readonly property real workspacesW: Flags.pillWorkspacesW * s
    readonly property real stashW: Flags.pillStashW * s
    readonly property real spaceappsW: Flags.pillSpaceappsW * s
    readonly property real recorderW: Flags.pillRecorderW * s
    readonly property real sysmonW: Flags.pillSysmonW * s
    readonly property real appearanceW: Flags.pillAppearanceW * s
    readonly property real updatesW: Flags.pillUpdatesW * s
    readonly property real displayW: Flags.pillDisplayW * s
    readonly property real inputW: Flags.pillInputW * s
    readonly property real lookW: Flags.pillLookW * s
    readonly property real idlelockW: Flags.pillIdlelockW * s
    readonly property real animationW: Flags.pillAnimationW * s
    readonly property real fontpickerW: Flags.pillFontpickerW * s
    readonly property real weatherW: Flags.pillWeatherW * s
    readonly property real timerW: Flags.pillTimerW * s
    readonly property real polkitW: Flags.pillPolkitW * s
    readonly property real timerH: Flags.pillTimerH * s
    readonly property real toastW: Flags.pillToastW * s
    readonly property real quickChooseW: Flags.pillQuickChooseW * s
    readonly property real quickChooseH: Flags.pillQuickChooseH * s
    readonly property real quickCountW: Flags.pillQuickCountW * s
    readonly property real quickCountH: Flags.pillQuickCountH * s
    readonly property real dragOverW: Flags.pillDragOverW * s
    readonly property real dragOverH: Flags.pillDragOverH * s
    readonly property real gameH: Flags.pillGameH * s
    readonly property real gameW: barWindow ? barWindow.width : 1920
    readonly property real restCorner: Theme.pillRestCorner(Flags.notchStyle ? Flags.pillNotchCorner : Flags.pillRestCorner) * s
    readonly property real openCorner: Theme.pillOpenCorner(Flags.pillOpenCorner) * s

    /**
     * Latch-once lazy load with idle-timeout cleanup. Every surface sleeps in
     * an inactive Loader until first opened; the size and ame thunks below
     * resolve items through here. After a surface has been closed for its tier
     * of the memory saver's tail (see `unloadIdleMs`) its Loader is deactivated
     * so the component tree is destroyed, freeing RAM and GPU resources until
     * the next open reactivates it.
     *
     * Heavy surfaces opt into asynchronous creation (`asynchronous: true` on
     * their loader), so their first open builds in frame gaps and this returns
     * null until the build lands. Every read of `ld.item` inside a size/ame
     * thunk re-registers the dependency, so the pill re-morphs to the real
     * measurement the moment the item arrives. The measure helpers below keep
     * thunks null-safe; never deref `ld.item` directly in a thunk.
     */
    function surfaceItem(ld, name) {
        /**
         * Activation is kept out of the caller's binding evaluation. `activate()`
         * instantiates the surface synchronously, and a surface built while a
         * size/ame thunk is mid-read re-enters the very binding being evaluated —
         * QML reports that as "binding loop detected for property targetSize" on
         * every open. Deferred by one turn the write lands safely, and the frame
         * in between is the one the async loaders already handle: the thunk
         * returns its fallback and re-morphs the moment the item exists.
         */
        if (!ld.active)
            Qt.callLater(ld.activate);
        if (name && name.length)
            _surfaceLastOpened[name] = Date.now();
        return ld.item;
    }

    /** Start first-use compilation from a state-change handler, outside bindings. */
    function activateSurfaceNow(name) {
        const ld = _surfaceLoaders[name];
        if (!ld) {
            console.warn("Pill: no loader registered for " + name);
            return;
        }
        _surfaceLastOpened[name] = Date.now();
        ld.activate();
    }

    /** Measured surface width + pad, or the fallback while an async load is in flight. */
    function surfaceWidth(ld, name, pad, fallback) {
        const it = surfaceItem(ld, name);
        return it && it.implicitWidth > 0 ? it.implicitWidth + pad : fallback;
    }

    /** Measured surface height + pad, or the fallback while an async load is in flight. */
    function surfaceHeight(ld, name, pad, fallback) {
        const it = surfaceItem(ld, name);
        return it && it.implicitHeight > 0 ? it.implicitHeight + pad : fallback;
    }

    /** Any surface prop with a fallback while an async load is in flight. */
    function surfaceProp(ld, name, prop, fallback) {
        const it = surfaceItem(ld, name);
        const v = it ? it[prop] : undefined;
        return v !== undefined && v > 0 ? v : fallback;
    }

    /**
     * Memory saver: how long a closed surface keeps its object tree alive before
     * the sweep frees it. The tail is counted from the moment the surface closes
     * (see `closedAt` below), not from when it was last opened, so a surface you
     * stared at for a minute is reclaimed at the same point as one you flicked
     * past.
     *
     * `unloadS` is the base tail in seconds, floored at 10 s: the two heaviest
     * surfaces (wallpaper, mixer) go at exactly the base and everything else
     * gets one double-length reset, so a quick re-toggle of a frequent flier is
     * still instant. With memory saver off the base is effectively infinite —
     * every closed surface stays resident for the rest of the session.
     *
     * Both are flags (Timers page). silhouette's own docs/development/memory.md
     * names keybinds, wallpaper, link, timer and weather as the priciest
     * first-touchers; only the two giants are on the short tier here, so adding
     * any of the others to the base tier below is a one-line change.
     *
     * Game mode overrides the schedule the tiers describe: while it is on, a
     * closed surface is reclaimed at the next sweep rather than after its tier,
     * and the sweep itself is capped at a couple of seconds — the desktop hands
     * its memory back to the game as fast as the close animations allow. The
     * override holds even with the memory saver off, because entering game mode
     * is an explicit ask for the quiet rather than a preference the saver's own
     * toggle is meant to survive. Both override numbers are flags
     * (`pillGameUnloadMs`, `pillGameSweepSec`) so the Timers page can report the
     * effective pair rather than a copy of it; the shipped tail is a second and
     * not zero on purpose, because a surface that just closed is still dissolving
     * (the hover face crossfades against `closingSurface`) and evicting it out
     * from under that animation is the clock flash this shell has already fought.
     */
    readonly property real unloadS: (Flags.memorySaver ? Math.max(10, Flags.pillSurfaceIdleTimeout) : 1e12)

    /** Tail (ms) for a surface that closed while game mode is on; see `unloadS`. */
    readonly property real gameUnloadMs: Flags.pillGameUnloadMs

    /** True while game mode replaces the tiered tails with the single harsh one. */
    readonly property bool harshUnload: Flags.gameMode

    /** Tail (ms) before a closed surface is freed, keyed by surface name. */
    readonly property var unloadIdleMs: ({
        /** heaviest, evict first */
        wallpaper:   unloadS * 1000,
        mixer:       unloadS * 1000,
        /** thirsty frequent fliers: one generous reset, then reclaim */
        clipboard:   unloadS * 2 * 1000,
        media:       unloadS * 2 * 1000,
        recorder:    unloadS * 2 * 1000,
        calendar:    unloadS * 2 * 1000,
        /** everything else: a double-length reset for quick re-toggles */
        default:     unloadS * 2 * 1000
    })

    /**
     * Every surface that has stopped being open, name → the epoch ms it closed.
     * Reopening a surface drops its entry, which is exactly the "reset the clock
     * and wait again" of the tail; the sweep below frees each entry once its own
     * tier has elapsed.
     */
    property var closedAt: ({})

    /** Start (or restart) the tail countdown for a surface that just closed. */
    function scheduleUnload(name) {
        if (name && name.length)
            pill.closedAt[name] = Date.now();
    }

    /** Tail (ms) for `name`: the harsh game-mode or memory-pressure one, else the tier. */
    function unloadTail(name) {
        if (pill.harshUnload || Surfaces.underPressure)
            return pill.gameUnloadMs;
        var t = pill.unloadIdleMs[name];
        return t !== undefined ? t : pill.unloadIdleMs["default"];
    }

    /**
     * Timestamp of last open per surface name. It no longer drives eviction —
     * `closedAt` does — but it still times the hover media bud's reclaim below,
     * and it is the fallback for a loader that was activated only to be measured
     * (a size thunk read it) and so never closed.
     */
    property var _surfaceLastOpened: ({})

    /** Surface name → loader map, self-registered by each PillSurfaceLoader. */
    property var _surfaceLoaders: ({})
    /** True while the idle-cleanup timer has run at least once. */
    property bool _surfaceCleanupReady: false

    /**
     * Latch that gates the wallpaper hold-to-delete so a held Enter fires the
     * strip's HeatHold once per press-hold, not once per autorepeat event.
     * Reset when the surface closes (below) and re-armed on key release in
     * PillRoot, so every new hold re-fires the delete hold.
     */
    property bool _wpHoldStarted: false
    onWallpaperOpenChanged: {
        if (wallpaperOpen) {
            /** A reopen cancels the staged close's hold outright. */
            wallCloseHold = false;
            wallCloseTimer.stop();
            return;
        }
        _wpHoldStarted = false;
        /**
         * Stage the strip's close through the hover face (see `wallCloseHold`).
         * Skipped whenever something else already holds the pill up — a
         * pin/peek, the pointer's own latch, a fullscreen hide, game mode's own
         * face, or a surface-to-surface swap — because the hold only exists to
         * supply the step a bare close would skip.
         */
        if (!surfaceOpen && !held && !hovered && !hidden && !Flags.gameMode) {
            wallCloseHold = true;
            wallCloseTimer.restart();
        }
    }

    function _cleanupIdleSurfaces() {
        var now = Date.now();
        var ld;
        var evictedAny = false;
        for (var name in pill._surfaceLoaders) {
            ld = pill._surfaceLoaders[name];
            if (!ld || !ld.active)
                continue;
            /** Never evict the surface currently open on the pill. */
            if (name === pill.surface) {
                delete pill.closedAt[name];
                continue;
            }
            /** Never evict a running timer — it must persist in the background. */
            if (name === "timer" && ld.item && ld.item.timerState === "running")
                continue;
            /**
             * The tail runs from the close. A loader with no close stamp was
             * activated only to be measured and never opened, so it falls back
             * to when it was last touched.
             */
            var since = pill.closedAt[name] !== undefined ? pill.closedAt[name] : (pill._surfaceLastOpened[name] || 0);
            if (now - since >= pill.unloadTail(name)) {
                ld.active = false;
                evictedAny = true;
            }
        }
        if (evictedAny && typeof gc === "function")
            gc();
        /**
         * The hover media bud stays loaded for as long as a media source exists
         * (playing or paused), even at rest with the bud off-screen. It is the
         * one thing this sweep deliberately leaves alone, because reclaiming it
         * costs more than the widget it frees.
         *
         * The bud is a child of hoverRow, and the pill's hover width is derived
         * from that row's implicitWidth (`hoverW` above), so dropping the bud
         * moves the hover target and re-lays out the row. Rebuilt on the next
         * hover - the Loader is asynchronous, so the build lands a few frames
         * into the morph - that shows up as the pill re-targeting its width and
         * the row re-cutting itself underneath the clock's flight, which is the
         * "clock comes in from the wrong place" hitch, and it lands on the
         * first hover after an idle spell every time and never again until the
         * next one. A Media widget kept for as long as something is loaded, and
         * only while something is loaded, is the cheaper side of that.
         */
    }

    /**
     * Drop every closed surface right now, regardless of how much of its tail is
     * left: the memory saver's manual door (`qs ipc call pill unloadAll`), and the
     * one that matters with the saver off, where the sweep above never fires and
     * a closed surface would otherwise stay resident until restart.
     *
     * It is that same sweep applied with no waiting — same exclusions, so the
     * surface on screen is never touched and a running timer keeps its object
     * tree, since it has to survive in the background. Reopening anything dropped
     * rebuilds it from its loader, exactly as the timed sweep already does.
     *
     * One exclusion the timed sweep does not have: a pending polkit prompt. Its
     * surface can sit loaded but off-screen while the conversation is still open,
     * and it only reopens when the agent pokes the pill again — so an instant drop
     * here could strand an authentication that is still in flight. Waiting out a
     * tail at least gave it its window; a manual clear is not allowed to lose it.
     */
    function unloadClosedSurfaces() {
        var evictedAny = false;
        for (var name in pill._surfaceLoaders) {
            var ld = pill._surfaceLoaders[name];
            if (!ld || !ld.active)
                continue;
            if (name === pill.surface)
                continue;
            if (name === "timer" && ld.item && ld.item.timerState === "running")
                continue;
            if (name === "polkit" && Polkit.pending)
                continue;
            ld.active = false;
            delete pill.closedAt[name];
            evictedAny = true;
        }
        if (evictedAny && typeof gc === "function")
            gc();
    }

    /**
     * The memory saver's out-of-band trigger: `Surfaces.unloadClosed()` (behind
     * the `unloadAll` IPC) fires on every pill at once, so one command clears
     * every monitor's closed surfaces without PillRoot having to walk its
     * per-monitor overlays.
     */
    Connections {
        target: Surfaces
        function onUnloadClosedRequested() { pill.unloadClosedSurfaces() }
    }

    /**
     * Sweep period (ms): the Timers flag, capped at `pillGameSweepSec` (two
     * seconds shipped) while game mode is on so the harsh tail above is actually
     * collected promptly. The floor of one second is the same one the flag
     * already implies on its own.
     */
    readonly property int cleanupSweepMs: {
        const secs = Flags.gameMode ? Math.min(Flags.pillCleanupSec, Flags.pillGameSweepSec) : Flags.pillCleanupSec;
        return Math.max(1, secs) * 1000;
    }

    Timer {
        id: idleCleanupTimer
        interval: pill.cleanupSweepMs
        repeat: true
        running: pill._surfaceCleanupReady
        onTriggered: pill._cleanupIdleSurfaces()
    }

    /**
     * Single source of truth for every morphing surface, keyed by its `surface`
     * string. Each entry owns the surface's target size (a thunk so the geometry
     * it reads registers as a live dep of targetSize) and a thunk resolving the
     * surface item Ame anchors to while it is open (null = Ame falls back to the
     * pill's own hover or wake anchor). `mode`, `targetSize` and `ameSurface` all
     * derive from this, so adding a surface is one entry here plus its Loader —
     * no parallel ternary chains to keep in lockstep.
     *
     * Size thunks go through the surfaceWidth/surfaceHeight/surfaceProp measure
     * helpers, which fall back to a default size while an async loader's item
     * is still building (null) and re-evaluate the moment it lands, so the
     * morph starts immediately and settles on the real measurement.
     */

    /**
     * Descriptor for the common surface shape: fixed width, measured height
     * with a fallback while an async loader is still building, and Ame anchored
     * to the loaded item. Pass `ameTarget: null` for a surface with no anchor
     * (timer). Surfaces that measure their width or size themselves differently
     * (calendar, launcher, mixer…) keep their own entries in the map below.
     */
    function stdSurface(ld, name, w, hPad, fallbackH, ameTarget) {
        const anchor = ameTarget === undefined ? name : ameTarget;
        return {
            size: () => Qt.size(w, surfaceHeight(ld, name, hPad, fallbackH)),
            ame: () => anchor === null ? null : surfaceItem(ld, anchor)
        };
    }

    readonly property var surfaces: ({
        calendar:  { size: () => Qt.size(surfaceWidth(ldCalendar, "calendar", 36 * s, 318 * s), surfaceHeight(ldCalendar, "calendar", 32 * s, 272 * s)), ame: () => surfaceItem(ldCalendar, "calendar") },
        launcher:  { size: () => { surfaceItem(ldLauncher, "launcher"); return Qt.size(launcherW, launcherH); }, ame: () => surfaceItem(ldLauncher, "launcher") },
        clipboard: { size: () => { surfaceItem(ldClip, "clipboard"); return Qt.size(clipboardW, clipboardH); }, ame: () => surfaceItem(ldClip, "clipboard") },
        wallpaper: { size: () => { surfaceItem(ldWall, "wallpaper"); return Qt.size(wallpaperW, wallpaperH); }, ame: () => null },
        power:     { size: () => { surfaceItem(ldPower, "power"); return Qt.size(powerW, powerH); }, ame: () => surfaceItem(ldPower, "power") },
        media:     { size: () => { surfaceItem(ldMedia, "media"); return Qt.size(mediaW, mediaH); }, ame: () => surfaceItem(ldMedia, "media") },
        mixer:     { size: () => Qt.size(93 * Math.max(4, surfaceProp(ldMixer, "mixer", "faderCount", 4)) * s, mixerH), ame: () => surfaceItem(ldMixer, "mixer") },
        link:      { size: () => Qt.size(surfaceProp(ldLink, "link", "desiredW", 330 * s), surfaceHeight(ldLink, "link", 26 * s, 300 * s)), ame: () => surfaceItem(ldLink, "link") },
        battery:   stdSurface(ldBattery, "battery", batteryW, 26 * s, 160 * s),
        settings:  stdSurface(ldSettings, "settings", settingsW, 29 * s, 400 * s),
        keybinds:  stdSurface(ldKeybinds, "keybinds", keybindsW, 29 * s, 420 * s),
        workspaces: stdSurface(ldWorkspaces, "workspaces", workspacesW, 29 * s, 300 * s),
        stash:     stdSurface(ldStash, "stash", stashW, 29 * s, 300 * s),
        spaceapps: stdSurface(ldSpaceapps, "spaceapps", spaceappsW, 29 * s, 300 * s),
        recorder:  stdSurface(ldRecorder, "recorder", recorderW, 33 * s, 300 * s),
        sysmon:    stdSurface(ldSysmon, "sysmon", sysmonW, 33 * s, 420 * s),
        appearance: stdSurface(ldAppearance, "appearance", appearanceW, 29 * s, 400 * s),
        updates:    stdSurface(ldUpdates, "updates", updatesW, 29 * s, 360 * s),
        display:    stdSurface(ldDisplay, "display", displayW, 29 * s, 400 * s),
        input:      stdSurface(ldInput, "input", inputW, 29 * s, 400 * s),
        look:       stdSurface(ldLook, "look", lookW, 29 * s, 400 * s),
        idlelock:   stdSurface(ldIdlelock, "idlelock", idlelockW, 29 * s, 400 * s),
        animation:  stdSurface(ldAnimation, "animation", animationW, 29 * s, 400 * s),
        fontpicker: stdSurface(ldFontpicker, "fontpicker", fontpickerW, 29 * s, 400 * s),
        weather:   stdSurface(ldWeather, "weather", weatherW, 40 * s, 480 * s, null),
        timer:    stdSurface(ldTimer, "timer", timerW, 28 * s, 460 * s, null),
        polkit:    stdSurface(ldPolkit, "polkit", polkitW, 28 * s, 200 * s)
    })

    /**
     * True while the flashing OSD owns the pill: it is not held (pin/peek),
     * game mode is off (volume/brightness ride the bar's own inline chips
     * there), and — for a flash that began at rest — no surface has opened
     * over it. A flash that began while a surface was open still preempts
     * that surface and returns when it finishes; a surface that opens over a
     * flash which began at rest takes the pill straight over instead of
     * parking on the OSD and swallowing the open.
     */
    readonly property bool osdPreempts: osdActive && !held && !Flags.gameMode && !(surfaceOpen && !osd.startedOnSurface)

    /**
     * Drag-to-install state, live only while a file hovers the resting pill.
     * `dragStage` walks hover -> installing -> done, or bad for a
     * non-installable drop.
     */
    property bool dragActive: false
    property string dragName: ""
    property string dragStage: ""

    /**
     * The wallpaper strip's close lands on the hover face on the way down.
     *
     * The strip is opened by keybind or IPC and is by far the widest thing the
     * pill morphs into (720px against the 160px rest pill), so the pointer is
     * normally still sitting wherever the keybind left it and nothing latches
     * the hover face when the strip goes away: the close was a single morph
     * straight from the strip to rest, taken as the `home` transition — the
     * hover face hushed to the clock alone for the whole way down. Holding the
     * pill at hover for one beat first splits that into the two hops the morph
     * is actually tuned for: the strip dissolves into the hover face (`arrive`,
     * the landing a hovered surface close already gets), then the face
     * collapses into the rest pill (`hopHome`) with the clock flying home.
     *
     * Raised only when nothing else would hold the hover up — no pin/peek, no
     * pointer latch, no fullscreen hide, no game mode — and dropped by
     * `wallCloseTimer` once the arrival has settled, so the pointer's own latch
     * still keeps the face up for as long as it is there.
     */
    property bool wallCloseHold: false

    /**
     * Mode ladder: drag-over, OSD, open surface, game, quick-record, toast,
     * hover, rest.
     *
     * The hover branch spells `expanded` out instead of reading it. `expanded`
     * is itself a binding over `surfaceOpen`, and `mode` is re-evaluated the
     * moment `surfaceOpen` changes — one level deeper than `expanded` gets.
     * Closing a surface therefore used to step through a phantom "hover" on the
     * still-stale `expanded`, which set `hoverHop` and pinned the hover face
     * (clock, media bud) at full opacity over the collapsing pill.
     *
     * `wallCloseHold` joins the hover branch deliberately: the wallpaper's
     * staged close is the one landing that is not the pointer's doing. It is
     * raised after the surface is already gone, so the pill parks at hover for
     * one beat and then walks the collapse down to rest (see the property's own
     * note). Spelled out like the rest of the branch rather than read through
     * `expanded`, which is one evaluation behind that same change.
     */
    readonly property string mode: (dragActive ? "dragOver"
        : (osdPreempts ? "osd"
        : (surfaceOpen && surfaces[surface] !== undefined ? surface
        : (Flags.gameMode ? "game"
        : (quickChoosing ? "quickChoose"
        : (quickCounting ? "quickCount"
        : (toastActive && !held ? "toast"
        : ((surfaceOpen || held || hoverLatch || wallCloseHold) ? "hover" : "rest"))))))))

    signal requestSurface(string name)
    signal requestClose()

    readonly property bool keybindsListening: pill.keybindsOpen && ldKeybinds.item !== null && ldKeybinds.item.listening
    readonly property bool wallpaperSearching: pill.wallpaperOpen && ldWall.item !== null && ldWall.item.searching
    /**
     * The recorder's inline source chooser (or its monitor sub-chooser) is
     * covering the action bar. Return/Backspace must drive the chooser, not the
     * bar or the audio faders.
     */
    readonly property bool recorderChooserOpen: pill.recorderOpen && ldRecorder.item !== null && ldRecorder.item.chooserOpen
    /**
     * Hover-face keyboard focus: left/right walks the interactive targets of
     * the expanded pill (media bud, minimized tray, tray icons, clock); Enter
     * activates the focused target. The tray and the minimized row keep their
     * own per-icon focus while the ring sits on them.
     */
    property int faceFocus: -1

    /**
     * Child-widget aliases for the nav module (Nav.qml), which drives the
     * quick-record chooser and the hover face's per-icon rows through the host.
     * The hover-face widgets live in HoverFace.qml, so the aliases reach
     * through the face instance.
     */
    property alias quickChooserItem: quickChooser
    property alias minimizedRow: hoverFace.minimizedRow
    property alias trayRow: hoverFace.trayRow

    /**
     * Hover faces in keyboard order. Kept here rather than on Nav because both
     * Nav and HoverFace's focus rings read it, and a second copy would drift.
     */
    readonly property var faceTargets: {
        var out = [];
        if (hasMedia) out.push("media");
        if (minimizedRow.count > 0) out.push("minimized");
        if (SystemTray.items.values.length > 0) out.push("tray");
        out.push("clock");
        return out;
    }
    readonly property int faceCount: faceTargets.length

    /** Keyboard routing + hover-face navigation, extracted to its own file. */
    Nav {
        id: navHost
        host: pill
    }

    /**
     * Thin forwards to the nav module. PillRoot and the shell call these on
     * the pill; all real routing lives in Nav.qml.
     */
    function openCalendarAt(date) { return navHost.openCalendarAt(date); }
    function mixerStep(deltaPct) { return navHost.mixerStep(deltaPct); }
    function mixerFocusMove(dir) { return navHost.mixerFocusMove(dir); }
    function recorderStep(deltaPct) { return navHost.recorderStep(deltaPct); }
    function rowNavSurface() { return navHost.rowNavSurface(); }
    function settingsMove(dir) { return navHost.settingsMove(dir); }
    function settingsAdjust(dir) { return navHost.settingsAdjust(dir); }
    function settingsActivate() { return navHost.settingsActivate(); }
    function keybindsMove(dir) { return navHost.keybindsMove(dir); }
    function keybindsActivate() { return navHost.keybindsActivate(); }
    function quickChooseSource(kind) { return navHost.quickChooseSource(kind); }
    function quickPickMonitor(name) { return navHost.quickPickMonitor(name); }
    function linkBack() { return navHost.linkBack(); }
    function surfaceBack() { return navHost.surfaceBack(); }
    function keybindsBack() { return navHost.keybindsBack(); }
    function wallpaperMove(dir) { return navHost.wallpaperMove(dir); }
    function wallpaperActivate() { return navHost.wallpaperActivate(); }
    function wallpaperHoldPress() { return navHost.wallpaperHoldPress(); }
    function wallpaperHoldCancel() { return navHost.wallpaperHoldCancel(); }
    function wallpaperType(ch) { return navHost.wallpaperType(ch); }
    function powerMove(dir) { return navHost.powerMove(dir); }
    function powerPress() { return navHost.powerPress(); }
    function powerRelease() { return navHost.powerRelease(); }
    function clipboardMove(delta) { return navHost.clipboardMove(delta); }
    function clipboardActivate() { return navHost.clipboardActivate(); }
    function fontpickerMove(dir) { return navHost.fontpickerMove(dir); }
    function fontpickerActivate() { return navHost.fontpickerActivate(); }
    function timerBack() { return navHost.timerBack(); }
    function timerActivate() { return navHost.timerActivate(); }
    function timerReset() { return navHost.timerReset(); }
    function launcherMove(delta) { return navHost.launcherMove(delta); }
    function launcherActivate() { return navHost.launcherActivate(); }
    function recorderPress() { return navHost.recorderPress(); }
    function workspacesMove(dir) { return navHost.workspacesMove(dir); }
    function workspacesActivate() { return navHost.workspacesActivate(); }
    function stashMove(dir) { return navHost.stashMove(dir); }
    function stashActivate() { return navHost.stashActivate(); }
    function spaceappsMove(dir) { return navHost.spaceappsMove(dir); }
    function spaceappsActivate() { return navHost.spaceappsActivate(); }
    function calendarMove(axis, dir) { return navHost.calendarMove(axis, dir); }
    function calendarActivate() { return navHost.calendarActivate(); }
    function linkMove(dir) { return navHost.linkMove(dir); }
    function linkActivate() { return navHost.linkActivate(); }
    function linkAdjust(dir) { return navHost.linkAdjust(dir); }
    function recorderChooserMove(dir) { return navHost.recorderChooserMove(dir); }
    function recorderChooserActivate() { return navHost.recorderChooserActivate(); }
    function recorderChooserBack() { return navHost.recorderChooserBack(); }
    function quickChooseMove(dir) { return navHost.quickChooseMove(dir); }
    function quickChooseActivate() { return navHost.quickChooseActivate(); }
    function quickChooseBack() { return navHost.quickChooseBack(); }
    function faceMove(dir) { return navHost.faceMove(dir); }
    function faceActivate() { return navHost.faceActivate(); }
    function faceBack() { return navHost.faceBack(); }
    function focusSearch() { return navHost.focusSearch(); }
    function navUp() { return navHost.navUp(); }
    function navDown() { return navHost.navDown(); }
    function navLeft() { return navHost.navLeft(); }
    function navRight() { return navHost.navRight(); }
    function vimBack() { return navHost.vimBack(); }
    function vimEnter() { return navHost.vimEnter(); }

    /**
     * The item of the surface that most recently closed, kept while it is
     * still dissolving so the hover face can hold its entrance until the
     * dissolve clears (see `closingOpacity`). Advances whenever the `surface`
     * string changes: a close latches the closing item, an open (or any other
     * change) releases it.
     */
    property var closingSurface: null

    /** The previous `surface` value, used to pick the closing loader. */
    property string prevSurface: ""

    onSurfaceChanged: {
        if (pill.surface.length === 0 && pill.prevSurface.length > 0) {
            const ld = pill._surfaceLoaders[pill.prevSurface];
            pill.closingSurface = ld ? ld.item : null;
        } else {
            pill.closingSurface = null;
        }
        /**
         * Start the memory saver's tail for whatever stopped being open — both
         * a plain close and a direct surface-to-surface swap.
         */
        if (pill.prevSurface.length > 0 && pill.prevSurface !== pill.surface)
            pill.scheduleUnload(pill.prevSurface);
        pill.prevSurface = pill.surface;
        if (pill.surface.length > 0 && pill.surfaces[pill.surface] !== undefined)
            pill.activateSurfaceNow(pill.surface);
    }

    /**
     * How present the dissolving surface is: 1 while it is fully visible,
     * animating down to 0 with its close fade. 0 with no surface closing. The
     * hover face reads this so its entrance on a close is an exact crossfade
     * against the dissolving surface instead of popping over it — for surfaces
     * whose close barely moves the pill (the media card) the old morphCloseness
     * gate alone was already satisfied the instant the close began, so the
     * hover clock and media bud flashed over the still-visible card.
     *
     * Read from the surface's `presence`, its dissolve progress, rather than
     * its `opacity`: the surface's root opacity is dropped once its close layer
     * is up, so it is no longer the value on screen (see PillSurface).
     *
     * Pushed from the item's own presence change signal rather than read live
     * in a binding: a read through the `closingSurface` var is not a
     * subscription, so the value only refreshed when `morphCloseness` happened
     * to move — on a close that barely moves the pill the crossfade froze on
     * its first frame and the hover face then arrived at full strength.
     */
    property real closingOpacity: 0

    function _syncClosingOpacity() {
        const s = pill.closingSurface;
        pill.closingOpacity = (s && typeof s.presence === "number") ? s.presence : 0;
    }

    onClosingSurfaceChanged: _syncClosingOpacity()

    Connections {
        target: pill.closingSurface
        ignoreUnknownSignals: true
        function onPresenceChanged() { pill._syncClosingOpacity(); }
    }

    onSurfaceOpenChanged: if (surfaceOpen) {
        pinned = false;
        if (quickHere && ScreenRec.quickChoosing) {
            ScreenRec.quickChoosing = false;
            ScreenRec.quickScreenChoosing = false;
        }
        /**
         * A flash that was already running when the surface opened is over:
         * the surface owns the pill now, and the flash must not linger to
         * pop back in over the surface when it closes. A flash that began
         * over the open surface keeps its deliberate preempt and is
         * untouched.
         */
        if (!osd.startedOnSurface)
            osd.dismissAll();
    }

    QtObject {
        id: clock
        readonly property var loc: Qt.locale("en_US")
        property var now: new Date()

        readonly property string timeFormat: (Flags.time12h ? "h:mm AP" : "HH:mm") + (Flags.clockSeconds ? ":ss" : "")
        readonly property string hhmm: Flags.time12h
            ? Qt.formatTime(now, timeFormat).replace(" AM", "").replace(" PM", "")
            : Qt.formatTime(now, timeFormat)
        readonly property string date: loc.toString(now, "ddd d MMM")
    }

    /**
     * Drives the pill's clock from an AlignedTimer instead of a Quickshell
     * SystemClock. A SystemClock schedules one delayed tick per interval, and
     * that single one-shot can be dropped while the session is locked (the
     * compositor stops frame-driven updates), leaving the pill's time frozen
     * after unlock. An AlignedTimer re-reads the wall clock on every fire, so
     * the time self-heals the instant the event loop runs again, and it arms
     * itself for just past the next whole second, so the pill never trails the
     * real clock by the phase a bare repeating Timer started with.
     */
    AlignedTimer {
        period: 1000
        onTick: (date) => clock.now = date
    }

    property real morphRadius: (mode === "rest" || mode === "hover" || mode === "game") ? restCorner : openCorner

    /**
     * Target geometry for the non-surface morph modes. Surface sizes come from
     * the `surfaces` descriptor; these three are the pill's own modes that have no
     * surface item. Thunks so the properties they read register as live deps of
     * targetSize.
     */
    readonly property var modeSize: ({
        osd:   () => Qt.size(osd.desiredW, osd.desiredH),
        toast: () => Qt.size(toastW, toastLoader.item ? toastLoader.item.implicitHeight + 24 * s : restH),
        hover: () => Qt.size(hoverW, hoverH),
        quickChoose: () => Qt.size(quickChooseW, quickChooseH),
        quickCount:  () => Qt.size(quickCountW, quickCountH),
        dragOver:    () => Qt.size(dragOverW, dragOverH),
        game:        () => Qt.size(gameW, gameH)
    })

    readonly property size targetSize: {
        const sf = surfaces[mode];
        if (sf)
            return sf.size();
        const f = modeSize[mode];
        return f ? f() : Qt.size(Math.max(restW, restRow.implicitWidth + 36 * s), restH);
    }
    readonly property real targetW: targetSize.width
    readonly property real targetH: targetSize.height

    width: targetW
    height: targetH

    /**
     * How settled the pill is into its target geometry: 0 while the morph is far
     * away, 1 once it arrives. Content opacities key off this, not their own
     * timers, so a surface fades in as the pill reaches full size, never over a
     * half-grown pill.
     */
    readonly property real morphCloseness: {
        const d = Math.max(Math.abs(width - targetW), Math.abs(height - targetH));
        return 1 - Math.min(1, d / (110 * s));
    }
    /**
     * How present the hover face's content is: the clock, media bud and tray
     * render at full strength whenever the pill is in hover mode, no matter how
     * far the morph has travelled. That includes the rest-to-hover hop (via
     * hoverHop) and a menu closing back into the pill (surface-to-hover) - the
     * media card returns the moment the close starts instead of waiting for the
     * pill to finish shrinking. Only non-hover modes gate content on the morph,
     * so surfaces still fade in as the pill grows to their size.
     */
    readonly property real contentMorph: {
        if (mode === "hover")
            return 1;
        return morphCloseness;
    }

    /**
     * Gate the soul bead until the hover morph has arrived and its icons exist.
     * Fire it earlier and the bead aims at anchors that aren't laid out yet.
     * Latched so small width changes inside hover (workspace dot growing, tray
     * icons appearing) don't flicker the bead off.
     */
    property bool hoverSoulGate: false
    readonly property bool hoverArrived: mode === "hover" && morphCloseness > 0.55
    onHoverArrivedChanged: if (hoverArrived) hoverSoulGate = true

    /**
     * Rest and hover sit a few dozen pixels apart, so the 420ms morph is nearly
     * all settle tail on that hop and reads sluggish. Both endpoints in the
     * rest/hover pair get the shorter glide; every real surface morph keeps the
     * full duration.
     */
    property string lastMode: "rest"

    /**
     * How the clock crosses the current mode change: the one classification
     * every clock/hover gate switches on. Set once per change from
     * `clockTransitionFor` before `lastMode` is overwritten, so the gates read
     * *what kind of move this is* instead of each re-deriving it from the mode
     * pair. Seven partially-overlapping predicates doing that by hand is what
     * took the clock off the screen for most of a close: each one agreed the
     * hover face was up (or not) by a different rule, and none of them noticed
     * that the rest clock was being held back by `clockHandoff` the whole way.
     */
    property string clockTransition: "idle"

    /**
     * The transition table: (to, from) in, one name out.
     *
     *   grow     rest  → hover   the clock grows into the hover face
     *   hopHome  hover → rest    and flies back down into the rest clock
     *   nudge    any   → same    a mode-change notification, not a move: the
     *                            geometry re-targets on the short glide
     *   arrive   *     → hover   the pill lands at hover after shrinking out of
     *                            an open surface: the face crossfades in against
     *                            the dissolving surface and rides the settle
     *   home     surface → rest  the same, all the way down: there is no hover
     *                            face to arrive at, so the face is kept up for
     *                            the clock alone and the clock flies into the
     *                            rest clock (see closeToRest)
     *   flash    anything else   a surface opens, or an OSD/toast/quick-record
     *                            panel appears or vanishes: nothing collapses,
     *                            so there is no flight for a clock to make and
     *                            the face drops on the fast fade
     *
     * Tested against `surfaces` rather than "not hover/rest" only for `home`: a
     * hover landing out of an OSD or a toast is a real arrival and has always
     * been treated as one, while a landing at rest out of one has no collapse
     * for a clock to fly home through.
     */
    function clockTransitionFor(to, from) {
        if (to === from)
            return (to === "hover" || to === "rest") ? "nudge" : "idle";
        if (to === "hover" && from === "rest")
            return "grow";
        if (to === "rest" && from === "hover")
            return "hopHome";
        if (to === "hover")
            return "arrive";
        if (to === "rest" && surfaces[from] !== undefined)
            return "home";
        return "flash";
    }

    property bool hoverHop: false

    /**
     * True when the pill entered hover mode by shrinking from an open surface
     * (or OSD/toast) rather than growing from rest. HoverFace reads this to
     * fade its content in with the pill's settle, so closing a surface never
     * flashes the hover face over the dissolving surface. Recomputed on every
     * mode change.
     */
    property bool closeArrive: false

    /**
     * The same close, but with the pill going all the way down to rest: a
     * surface closed without the pointer latching the hover face back up — the
     * launcher on its way out (`dismissHover`), a surface closed by key or by
     * IPC. There is no hover face to arrive at, so the face is kept up for the
     * clock alone and the clock flies into the rest clock exactly as it does on
     * a hover→rest collapse. HoverFace reads this to hush everything but the
     * clock, and treats it as an arrival (see its `arrivingClose`).
     *
     * Without it the face dropped on the 40ms fade while the pill still had a
     * full collapse to travel, and `clockHandoff` — which is 1 for as long as
     * the pill is taller than hover height — held the rest clock at 0 for that
     * whole descent. Neither clock was then drawn: the hover clock went out with
     * the face and the rest clock arrived only in the last pixel, so the clock
     * vanished at the hover spot and popped in at the rest spot.
     */
    property bool closeToRest: false

    onModeChanged: {
        /**
         * Keep the cava capture only while the bars can actually render:
         * at rest with auto-hide on the pill is retracted off-screen, so the
         * capture would feed an invisible visualizer.
         */
        Cava.pillWanted = mode === "rest" && !Flags.autoHide;
        /** Touch the last-opened timestamp so the idle cleaner sees recent use. */
        if (pill.surfaces[mode] !== undefined)
            pill._surfaceLastOpened[mode] = Date.now();
        /** Hovering is the only way to see the bud, so clear the reclaim on the way in. */
        if (mode === "hover")
            mediaBudIdle = false;
        /** Classified once, here, before lastMode is overwritten. */
        clockTransition = clockTransitionFor(mode, lastMode);
        /** The two rest↔hover hops (plus a same-mode notification) take the short glide. */
        hoverHop = clockTransition === "grow" || clockTransition === "hopHome" || clockTransition === "nudge";
        /** Hover reached by shrinking out of an open surface, not by growing from rest. */
        closeArrive = clockTransition === "arrive";
        /** Landing at rest out of an open surface: the clock flies home alone. */
        closeToRest = clockTransition === "home";
        lastMode = mode;
        if (mode !== "hover") {
            hoverSoulGate = false;
            soulTarget = "";
            hoverFace.calendarStrip.hoveredIndex = -1;
            faceFocus = -1;
        }
    }
    onHoverSoulGateChanged: if (hoverSoulGate) kanjiFlashAnim.restart()

    /**
     * Toggling auto-hide at rest never changes `mode`, so re-evaluate the
     * capture here too: turning it on must stop the invisible bars, turning
     * it off must wake them.
     */
    Connections {
        target: Flags
        function onAutoHideChanged() {
            Cava.pillWanted = pill.mode === "rest" && !Flags.autoHide;
        }
    }

    Component.onCompleted: {
        Cava.pillWanted = mode === "rest" && !Flags.autoHide;
        /** Loaders register themselves by name, so the map is complete by now. */
        pill._surfaceCleanupReady = true;
    }

    property string soulTarget: ""

    property real kanjiFlash: 0

    SequentialAnimation {
        id: kanjiFlashAnim
        NumberAnimation { target: pill; property: "kanjiFlash"; to: 1; duration: 90; easing.type: Easing.OutCubic }
        NumberAnimation { target: pill; property: "kanjiFlash"; to: 0; duration: 320; easing.type: Easing.OutCubic }
    }

    Behavior on width { NumberAnimation { duration: Flags.reduceMotion ? 0 : (pill.hoverHop ? Motion.glide : Motion.morph); easing.type: Motion.easeMorph; easing.bezierCurve: Motion.morphCurve } }
    Behavior on height { NumberAnimation { duration: Flags.reduceMotion ? 0 : (pill.hoverHop ? Motion.glide : Motion.morph); easing.type: Motion.easeMorph; easing.bezierCurve: Motion.morphCurve } }
    Behavior on morphRadius { NumberAnimation { duration: Flags.reduceMotion ? 0 : (pill.hoverHop ? Motion.glide : Motion.morph); easing.type: Motion.easeMorph; easing.bezierCurve: Motion.morphCurve } }

    Item {
        id: pillSurface

        anchors.fill: parent

        property int cornerSize: pill.morphRadius

        /**
         * Shared pill surface colors.
         *
         * Colors stay unmodified here because opacity is applied
         * once to the complete surface stack.
         */
        readonly property color surfaceTop: Theme.cardTop
        readonly property color surfaceBottom: Theme.cardBot

        /**
         * Notch <-> pill morph, driven by the pill's notchProgress (1 = notch
         * look). The ears retract into the body while the top corners round,
         * overlapping through the middle so the rounding corner absorbs the
         * shrinking ear - one wave that runs the full transition with no dead
         * time at either end. Mirrored when entering notch.
         */
        readonly property real earRise: {
            var t = Math.max(0, Math.min(1, (pill.notchProgress - 0.4) / 0.6));
            return t * t * (3 - 2 * t);
        }
        readonly property real cornerRound: {
            var t = Math.max(0, Math.min(1, (0.7 - pill.notchProgress) / 0.7));
            return t * t * (3 - 2 * t);
        }

        /**
         * Complete surface opacity.
         *
         * Applies consistently to body, media bleed, and ears.
         */
        opacity: Flags.pillOpacity


        /**
         * Media/content layer.
         *
         * Anything placed here can bleed into the notch ears.
         * The body and ears provide the final surface treatment.
         */
        Item {
            id: contentLayer
            anchors.fill: parent
            z: 0
        }

        /**
         * Ambient aura: the now-playing cover decoded tiny, saturated and
         * blurred, stretched just past the pill so its dominant colour bleeds
         * into the desktop around the rest pill, and its colour also tints the
         * body's shadow. Rest-only, and only while a track with art is loaded;
         * the blur layer exists only while the aura is visible, so it costs
         * nothing hidden or while another mode owns the pill. Sits behind the
         * body and ears, so an unmoved pill is untouched by it.
         *
         * Follows the media backdrop mode: `bleed` runs it at its intended
         * strength, `wash` keeps it much fainter, and `none` turns the ambient
         * aura off entirely (the shadow stays plain black). Appearance layers
         * its own switches on top — the aura can be turned off outright, its
         * strength scaled against whatever the mode's base is, and the shadow
         * tint dropped while the aura itself stays.
         */
        Item {
            id: aura
            anchors.fill: parent
            anchors.margins: -auraPad
            z: -1

            readonly property real auraPad: 22 * pill.s
            readonly property bool bleedMode: Flags.mediaStyle === "bleed"
            readonly property bool washMode: Flags.mediaStyle === "wash"
            /** The switch on, a backdrop mode and art: the aura may run at all. */
            readonly property bool enabled: Flags.auraOn && Flags.mediaStyle !== "none"
                && Players.has && Players.artUrl.length > 0
            /** Enabled *and* at rest: the aura is drawn and the shadow tinted. */
            readonly property bool active: enabled && pill.mode === "rest"

            /** Peak opacity: the mode's base (full on bleed, a whisper on wash) scaled by the user's strength. */
            readonly property real strength: (bleedMode ? 0.32 : (washMode ? 0.18 : 0)) * Flags.auraStrength

            /** Dominant cover colour from ImageMagick, empty until it lands (or with none / no art). */
            property string artHex: ""
            readonly property color artColor: artHex.length > 0 ? artHex : "#000000"
            /**
             * The tint the body shadow borrows: the cover colour pulled most of
             * the way to black so the shadow reads as a dark cast of the art.
             * Plain black whenever the aura is off, so an unmoved or non-rest
             * pill keeps its original shadow.
             */
            readonly property color shadowTint: (active && Flags.auraShadow && artHex.length > 0)
                ? Theme.mix("#000000", artColor, bleedMode ? 0.5 : (washMode ? 0.3 : 0))
                : "#000000"

            opacity: active ? strength * (Players.playing ? 1 : 0.55) : 0
            visible: opacity > 0.01
            Behavior on opacity {
                NumberAnimation {
                    duration: Motion.morph
                    easing.type: Motion.easeMorph
                    easing.bezierCurve: Motion.morphCurve
                }
            }

            /**
             * Dominant cover colour for the shadow tint. ImageMagick is already
             * a shell dependency (wallpaper and clipboard thumbs), and a 1x1
             * resize gives the cover's average, which reads as its dominant
             * tone. Skipped entirely on `none` or with no art, so no process
             * spawns for a feature that is off.
             */
            function refreshArtColor() {
                if (!enabled || !Players.artUrl || Players.artUrl.length === 0) {
                    artColorProc.running = false;
                    aura.artHex = "";
                    return;
                }
                artColorProc.running = false;
                artColorProc.command = ["sh", "-c",
                    "magick \"$1\" -resize 1x1 -format '%[hex:p{0,0}]' info:",
                    "sh", Players.artUrl];
                artColorProc.running = true;
            }
            /** Keyed to `enabled`, not `active`, so hover/rest hops don't respawn magick. */
            onEnabledChanged: refreshArtColor()
            Component.onCompleted: refreshArtColor()

            Process {
                id: artColorProc
                stdout: StdioCollector {
                    onStreamFinished: {
                        var hex = String(this.text || "").trim();
                        aura.artHex = /^[0-9a-fA-F]{6}$/.test(hex) ? ("#" + hex.toLowerCase()) : "";
                    }
                }
            }

            Image {
                anchors.fill: parent
                source: Players.artUrl
                onSourceChanged: aura.refreshArtColor()
                sourceSize: Qt.size(32, 32)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                retainWhileLoading: true
                cache: String(source).indexOf("file:") !== 0
                visible: status === Image.Ready

                /**
                 * Layer up for as long as the aura can show at all, not just
                 * while it is on screen. Tearing the blur down and rebuilding it
                 * every time the pill changed face — a workspace OSD flashing,
                 * a hover, a toast — is what made the pill flash as it morphed.
                 */
                /** Off in lite mode: the aura's tint and shadow stay, its blur does not. */
                layer.enabled: aura.enabled && !Flags.liteMode
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 64
                    blur: 1.0
                    /** The heavy blur averages toward a flat colour field; a little saturation keeps it from reading as grey. */
                    saturation: 0.6
                }
            }
        }

        /**
         * Left notch ear border.
         */
        RoundCorner {
            visible: pillSurface.earRise > 0.01
            opacity: pillSurface.earRise

            anchors.right: body.left
            anchors.top: body.top
            anchors.rightMargin: -1

            /** Shrink the radius instead of scaling so the arc keeps its shape as it deflates into the corner. */
            size: (pill.morphRadius + Flags.notchFlare) * pillSurface.earRise
            corner: RoundCorner.CornerEnum.TopRight
            color: Theme.material ? pillSurface.surfaceTop : Theme.border
            z: 1
        }

        /**
         * Left notch ear fill.
         *
         * Transparent so media/content can bleed through in washi style;
         * matches the pill surface in material style.
         */
        RoundCorner {
            visible: pillSurface.earRise > 0.01
            opacity: pillSurface.earRise

            anchors.right: body.left
            anchors.top: body.top
            anchors.rightMargin: -1

            size: pill.morphRadius * pillSurface.earRise
            corner: RoundCorner.CornerEnum.TopRight
            color: Theme.material ? pillSurface.surfaceTop : "transparent"
            z: 1
        }

        /**
         * Right notch ear border.
         */
        RoundCorner {
            visible: pillSurface.earRise > 0.01
            opacity: pillSurface.earRise

            anchors.left: body.right
            anchors.top: body.top
            anchors.leftMargin: -1

            size: (pill.morphRadius + Flags.notchFlare) * pillSurface.earRise
            corner: RoundCorner.CornerEnum.TopLeft
            color: Theme.material ? pillSurface.surfaceTop : Theme.border
            z: 1
        }

        /**
         * Right notch ear fill.
         *
         * Transparent so media/content can bleed through in washi style;
         * matches the pill surface in material style.
         */
        RoundCorner {
            visible: pillSurface.earRise > 0.01
            opacity: pillSurface.earRise

            anchors.left: body.right
            anchors.top: body.top
            anchors.leftMargin: -1

            size: pill.morphRadius * pillSurface.earRise
            corner: RoundCorner.CornerEnum.TopLeft
            color: Theme.material ? pillSurface.surfaceTop : "transparent"
            z: 1
        }

        Rectangle {
            id: body
            anchors.fill: parent
            z: 2
            property real gameFlat: pill.mode === "game" ? 1 : 0

            Behavior on gameFlat {
                NumberAnimation {
                    duration: Motion.morph
                    easing.type: Motion.easeMorph
                    easing.bezierCurve: Motion.morphCurve
                }
            }

            radius: pill.morphRadius
            topLeftRadius: pill.morphRadius * pillSurface.cornerRound * (1 - gameFlat)
            topRightRadius: pill.morphRadius * pillSurface.cornerRound * (1 - gameFlat)
            bottomLeftRadius: pill.morphRadius * (1 - gameFlat)
            bottomRightRadius: pill.morphRadius * (1 - gameFlat)

            border.width: Theme.pillBorderWidth
            border.color: Theme.border
            Behavior on border.width {
                enabled: Style.transitioning
                NumberAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
            }
            Behavior on border.color {
                enabled: Style.transitioning
                ColorAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
            }

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: pillSurface.surfaceTop
                    Behavior on color {
                        enabled: Style.transitioning
                        ColorAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
                    }
                }
                GradientStop {
                    position: 1.0
                    color: pillSurface.surfaceBottom
                    Behavior on color {
                        enabled: Style.transitioning
                        ColorAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
                    }
                }
            }

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                /**
                 * The shadow rides notchProgress: in notch mode it deepens into
                 * an iOS Dynamic Island-style glow (softer, wider, dropping
                 * further) so the bar reads as floating over the screen; the
                 * rounded-pill look keeps its original subtle shadow.
                 *
                 * Its colour follows the ambient aura: while a cover is playing
                 * the shadow takes a dark cast of the art's dominant colour
                 * (stronger on `bleed`, faint on `wash`), and plain black while
                 * the aura is off.
                 */
                shadowColor: Qt.rgba(aura.shadowTint.r, aura.shadowTint.g, aura.shadowTint.b,
                    Theme.pillShadowOpacity + 0.25 * pill.notchProgress)
                Behavior on shadowColor {
                    ColorAnimation { duration: Motion.morph; easing.type: Motion.easeStandard }
                }
                shadowBlur: Theme.pillShadowBlur + 0.4 * pill.notchProgress
                Behavior on shadowBlur {
                    enabled: Style.transitioning
                    NumberAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
                }
                shadowVerticalOffset: (Theme.pillShadowOffset + 2 * pill.notchProgress) * pill.s
                Behavior on shadowVerticalOffset {
                    enabled: Style.transitioning
                    NumberAnimation { duration: Style.transitionDuration; easing.type: Easing.InOutCubic }
                }
            }

            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: 1
                anchors.leftMargin: body.radius * 0.6
                anchors.rightMargin: body.radius * 0.6
                height: 1
                color: Theme.sheen
            }
        }
    }

    /**
     * Rest anchor for Ame: the 時 kanji centre. The idle outline condenses into
     * the bead here before it moves.
     */
    readonly property point wakePoint: {
        void pill.width;
        void pill.height;
        return restKanji.mapToItem(pill, restKanji.width / 2, restKanji.height / 2);
    }

    /**
     * Bead target while hovered. soulTarget is a sticky key written by the hover
     * sources: the bead parks on the last focused icon and glides to the next, so
     * crossing a gap between targets doesn't snap it back. With no target it
     * rests below the hover strip's highlighted next-day (or under the hovered
     * day). Pill geometry is voided so the anchor follows the hover morph,
     * the point stays live.
     */
    readonly property point soulPoint: {
        void pill.width;
        void pill.height;
        const drop = 12 * pill.s;
        if (soulTarget === "wifi")
            return wifiIcon.mapToItem(pill, wifiIcon.width / 2, wifiIcon.height + drop * 0.55);
        if (soulTarget === "battery")
            return batteryIcon.mapToItem(pill, batteryIcon.width / 2, batteryIcon.height + drop * 0.55);
        if (soulTarget === "inbox")
            return inboxIcon.mapToItem(pill, inboxIcon.width / 2, inboxIcon.height + drop * 0.55);
        if (soulTarget === "mixer")
            return mixerIcon.mapToItem(pill, mixerIcon.width / 2, mixerIcon.height + drop * 0.55);
        if (soulTarget === "power")
            return powerIcon.mapToItem(pill, powerIcon.width / 2, powerIcon.height + drop * 0.55);
        if (soulTarget === "settings")
            return settingsIcon.mapToItem(pill, settingsIcon.width / 2, settingsIcon.height + drop * 0.55);
        if (soulTarget === "recorder")
            return recorderIcon.mapToItem(pill, recorderIcon.width / 2, recorderIcon.height + drop * 0.55);
        if (soulTarget === "sysmon")
            return sysmonIcon.mapToItem(pill, sysmonIcon.width / 2, sysmonIcon.height + drop * 0.55);
        /**
         * Calendar strip or no focused target: rest under the strip's
         * highlighted next-day (or under the hovered day, tracked by
         * CalendarStyle's ameAnchor).
         */
        return hoverFace.calendarStrip.mapToItem(pill, hoverFace.calendarStrip.ameAnchor.x, hoverFace.calendarStrip.ameAnchor.y);
    }

    /**
     * Which open surface owns Ame's anchor. Each surface exports its own
     * `ameForm`/`amePoint`; the pill picks the open surface's `ame` from the
     * descriptor and maps it. Null = nothing open (or a surface with no anchor,
     * e.g. wallpaper), so Ame falls back to the pill's own hover/wake anchor.
     */
    /**
     * While the OSD preempts the surface, the bead goes quiet (form "off")
     * instead of parking at the squished surface anchor inside the OSD-sized
     * body.
     */
    readonly property var ameSurface: (surfaceOpen && pill.mode !== "osd" && surfaces[surface] !== undefined)
        ? surfaces[surface].ame() : null

    Ame {
        id: ame
        anchors.fill: parent
        /**
         * Above the surface loaders so the caret/bead isn't hidden under opaque
         * surface content (the polkit prompt's field capsule), but below the
         * body so it keeps the body's translucency like every other element.
         */
        z: 1
        s: pill.s
        materialMediaMarker: Theme.material && pill.surfaceOpen && pill.surface === "media"
        heat: (pill.powerOpen && ldPower.item) ? ldPower.item.holdProgress : 0
        wake: pill.wakePoint
        wickDir: pill.powerOpen ? 1 : -1
        form: pill.ameSurface ? pill.ameSurface.ameForm
            : (pill.mode === "hover" && pill.hoverSoulGate ? "soul" : "off")
        point: pill.ameSurface
            ? Qt.point(pill.ameSurface.x + pill.ameSurface.amePoint.x,
                       pill.ameSurface.y + pill.ameSurface.amePoint.y)
            : (pill.mode === "hover" ? pill.soulPoint : pill.wakePoint)
    }

    /**
     * No input pad: the media bud lives inside the hover row's bounds, so the
     * mask never needs to extend past the pill. (The old expression read a
     * nonexistent `budR`; while `shown` was an undeclared property it short-
     * circuited to 0, but once Media gained a real `shown` it evaluated
     * `undefined + 2*s` = NaN, which collapsed the window mask and killed all
     * hover input on the pill.) pill.hovered is fed by the window-level
     * HoverHandler in PillOverlay: pointer events only exist inside the input
     * mask, so "window hovered" means "pointer over the pill (or bud)" — except
     * while a surface has grown that mask to the whole screen (see pillHovered
     * below).
     */
    readonly property real inputPadRight: 0

    /**
     * Collapse to rest and stay collapsed until the pointer leaves the pill.
     * Called by the launcher as it exits: the launcher is normally opened from
     * the hover face, so the pointer is sitting on the pill when the surface
     * closes and would immediately latch the hover face back up — the clock,
     * media bud, tray and dates reappearing over the app that was just
     * launched. The latch is dropped here and the suppression is lifted by the
     * first pointer leave, so hovering works again the moment the pointer makes
     * a fresh entry.
     */
    function dismissHover() {
        hoverDismissed = hovered;
        hoverLatch = false;
        settleWaited = false;
        graceTimer.stop();
    }

    onHoveredChanged: {
        if (hovered) {
            if (hoverDismissed)
                return;
            hoverLatch = true;
            settleWaited = false;
            graceTimer.stop();
        } else {
            hoverDismissed = false;
            graceTimer.restart();
        }
    }

    /**
     * Hover over the pill's own rect. `hovered` normally comes from the
     * window-level handler in PillOverlay, because a retracted pill has to wake
     * from a hover on the mask band above it — a region this item's own rect
     * never covers. An open surface grows that mask to the whole screen though,
     * and there "window hovered" only means "the pointer is somewhere on this
     * monitor", which latched hover on every open and dropped the pill back
     * into hover mode (clock, media bud) for a beat after the surface closed.
     * The overlay reads this flag to disambiguate that case.
     */
    readonly property alias pillHovered: pillHover.hovered

    HoverHandler { id: pillHover }

    /**
     * Set once per hover when the collapse has already waited a grace for the
     * morph to land, so that wait happens at most once. Restarting for as long
     * as morphCloseness stays under 0.95 reads as a tidy "don't reverse
     * mid-flight" guard, but morphCloseness measures the pill against a target
     * hover mode itself keeps moving - the hover row is still laying out its
     * tray, bud and dates on the first hover after a while, and every relayout
     * moves hoverW. The timer could therefore restart for good and the pill
     * never collapsed at all, leaving the hover clock up over a pill that had
     * long since finished growing. Bounded, the worst case is a collapse that
     * starts one grace early; unbounded, the worst case is one that never
     * starts.
     */
    property bool settleWaited: false

    Timer {
        id: graceTimer
        interval: Math.max(0, Flags.pillHoverGraceMs)
        onTriggered: {
            if (!settleWaited && pill.morphCloseness < 0.95) {
                settleWaited = true;
                graceTimer.restart();
                return;
            }
            pill.hoverLatch = false;
        }
    }

    /**
     * One-beat hold for the wallpaper's staged close (see `wallCloseHold`): long
     * enough for the strip to dissolve and the hover face to arrive, and short
     * of the arrival's full morph so the descent flows out of it rather than the
     * pill stopping dead on hover geometry before dropping.
     */
    Timer {
        id: wallCloseTimer
        interval: Math.max(1, Math.round(Motion.morph * 0.85))
        onTriggered: pill.wallCloseHold = false
    }

    TapHandler {
        enabled: !pill.surfaceOpen
        gesturePolicy: TapHandler.WithinBounds
        onTapped: pill.pinned = !pill.pinned
    }

    /**
     * Game-mode face: the pill docks into a flush top bar carrying only the clock
     * and, when something plays, the current track. Everything else the desktop
     * usually shows is deliberately gone.
     */
    GameBar {
        id: gameBar
        anchors.fill: parent
        s: pill.s
        active: pill.mode === "game"
        morph: pill.morphCloseness
        time: clock.hhmm
        osd: osd
    }

    Item {
        id: rest
        anchors.fill: parent
        /**
         * Fades in as the pill settles — but only after the hover clock has
         * landed. Without the handoff gate the rest content (the visualizer
         * bars, which flip visible the moment mode becomes "rest") would
         * appear mid-collapse and flash ahead of the returning clock; the
         * (1 - clockHandoff) factor keeps the whole rest face hidden until
         * the clock reaches the rest spot, then it arrives with the swap.
         *
         * A surface opening is the one case that must not snap. A surface is
         * built and laid out over the first frames of its first open — the
         * loader's item exists but reports no implicit height until its content
         * has laid out, so the size thunks fall back to a guessed height and the
         * pill sits still until the real one arrives (see the measure helpers).
         * Snapping on the mode change hid this face on that very frame and left
         * the pill hollow: the clock gone, nothing behind it, until the surface
         * finally faded in and the pill grew into it. Handing over on the
         * surface's own arrival curve — the same morphCloseness it is revealed
         * by — keeps the clock on screen until there is something to hand over
         * to, and hands over exactly as fast as the surface arrives.
         */
        opacity: pill.surfaceOpen ? Math.max(0, 1 - Math.pow(pill.morphCloseness, 1.3))
            : (pill.expanded || pill.dragActive || pill.mode === "game" || pill.mode === "toast" || pill.mode === "osd" || pill.mode === "quickChoose" || pill.mode === "quickCount" || pill.hidden) ? 0
            : Math.pow(pill.morphCloseness, 1.5) * (1 - hoverFace.clockHandoff)
        visible: opacity > 0.01
        /**
         * While at rest the fade-in is a pure per-frame binding (morphCloseness
         * × handoff) riding the pill's own animated geometry — a Behavior would
         * re-target every frame against that moving value and add lag plus
         * judder. The Behavior stays for the other modes, where the face is
         * driven to a constant 0 and needs a real fade-out.
         *
         * A surface opening is the other per-frame case (the first branch
         * above), by the same argument: it rides the curve that reveals the
         * surface rather than snapping.
         */
        Behavior on opacity {
            enabled: pill.mode !== "rest" && !pill.surfaceOpen
            /**
             * A surface opens on the fast curve; the long fade is for a flash
             * that does not grow the pill. A surface morph *is* the pill growing
             * to fill where the surface will be, so the rest content is on
             * borrowed time the moment it starts — and the visualizer bars in
             * here already leave on exactly this curve, deliberately, so the
             * string never bleeds into the incoming surface as it morphs open.
             * The clock was left on 260ms doing what the bars were fixed not to
             * do: fading slowly over a surface arriving underneath it. An OSD or
             * a toast is the case the long fade is actually for — the rest face
             * dissolving under a small panel reads as the panel arriving rather
             * than as the pill having changed its mind.
             */
            NumberAnimation {
                duration: (pill.mode === "rest" || pill.surfaceOpen) ? Motion.fast : Math.round(260 * Motion.mult)
            }
        }

        Row {
            id: restRow
            anchors.centerIn: parent
            spacing: 9 * pill.s
            Item {
                id: restKanji
                visible: pill.specialView === ""

                /**
                 * Audio leaving the speakers flips the left slot into the live
                 * waveform. The slot takes the visualizer's explicit size, not its
                 * implicit one: MusicBars is a Row whose implicitWidth collapses to
                 * zero in string mode (FastMusicLine is a transparent Rectangle),
                 * which would park the string on a point and let it overlap the
                 * clock. The explicit width keeps the slot stable for both the
                 * bars and the string renderer.
                 *
                 * The slot keeps a constant footprint (while the normal row is
                 * showing) so the row layout never re-runs as the bars appear
                 * and disappear: the clock's slide is a direct Translate on the
                 * clock below, which renders as a clean glide instead of the
                 * sub-pixel layout stepping that made the old layout-driven
                 * slide stutter.
                 */
                readonly property bool barsOn: GameMode.visualizer && musicBars.active

                /**
                 * The visualizer only renders while the pill is actually at
                 * rest. Leaving rest (a surface, hover, game mode) drops it on
                 * the fast curve so the string never bleeds into the incoming
                 * surface as it morphs open.
                 */
                readonly property bool vizShown: barsOn && pill.mode === "rest"

                anchors.verticalCenter: parent.verticalCenter

                width: pill.specialView === "" ? musicBars.width : 0
                height: pill.specialView === "" ? musicBars.height : 0

                MusicBars {
                    id: musicBars
                    anchors.centerIn: parent
                    s: pill.s

                    centeredVisualizer: Flags.vizStyle === "centered"
                    stringVisualizer: Flags.vizStyle === "string"
                    live: GameMode.visualizer
                    resting: pill.mode === "rest"

                    opacity: restKanji.vizShown ? 1 : 0
                    scale: restKanji.vizShown ? 1 : 0.7

                    Behavior on opacity {
                        NumberAnimation {
                            duration: restKanji.vizShown ? Motion.standard : Motion.fast
                            easing.type: restKanji.vizShown ? Motion.easeStandard : Easing.OutQuad
                        }
                    }

                    Behavior on scale {
                        NumberAnimation {
                            /**
                             * A soft OutBack overshoot on the way in gives the
                             * bloom a subtle spring; the fast OutQuad collapse
                             * reads as a clean, quick retract.
                             */
                            duration: restKanji.vizShown ? Motion.standard : Motion.fast
                            easing.type: restKanji.vizShown ? Easing.OutBack : Easing.OutQuad
                        }
                    }
                }
            }
            Text {
                id: restTime
                visible: pill.specialView === ""
                anchors.verticalCenter: parent.verticalCenter
                text: clock.hhmm
                color: Theme.cream
                font.family: Theme.font
                font.pixelSize: 18 * pill.s
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }

                /**
                 * The clock's slide is a direct translate, not a layout slide:
                 * the row keeps a constant footprint (see restKanji), so nothing
                 * re-lays out while it moves. The clock sits at its bars-present
                 * spot; offsetting it left by half the visualizer width plus half
                 * the row spacing parks it dead-centre when the bars are hidden
                 * (the row's centre of mass keeps the pill balanced while the
                 * bars show). Both directions glide on one short, silky OutSine
                 * - fast enough to read as a single motion with no stutter, and
                 * no overshoot.
                 */
                property real clockSlide: restKanji.barsOn ? 0 : -((musicBars.width + restRow.spacing) / 2)

                transform: Translate {
                    x: restTime.clockSlide
                }

                Behavior on clockSlide {
                    NumberAnimation {
                        duration: Math.round(160 * Motion.mult)
                        easing.type: Easing.OutSine
                    }
                }

                /**
                 * Hands off to the hover clock in the first moments of the hop
                 * (hoverFace.clockHandoff), while the hover clock still sits
                 * exactly on this spot at this size — the swap is invisible
                 * and the growing clock reads as one clock, never a ghost.
                 */
                /** The rest face already applies this handoff while a surface closes to rest. */
                opacity: pill.closeToRest ? 1 : 1 - hoverFace.clockHandoff
            }
            Text {
                visible: pill.specialView !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: pill.specialView
                color: Theme.cream
                font.family: Theme.font
                font.pixelSize: 16 * pill.s
                font.weight: Font.DemiBold
            }
        }

        /**
         * The privacy dot, mirrored from the download ring on the other side.
         * It sits on the right because the left already carries the download
         * ring and the rest row runs from the left, so the right edge is the
         * only place a second badge can go without the two colliding as either
         * appears.
         *
         * Anchored rather than a row in `restRow`, for the same reason the
         * download ring is: it must not reflow the clock when it comes and
         * goes. It lives on the rest surface only — see `PrivacyDot` for why
         * the hover face does not carry it.
         */
        PrivacyDot {
            id: restPrivacy
            anchors.right: parent.right
            anchors.rightMargin: 10 * pill.s
            anchors.verticalCenter: parent.verticalCenter
            s: pill.s
        }

        /**
         * Persistent download indicator: while Firefox is downloading, a compact
         * flame ring with the percent inside parks in the rest pill's left
         * padding. Anchored outside the centered row, so the clock never moves
         * and no layout re-run happens when a download starts or ends — the
         * progress is simply always on the pill, with the OSD reveal and hover
         * bud covering their own moments.
         */
        Item {
            id: restDownload
            anchors.left: parent.left
            anchors.leftMargin: 8 * pill.s
            anchors.verticalCenter: parent.verticalCenter
            width: 22 * pill.s
            height: 22 * pill.s

            opacity: Downloads.active ? 1 : 0
            visible: opacity > 0.01

            Behavior on opacity { NumberAnimation { duration: Motion.fast } }

            /** Tiny flame ring: hairline track, flame arc, redraw on progress ticks. */
            Canvas {
                id: dlRing
                anchors.fill: parent

                property real p: Downloads.progress
                onPChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    var cx = width / 2;
                    var cy = height / 2;
                    var r = Math.min(width, height) / 2 - 2 * pill.s;
                    ctx.lineWidth = 2 * pill.s;
                    ctx.lineCap = "round";
                    ctx.strokeStyle = Qt.rgba(Theme.cream.r, Theme.cream.g, Theme.cream.b, 0.14);
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, Math.PI * 2);
                    ctx.stroke();
                    if (dlRing.p > 0) {
                        ctx.strokeStyle = Theme.flameGlow;
                        ctx.beginPath();
                        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + dlRing.p * Math.PI * 2);
                        ctx.stroke();
                    }
                }
            }

            Text {
                anchors.centerIn: parent
                text: Downloads.pctText.length > 0 ? Downloads.pctText : ""
                color: Theme.cream
                font.family: Theme.font
                font.pixelSize: 7.5 * pill.s
                font.weight: Font.DemiBold
            }
        }
    }

    /**
     * Expanded (hover) face: the clock growth + handoff, media bud, minimized
     * row, tray and calendar strip, extracted to its own file. The pill feeds
     * it the time text and rest-clock reference; Nav drives its per-icon rows
     * through the aliases below.
     */
    HoverFace {
        id: hoverFace
        anchors.fill: parent
        host: pill
        restClock: restTime
        timeText: clock.hhmm
    }

    /**
     * Morphing surfaces, one self-registering PillSurfaceLoader each. Each
     * names its surface and is registered into _surfaceLoaders on creation;
     * the loader supplies s/open/morphCloseness, extra surfaceProps and the
     * close/surface signal forwards, so the declarations only carry the
     * surface's file URL (sourceUrl) and any per-surface props.
     *
     * Compilation is deferred to first open (see PillSurfaceLoader.activate), so
     * a surface that is never opened in a session never pays its compile cost.
     * Surfaces also build asynchronously (`asynchronous: true`) so their first
     * open never blocks the frame that starts the morph — the size thunks above
     * fall back to a default size until the item lands, then the pill re-morphs
     * to the real measurement. Only the instant-expected surfaces (polkit
     * prompt, power, mixer, timer, battery, calendar) stay synchronous so they
     * appear on the opening frame.
     */

    PillSurfaceLoader { id: ldMixer; name: "mixer"; host: pill; sourceUrl: "widgets/mixer/Mixer.qml" }

    PillSurfaceLoader {
        id: ldCalendar; name: "calendar"; host: pill
        sourceUrl: "widgets/calendar/Calendar.qml"
        surfaceProps: { "targetDate": () => pill.calendarFocusDate }
    }

    PillSurfaceLoader {
        id: ldLauncher; name: "launcher"; asynchronous: true; host: pill
        sourceUrl: "../launcher/Launcher.qml"
        /** So the launcher can hand the pill its rest face back as it exits (see dismissHover). */
        surfaceProps: { "pillRef": () => pill }
    }

    PillSurfaceLoader { id: ldClip; name: "clipboard"; asynchronous: true; host: pill; sourceUrl: "widgets/clipboard/Clipboard.qml" }

    PillSurfaceLoader { id: ldWall; name: "wallpaper"; asynchronous: true; host: pill; sourceUrl: "widgets/wallpaper/Wallpaper.qml" }

    PillSurfaceLoader { id: ldPower; name: "power"; host: pill; sourceUrl: "../controlcenter/Power.qml" }

    PillSurfaceLoader {
        id: ldMedia; name: "media"; asynchronous: true; host: pill
        sourceUrl: "widgets/media/Media.qml"
        /**
         * `compact` is the whole difference between this surface and the hover
         * bud: the full surface wears the smaller transport plus the scrubable
         * playback brush, the bud never sets it and keeps the large seals.
         */
        surfaceProps: { "shown": () => pill.mediaOpen, "compact": () => true }
    }

    PillSurfaceLoader {
        id: ldLink; name: "link"; asynchronous: true; host: pill
        sourceUrl: "../controlcenter/Link.qml"
        surfaceProps: { "initialView": () => pill.linkInitialView }
    }

    onLinkOpenChanged: if (!linkOpen) linkInitialView = "main"

    PillSurfaceLoader { id: ldBattery; name: "battery"; host: pill; sourceUrl: "surfaces/BatterySurface.qml" }

    PillSurfaceLoader { id: ldSettings; name: "settings"; asynchronous: true; host: pill; sourceUrl: "../settings/base/Settings.qml" }

    PillSurfaceLoader { id: ldKeybinds; name: "keybinds"; asynchronous: true; host: pill; sourceUrl: "../settings/input/Keybinds.qml" }

    PillSurfaceLoader { id: ldWorkspaces; name: "workspaces"; asynchronous: true; host: pill; sourceUrl: "../settings/display/WorkspacesSurface.qml" }

    PillSurfaceLoader { id: ldStash; name: "stash"; asynchronous: true; host: pill; sourceUrl: "widgets/tray/Stash.qml" }

    PillSurfaceLoader { id: ldSpaceapps; name: "spaceapps"; asynchronous: true; host: pill; sourceUrl: "widgets/tray/SpaceApps.qml" }

    PillSurfaceLoader {
        id: ldRecorder; name: "recorder"; asynchronous: true; host: pill
        sourceUrl: "../recording/recorder/Recorder.qml"
        surfaceProps: { "screenName": () => pill.screenName }
    }

    PillSurfaceLoader { id: ldPolkit; name: "polkit"; host: pill; sourceUrl: "widgets/polkit/PolkitPrompt.qml"; closeAction: () => Polkit.cancel() }

    PillSurfaceLoader { id: ldSysmon; name: "sysmon"; asynchronous: true; host: pill; sourceUrl: "surfaces/SysmonSurface.qml" }

    PillSurfaceLoader { id: ldAppearance; name: "appearance"; asynchronous: true; host: pill; sourceUrl: "../settings/appearance/Appearance.qml" }

    PillSurfaceLoader { id: ldUpdates; name: "updates"; asynchronous: true; host: pill; sourceUrl: "../settings/updates/Updates.qml" }

    PillSurfaceLoader { id: ldDisplay; name: "display"; asynchronous: true; host: pill; sourceUrl: "../settings/display/Display.qml" }

    PillSurfaceLoader { id: ldInput; name: "input"; asynchronous: true; host: pill; sourceUrl: "../settings/input/Input.qml" }

    PillSurfaceLoader { id: ldLook; name: "look"; asynchronous: true; host: pill; sourceUrl: "../settings/look/Look.qml" }

    PillSurfaceLoader { id: ldIdlelock; name: "idlelock"; asynchronous: true; host: pill; sourceUrl: "widgets/idlelock/IdleLock.qml" }

    PillSurfaceLoader { id: ldAnimation; name: "animation"; asynchronous: true; host: pill; sourceUrl: "../settings/animation/AnimationSurface.qml" }

    PillSurfaceLoader { id: ldFontpicker; name: "fontpicker"; asynchronous: true; host: pill; sourceUrl: "../settings/appearance/FontPicker.qml" }

    PillSurfaceLoader { id: ldWeather; name: "weather"; asynchronous: true; host: pill; sourceUrl: "widgets/weather/WeatherDetail.qml" }

    PillSurfaceLoader { id: ldTimer; name: "timer"; host: pill; sourceUrl: "widgets/timer/Pomodoro.qml" }
    Osd {
        id: osd
        anchors.fill: parent
        anchors.topMargin: 12 * pill.s
        anchors.leftMargin: 18 * pill.s
        anchors.rightMargin: 18 * pill.s
        anchors.bottomMargin: 12 * pill.s
        s: pill.s
        screenName: pill.screenName
        /**
         * The OSD preempts any open surface, so only a held pill (pin/peek)
         * or a live polkit prompt suppresses it — morphing away from the
         * password field mid-prompt would hide the only way out.
         */
        suppressed: pill.held || pill.surface === "polkit"
        expanded: pill.expanded
        mixerOpen: pill.mixerOpen
        mediaOpen: pill.mediaOpen
        surfaceOpen: pill.surfaceOpen
        enabled: pill.mode === "osd"
        opacity: pill.mode === "osd" ? 1 : 0
        visible: opacity > 0.01
        /**
         * In on Motion.standard: the flash is the feedback, so it must not wait
         * for the morph to arrive. Out on Motion.fast — the close dissolve
         * PillSurface uses — because a flash ends by morphing the pill back
         * into the toast card or the open surface, and those faces lay their
         * content out for their own size. A 300ms fade left this face's
         * stretched level bar and workspace dots smeared over the returning
         * card for the whole growth.
         */
        Behavior on opacity {
            NumberAnimation {
                duration: pill.mode === "osd" ? Motion.standard : Motion.fast
                easing.type: Motion.easeStandard
            }
        }
    }

    Loader {
        id: toastLoader
        active: pill.toastActive
        anchors.fill: parent
        anchors.topMargin: 12 * pill.s
        anchors.leftMargin: 16 * pill.s
        anchors.rightMargin: 16 * pill.s
        anchors.bottomMargin: 12 * pill.s
        enabled: pill.mode === "toast"

        /**
         * The card is laid out for the toast's own width: narrowing the pill
         * re-wraps its column into a taller stack than the loader, and its
         * action row is unconstrained, so a card drawn at any other size
         * paints out past the pill body and onto the desktop. A workspace OSD
         * takes the pill over at 44px, and this used to ride the pill's 300ms
         * fade the whole way down, leaving the re-wrapped card spilling out
         * for the length of the fade. So the card is only drawn while this face
         * owns the pill, and only as the pill arrives at that size — the rule
         * PillSurface applies to every surface — and cut rather than faded on
         * the way out, so the drop lands on the frame the mode changes instead
         * of following the pill down.
         *
         * `settled` latches the fade once the pill has arrived, so a stacked
         * notification changing the card's own height never dips it.
         */
        readonly property bool owned: pill.mode === "toast"
        property bool settled: false
        onOwnedChanged: if (!owned) settled = false
        opacity: owned ? (settled ? 1 : Math.pow(pill.morphCloseness, 1.3)) : 0
        visible: opacity > 0.01
        Connections {
            target: pill
            function onMorphClosenessChanged() {
                if (toastLoader.owned && pill.morphCloseness > 0.92)
                    toastLoader.settled = true;
            }
        }

        /**
         * Bounds the card to its own rect. No part of the card belongs outside
         * it, so this only ever catches the mid-morph frame.
         */
        clip: true

        sourceComponent: Item {
            implicitHeight: toastContent.implicitHeight

            Toast {
                id: toastContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                s: pill.s
                live: pill.mode === "toast"
                host: pill
                notif: Notifs.popups.length > 0 ? Notifs.popups[Notifs.popups.length - 1] : null
            }

            Text {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                visible: Notifs.popups.length > 1
                text: "+" + (Notifs.popups.length - 1)
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: 9 * pill.s
                font.weight: Font.DemiBold
            }
        }
    }

    /**
     * Standalone quick-record source chooser. Driven by the SUPER+D keybind with
     * no recorder surface open: it grows the pill on the focused monitor only
     * (mode "quickChoose") and offers the same Screen and Window / Region picks as
     * the surface. Screen with one monitor resolves at once; several monitors flip
     * to the inline sub-choice. A pick fires ScreenRec.prepareScreen / prepareWindow
     * → targetReady → the central countdown, then closes.
     */
    QuickChooser {
        id: quickChooser
        anchors.fill: parent
        anchors.margins: 6 * pill.s
        s: pill.s
        active: pill.mode === "quickChoose"
        morph: pill.morphCloseness
        onPickSource: (kind) => pill.quickChooseSource(kind)
        onPickMonitor: (name) => pill.quickPickMonitor(name)
    }

    QuickCount {
        id: quickCount
        anchors.fill: parent
        s: pill.s
        active: pill.mode === "quickCount"
        morph: pill.morphCloseness
    }

    /**
     * Drag-to-install pipeline, restored from Ricelin: dropping a file on the
     * resting pill hands it to app-install.sh (AppImages, native packages,
     * fonts, wallpapers), which prints one machine-readable line per drop.
     * The pill morphs into a drop-zone face, streams the installer's output
     * live, then opens the launcher when an app landed.
     *
     * The face is transient — it drops back to rest a beat after the install —
     * so the result is also announced as a SilhouetteShell notification, which
     * the pill's toast face raises on the way out and the inbox keeps
     * afterwards. Progress is the face's job; the outcome is the toast's.
     */
    property var installQueue: []

    function localPath(url) {
        var s = String(url);
        if (s.indexOf("file://") === 0)
            s = s.substring(7);
        return decodeURIComponent(s);
    }

    readonly property var dropExt: /\.(appimage|deb|rpm|flatpakref|zip|tgz|txz|tbz2|ttf|otf|png|jpe?g|webp)$|\.(pkg\.)?tar\.(gz|xz|bz2|zst)$/i

    function droppablePaths(urls) {
        var out = [];
        for (var i = 0; i < urls.length; i++)
            if (pill.dropExt.test(String(urls[i])))
                out.push(pill.localPath(urls[i]));
        return out;
    }

    function dropLabel(urls) {
        var p = pill.localPath(urls.length ? urls[0] : "");
        return p.substring(p.lastIndexOf("/") + 1).replace(pill.dropExt, "");
    }

    property bool installedAny: false
    property bool installedApp: false
    property bool installFailed: false
    property string installKind: "app"
    property string installAction: "new"
    property string installLine: ""
    property string installProto: ""
    property string installPct: ""
    property int installSeconds: 0

    /**
     * The installer's last words on the most recent file that failed. Kept
     * apart from `installLine` because that one is restarted per file: on a run
     * that fails and then lands something, the live line by the end belongs to
     * the success, and the toast should explain the failure instead.
     */
    property string installFailLine: ""

    function runNextInstall() {
        if (pill.installQueue.length === 0) {
            pill.dragStage = pill.installedAny ? "done" : "fail";
            pill.reportDrop();
            (pill.installedAny ? dropDoneTimer : dropBadTimer).restart();
            return;
        }
        var next = pill.installQueue.shift();
        pill.dragName = next.substring(next.lastIndexOf("/") + 1).replace(pill.dropExt, "");
        pill.installLine = "";
        pill.installProto = "";
        pill.installPct = "";
        installProc.command = ["bash", Quickshell.env("HOME") + "/.config/scripts/app-install.sh", "install", next];
        installProc.running = true;
    }

    /**
     * Raise a shell notification. Every shell-originated toast goes through
     * notify-send, which lands back on this process's own NotificationServer:
     * the pill's toast face and the inbox are the same surface as for any other
     * app's notification, so the drop needs no toast stack of its own.
     */
    function notifyDrop(summary, body, critical) {
        var cmd = ["notify-send", "-a", "SilhouetteShell"];
        if (critical)
            cmd = cmd.concat(["-u", "critical"]);
        cmd = cmd.concat([summary]);
        if (body.length > 0)
            cmd = cmd.concat([body]);
        notifyProc.command = cmd;
        notifyProc.running = true;
    }

    /**
     * The one line of result text for the drop just finished, worded exactly
     * like the drop face's "done" label so the toast that replaces the face
     * reads as the same sentence. `installKind`/`installAction` describe the
     * last file to land; a failed run says so instead of naming a file, and the
     * installer's own last words (a pacman or flatpak error) become the body.
     */
    function reportDrop() {
        var nothingLanded = !pill.installedAny;
        var summary;
        if (nothingLanded)
            summary = "Install failed";
        else if (pill.installFailed)
            summary = "Installed, some failed";
        else if (!pill.installedApp && pill.installKind === "wallpaper")
            summary = "Wallpaper set";
        else if (!pill.installedApp && pill.installKind === "font")
            summary = "Font installed";
        else if (pill.installAction === "updated")
            summary = "Updated " + pill.dragName;
        else if (pill.installAction === "reinstalled")
            summary = "Reinstalled " + pill.dragName;
        else
            summary = "Installed " + pill.dragName;
        /**
         * The name is already in the summary when an app landed, so the body
         * only earns its place on a failure (the installer's error) or when
         * the summary names no file (a font, a wallpaper, a bad drop).
         */
        var body = (nothingLanded || pill.installFailed) ? pill.installFailLine : "";
        if (body.length === 0 && !pill.installedApp)
            body = pill.dragName;
        pill.notifyDrop(summary, body, nothingLanded);
    }

    /** One-shot sender for drop results; the command is set per drop. */
    Process {
        id: notifyProc
    }

    /**
     * Streams installer stdout instead of collecting it: slow backends
     * (flatpak runtime pulls, pacman) narrate their steps, and the drop face
     * mirrors the newest line live. The machine-readable result is the one
     * tab-separated kind-prefixed line, fished out of the stream as it passes.
     */
    Process {
        id: installProc
        stdout: SplitParser {
            onRead: (data) => {
                var seg = data.split("\r").pop().replace(/\x1b\[[0-9;]*[a-zA-Z]/g, "").trim();
                if (seg.length === 0)
                    return;
                if (/^(app|native|font|wallpaper)\t/.test(seg)) {
                    pill.installProto = seg;
                } else {
                    pill.installLine = seg;
                    var pct = seg.match(/(\d{1,3})\s*%/);
                    if (pct && Number(pct[1]) <= 100)
                        pill.installPct = pct[1] + "%";
                }
            }
        }
        onExited: function(exitCode) {
            var failed = exitCode !== undefined && exitCode !== 0;
            if (failed) {
                pill.installFailed = true;
                if (pill.installLine.length > 0)
                    pill.installFailLine = pill.installLine;
            } else if (exitCode === 0 && pill.installProto.length > 0) {
                pill.installedAny = true;
                var parts = pill.installProto.split("\t");
                pill.installKind = parts[0];
                pill.installAction = parts[2];
                if (parts[0] === "app" || parts[0] === "native")
                    pill.installedApp = true;
                if (parts[0] === "font" && parts.length >= 4)
                    droppedFont.source = "file://" + parts[3];
            }
            pill.runNextInstall();
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: pill.dragStage === "installing"
        onTriggered: pill.installSeconds++
    }

    /**
     * Registers a just-dropped font in this running process; the fontconfig
     * cache alone only reaches apps started later. Ready -> the font picker's
     * family list refreshes and the new face shows up without a restart.
     */
    FontLoader {
        id: droppedFont
        onStatusChanged: if (status === FontLoader.Ready) Theme.refreshFonts()
    }

    Timer {
        id: dropDoneTimer
        interval: 1100
        onTriggered: {
            pill.dragActive = false;
            pill.dragStage = "";
            if (pill.installedApp)
                pill.requestSurface("launcher");
        }
    }

    Timer {
        id: dropBadTimer
        interval: 1300
        onTriggered: {
            pill.dragActive = false;
            pill.dragStage = "";
        }
    }

    /**
     * File drops land only on the resting pill; an open surface turns the pill
     * into a fullscreen modal that swallows the drag before it can start.
     * app-install.sh routes each drop by type (apps install, fonts land in the
     * font dir, images become the wallpaper); anything else flashes a rejection
     * on the face and reports it as a toast, since a drop that installed
     * nothing has nothing to show for itself once the face is gone.
     */
    DropArea {
        anchors.fill: parent
        enabled: !pill.surfaceOpen && pill.dragStage !== "installing" && pill.dragStage !== "done"
        keys: ["text/uri-list"]
        onEntered: (drag) => {
            drag.acceptProposedAction();
            pill.dragActive = true;
            pill.dragStage = pill.droppablePaths(drag.urls).length > 0 ? "hover" : "bad";
            pill.dragName = pill.dropLabel(drag.urls);
        }
        onExited: {
            if (pill.dragStage === "hover" || pill.dragStage === "bad") {
                pill.dragActive = false;
                pill.dragStage = "";
            }
        }
        onDropped: (drop) => {
            drop.acceptProposedAction();
            var files = pill.droppablePaths(drop.urls);
            if (files.length === 0) {
                pill.dragActive = true;
                pill.dragStage = "bad";
                pill.dragName = pill.dropLabel(drop.urls);
                pill.notifyDrop("Can't install this", pill.dragName, false);
                dropBadTimer.restart();
                return;
            }
            pill.dragActive = true;
            pill.dragStage = "installing";
            pill.installedAny = false;
            pill.installedApp = false;
            pill.installFailed = false;
            pill.installFailLine = "";
            pill.installKind = "app";
            pill.installAction = "new";
            pill.installSeconds = 0;
            pill.installQueue = files;
            pill.runNextInstall();
        }
    }

    /**
     * Drop-zone face: corner brackets frame a stage glyph and label that walk
     * from "drop to install" through the spinner to a checkmark. Shares the
     * morph fade of the other pill faces, so it grows in as the pill reaches
     * its size.
     */
    Item {
        id: dragOverView
        anchors.fill: parent
        anchors.margins: 11 * pill.s
        enabled: pill.mode === "dragOver"
        opacity: pill.mode === "dragOver" ? Math.pow(pill.morphCloseness, 1.2) : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.standard; easing.type: Motion.easeStandard } }

        readonly property color accent: (pill.dragStage === "bad" || pill.dragStage === "fail") ? "#e0533f" : Theme.vermLit
        readonly property real brLen: 15 * pill.s
        readonly property real brThick: 2 * pill.s

        Repeater {
            model: [[0, 0], [1, 0], [0, 1], [1, 1]]
            delegate: Item {
                id: corner
                required property var modelData
                readonly property bool rightSide: modelData[0] === 1
                readonly property bool bottomSide: modelData[1] === 1

                x: rightSide ? dragOverView.width - dragOverView.brLen : 0
                y: bottomSide ? dragOverView.height - dragOverView.brLen : 0
                width: dragOverView.brLen
                height: dragOverView.brLen

                Rectangle {
                    width: dragOverView.brLen
                    height: dragOverView.brThick
                    radius: dragOverView.brThick / 2
                    color: dragOverView.accent
                    anchors.top: corner.bottomSide ? undefined : parent.top
                    anchors.bottom: corner.bottomSide ? parent.bottom : undefined
                    anchors.left: corner.rightSide ? undefined : parent.left
                    anchors.right: corner.rightSide ? parent.right : undefined
                }
                Rectangle {
                    width: dragOverView.brThick
                    height: dragOverView.brLen
                    radius: dragOverView.brThick / 2
                    color: dragOverView.accent
                    anchors.top: corner.bottomSide ? undefined : parent.top
                    anchors.bottom: corner.bottomSide ? parent.bottom : undefined
                    anchors.left: corner.rightSide ? undefined : parent.left
                    anchors.right: corner.rightSide ? parent.right : undefined
                }
            }
        }

        Column {
            anchors.centerIn: parent
            width: parent.width - 44 * pill.s
            spacing: 7 * pill.s

            /**
             * Stage glyph with a cross-morph between icons: the outgoing glyph
             * shrinks and fades away while the incoming one grows in, so the
             * stage changes (drop → spin → check, or a failed install snapping
             * to the close-circle) read as one continuous motion instead of an
             * instant swap. `prevName` holds the outgoing icon and is re-stamped
             * once the morph settles, so every change cross-fades from the icon
             * that was actually on screen. The spinning reboot rides the
             * incoming layer, so the spin keeps running through the fade-in.
             */
            Item {
                id: stageIcon
                anchors.horizontalCenter: parent.horizontalCenter
                width: 26 * pill.s
                height: 26 * pill.s

                /** 0 = outgoing icon shown, 1 = incoming icon settled. */
                property real morph: 1
                /** The icon that was showing before the current one. */
                property string prevName: "download"

                readonly property string glyphName: (pill.dragStage === "bad" || pill.dragStage === "fail") ? "close-circle"
                    : (pill.dragStage === "installing" ? "reboot"
                    : (pill.dragStage === "done" ? "check" : "download"))

                onGlyphNameChanged: {
                    if (glyphName !== prevName)
                        swapAnim.restart();
                }

                SequentialAnimation {
                    id: swapAnim
                    ScriptAction { script: stageIcon.morph = 0 }
                    NumberAnimation {
                        target: stageIcon
                        property: "morph"
                        to: 1
                        duration: Motion.standard
                        easing.type: Motion.easeStandard
                    }
                    ScriptAction { script: stageIcon.prevName = stageIcon.glyphName }
                }

                /** Outgoing icon: shrinks and fades away. */
                GlyphIcon {
                    anchors.fill: parent
                    stroke: 2
                    color: dragOverView.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    name: stageIcon.prevName
                    opacity: 1 - stageIcon.morph
                    scale: 1 - 0.15 * stageIcon.morph
                }

                /** Incoming icon: grows in over the outgoing one. */
                GlyphIcon {
                    id: dragGlyph
                    anchors.fill: parent
                    stroke: 2
                    color: dragOverView.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    name: stageIcon.glyphName
                    opacity: stageIcon.morph
                    scale: 0.7 + 0.3 * stageIcon.morph
                    RotationAnimation on rotation {
                        running: pill.dragStage === "installing"
                        loops: Animation.Infinite
                        from: 0
                        to: 360
                        duration: 900
                    }
                    onNameChanged: if (pill.dragStage !== "installing") rotation = 0
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: pill.dragStage === "bad" ? "Can't install this"
                    : (pill.dragStage === "fail" ? "Install failed"
                    : (pill.dragStage === "installing" ? ("Installing"
                    + (pill.installPct.length > 0 ? " " + pill.installPct : "")
                    + (pill.installSeconds >= 3 ? " " + Math.floor(pill.installSeconds / 60) + ":" + String(pill.installSeconds % 60).padStart(2, "0") : ""))
                    : (pill.dragStage === "done" ? (pill.installFailed ? "Installed, some failed"
                    : (!pill.installedApp && pill.installKind === "wallpaper" ? "Wallpaper set"
                    : (!pill.installedApp && pill.installKind === "font" ? "Font installed"
                    : (pill.installAction === "updated" ? "Updated"
                    : (pill.installAction === "reinstalled" ? "Reinstalled" : "Installed")))))
                    : "Drop to install")))
                color: Theme.cream
                font.family: Theme.font
                font.pixelSize: 13 * pill.s
                font.weight: Font.Medium
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: pill.dragStage === "installing" && pill.installLine.length > 0 ? pill.installLine : pill.dragName
                color: Theme.subtle
                font.family: Theme.font
                font.pixelSize: 11 * pill.s
                elide: Text.ElideMiddle
                maximumLineCount: 1
            }
        }
    }
}
