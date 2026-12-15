pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The settings app's view of the shell's flags: read/write of the shell's
 * own state file (~/.local/state/silhouette/flags.json) - the same file the
 * shell's Flags service watches (watchChanges + onFileChanged: reload), so
 * a change here is picked up by the live shell instantly: no reload, no
 * IPC. The JsonAdapter mirrors the shell's schema exactly - every property
 * the shell's adapter declares exists here with the same name, type and
 * default - so a write round-trips keys the app never edits
 * (recordClearedBefore) without dropping them.
 *
 * Reactive access: rows bind Store.adapter.<key> directly (the adapter is a
 * QObject with notifiable properties, so bindings re-evaluate on change -
 * including changes made from the shell side or by Reset). Writes go
 * through set(key, value), which also snapshots into `doc` so the reload
 * diff can ignore our own echoes; `changed(key)` fires only for real
 * external changes.
 *
 * Writes are gated on `ready`, and that gate is the whole reason this file is
 * not a one-liner. The singleton is built the first time a row touches it, but
 * the document is read a beat *after* that - so for the first moment the adapter
 * holds its own declared defaults rather than the user's settings, and anything
 * written in that window persists those defaults over the real file. Measured on
 * a cold start: at 0 ms the adapter read `JetBrainsMono Nerd Font Mono`, at 50 ms
 * it read the `SF Pro` that was actually in the file. An edit made in that window
 * is therefore held, applied to the adapter so the control still moves under the
 * user's finger, and replayed onto the reloaded document by `syncFromDisk` - late,
 * never lost, and never a write of defaults over a file we have not read.
 *
 * One hazard this does *not* cover, recorded here because it looks like it
 * should: a flags.json that exists but cannot be parsed. Quickshell reports
 * `loaded` for that case - not `loadFailed` - and hands back a document that is
 * the adapter's own defaults, which is indistinguishable here from a real file
 * that happens to hold the defaults. The first write after that therefore still
 * replaces the unreadable file with defaults. Distinguishing the two needs a
 * look at the bytes rather than at FileView's signals, and nothing in this
 * module can see them; it wants its own read, not a guess.
 */
Singleton {
    id: root

    /** Emitted per key whose value actually changed, from disk or `set()`. */
    signal changed(string key)

    /**
     * True once writing the document is safe: either it has been read, or the
     * file is confirmed absent and so there is nothing on disk to lose.
     *
     * Deliberately *not* the same moment as "this object exists" - see the note
     * at the top of this file.
     */
    readonly property bool ready: loaded || absent

    /** The live flag document: rows bind Store.adapter.<key>. */
    readonly property alias adapter: dataAdapter
    /** The document was read from disk. */
    property bool loaded: false
    /** The file is not there, so writing defaults creates it rather than destroys it. */
    property bool absent: false
    /** Edits made before `ready`, replayed onto the adapter once the load lands. */
    property var unsaved: ({})

    /** The first thing that went wrong, or "". The app shows this (see Sources). */
    property string note: ""

    /** Snapshot of the last-known document, for the reload diff. */
    property var doc: ({})
    /** Monotonic stamp bumped on every external diff change. */
    property int rev: 0

    /**
     * The one write path. Writing the adapter property updates the JSON
     * document and (after a short debounce that coalesces slider drags)
     * hits disk.
     *
     * Before the document has been read the edit is held instead of written -
     * see `ready`. The adapter is still updated, so the control moves under the
     * user's finger straight away; `syncFromDisk` puts the value back on the
     * reloaded document and persists it.
     */
    function set(key, value) {
        if (dataAdapter[key] === value)
            return;
        dataAdapter[key] = value;
        root.doc[key] = value;
        root.changed(key);
        if (!root.ready) {
            root.unsaved[key] = value;
            return;
        }
        delete root.unsaved[key];
        saveTimer.restart();
    }

    /** Read one flag - equivalent to binding adapter.<key> directly. */
    function get(key) {
        return dataAdapter[key];
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/silhouette/flags.json"
        blockLoading: true
        watchChanges: true
        printErrors: false

        onFileChanged: reload()
        onLoadFailed: function(error) {
            if (error === FileViewError.FileNotFound) {
                /**
                 * Genuinely nothing there: the mirror's defaults *are* the
                 * document, and this is how flags.json comes into existence.
                 */
                root.absent = true;
                saveTimer.restart();
            } else {
                /**
                 * A file we could not read. Writing now would replace whatever
                 * is actually in it with the adapter's defaults, so nothing is
                 * written - say so instead of destroying the file quietly.
                 */
                root.note = "flags.json could not be read, so settings are not being saved";
            }
        }
        onLoaded: root.syncFromDisk()

        JsonAdapter {
            id: dataAdapter
            /**
             * == mirrored from the shell's Flags.qml - keep in sync == The
             * defaults below are the shipped values; Pages' row `reset` fields
             * mirror them for the "Reset to Defaults" button.
             */
            property bool dnd: false
            property bool dndCritical: true
            property var osdOff: []
            property real osdTime: 1.0
            property real notifSecs: 4
            property var notifMuted: []
            property bool keepAwake: false
            property bool time12h: true
            property bool clockSeconds: false
            property bool showGlyphs: false
            /** Design language: "washi" or "material". See services/Style.qml. */
            property string style: "washi"
            property string paletteMode: "static"
            /** Which static palette the shell paints from: "legacy" or "vague". */
            property string colorScheme: "legacy"
            /** Material You options for the Dynamic palette. See services/Flags.qml. */
            property string dynamicScheme: "auto"
            property real dynamicContrast: 0
            property string dynamicMode: "auto"
            property string dynamicPrefer: "saturation"
            /** Container saturation multiplier (0.0-2.0) — 1.0 = default vague blend. */
            property real containerSaturation: 1.0
            /** M3 role used as the shell's base surface. See services/Flags.qml. */
            property string surfaceRole: "default"
            property string wallpaperDir: ""
            property bool useRustTools: true
            property real uiScale: 1.1
            property bool reduceMotion: false
            property int manualHue: 0
            property bool manualDark: true
            property real manualSat: 0.5
            property string uiFont: "JetBrainsMono Nerd Font Mono"
            property real pillOpacity: 1.0
            property bool pillBlur: true
            property real topGap: 0.7
            property real appGap: 1.0
            property bool notchStyle: false
            property real notchFlare: 1
            property bool autoHide: false
            property bool vimKeys: true
            property int recordCountdown: 5
            property string recordDir: ""
            property int recordFps: 60
            property string recordQuality: "high"
            property bool recordCursor: true
            property bool recordMic: true
            property bool recordDesktop: true
            property bool recordNotify: true
            property real recordClearedBefore: 0
            property int idleLockMin: 3
            property int idleScreenOffMin: 0
            property int idleSuspendMin: 0
            property bool lockOnSuspend: false
            property bool wakeAnimation: true
            property bool lockPrivacy: false
            property string lockDotsMode: "gpixel"
            property string lockFailAction: "logout"
            property int lockFailLimit: 10
            property int lockoutThreshold: 5
            property int lockoutSeconds: 30
            property int lockoutMax: 600
            property bool lockMedia: true
            property bool lockViz: true
            property bool lockClock: true
            property bool lockBattery: true
            property bool lockLink: true
            property string weatherCity: "WELLAND"
            property var desktopWidgetClockEnabled: null
            property var desktopWidgetSystemEnabled: null
            property var desktopWidgetMoonEnabled: null
            property var desktopWidgetWeatherEnabled: null
            property var desktopWidgetMusicEnabled: null
            property string desktopWidgetClockStyle: "nebula"
            property var desktopWidgetMusicStyle: null
            property string desktopWidgetDigitalClockStyle: "veil"
            property string desktopWidgetNotes: ""
            property string desktopWidgetPhoto: ""
            property var desktopWidgets: [
                { id: "clock", enabled: true, x: 1200, y: 40, w: 164, h: 164 },
                { id: "system", enabled: false, x: 304, y: 138, w: 260, h: 168 },
                { id: "moon", enabled: false, x: 29, y: 321, w: 258, h: 166 },
                { id: "weather", enabled: false, x: 304, y: 321, w: 260, h: 166 },
                { id: "music", enabled: false, x: 29, y: 503, w: 535, h: 122, musicStyle: "ticket" }
            ]
            /**
             * Privacy indicator's PipeWire poll cadence, in ms. See Privacy.qml,
             * which floors it at 500 however this is set.
             */
            property int privacyPollMs: 1000
            /** The privacy dot itself. Off means off, not "quiet". */
            property bool privacyDot: true
            /** Screen recording lights the dot. Exact and unpolled. */
            property bool privacyScreen: true
            /**
             * Audio *capture* lights the dot: a microphone, and also a
             * system-audio loopback such as a screen share that carries sound.
             * One flag for both, because PipeWire reports them identically.
             * Off by default — a visualiser holding the mic open all session
             * would otherwise leave the dot permanently lit.
             */
            property bool privacyAudioIn: false
            /** A live camera lights the dot. */
            property bool privacyCam: true
            /**
             * Audio *playback* lights the dot. Off by default, unlike
             * everything else here: playing sound is not a capture event, and
             * every player, call and game would light it.
             */
            property bool privacyAudioOut: false
            /**
             * The dot's tone for each source: a swatch name, or "auto" for the
             * source's own tone. Mirrored from Flags.qml; the swatches
             * themselves are in this app's own `Theme`.
             */
            property string privacyToneScreen: "auto"
            property string privacyToneAudioIn: "auto"
            property string privacyToneCam: "auto"
            property string privacyToneAudioOut: "auto"
            property bool eventChime: true
            property bool eventNotify: true
            property bool musicViz: true
            property string vizStyle: "bars"
            property int vizFps: 60
            property string mediaStyle: "bleed"
            property bool auraOn: false
            property real auraStrength: 1.0
            property bool auraShadow: true
            property bool gameMode: false
            /** -- the minimal bar, mirrored from Flags.qml -- */
            property bool barEnabled: false
            property bool barTerminalCommands: false
            property bool barBottom: false
            property real barHeight: 35
            property string barStyle: "theme"
            property bool barChips: false
            property bool barOccupiedTags: true
            property real barFontScale: 1.0
            property string nightLightMode: "scheduled"
            property int nightLightTemp: 3600
            property int nightLightOnMin: 1200
            property int nightLightOffMin: 420
            /** -- pill geometry and lifecycle, mirrored from Flags.qml -- */
            property real pillRestW: 160
            property real pillRestH: 38
            property real pillRestCorner: 28
            property real pillNotchCorner: 18
            property real pillHoverPad: 20
            property real pillHoverH: 172
            property real pillMixerH: 214
            property real pillLauncherW: 360
            property real pillLauncherH: 332
            property real pillClipboardW: 360
            property real pillClipboardH: 332
            property real pillPowerW: 330
            property real pillPowerH: 150
            property real pillBatteryW: 316
            property real pillMediaH: 150
            property real pillTimerW: 340
            property real pillTimerH: 460
            property real pillWallpaperW: 720
            property real pillWallpaperH: 172
            property real pillSettingsW: 392
            property real pillKeybindsW: 460
            property real pillWorkspacesW: 392
            property real pillStashW: 392
            property real pillSpaceappsW: 392
            property real pillSysmonW: 392
            property real pillAppearanceW: 392
            property real pillUpdatesW: 360
            property real pillDisplayW: 392
            property real pillInputW: 392
            property real pillLookW: 392
            property real pillIdlelockW: 392
            property real pillAnimationW: 392
            property real pillRecorderW: 384
            property real pillFontpickerW: 360
            property real pillWeatherW: 400
            property real pillPolkitW: 440
            property real pillOpenCorner: 22
            property real pillToastW: 342
            property real pillQuickChooseW: 344
            property real pillQuickChooseH: 76
            property real pillQuickCountW: 150
            property real pillQuickCountH: 64
            property real pillDragOverW: 300
            property real pillDragOverH: 126
            property real pillGameH: 34
            property real pillAutoStripH: 5
            property bool memorySaver: true
            property int pillSurfaceIdleTimeout: 12
            /**
             * -- the shell's own timing, geometry and motion, mirrored from
             * Flags.qml --
             */
            property real cornerNotchRadius: 12
            property real cornerNormalRadius: 8
            property real cornerGameRadius: 0
            property real motionSpeed: 1.0
            property int pillCleanupSec: 10
            property int pillGameUnloadMs: 1000
            property int pillGameSweepSec: 2
            property int pillHoverGraceMs: 300
            property int osdHoldMs: 1800
            property int notifMs: 6000
            property int notifLowMs: 4000
            property int notifHistoryMax: 50
            property int notifPopupMax: 3
            property bool notifDedupe: true
            property bool notifSound: false
            property bool notifPersist: false
            property bool liteMode: false
            property int battLowPct: 20
            property bool battShowPacks: false
            property bool periphLowNotify: true
            property int maxVolume: 100
            property int wifiScanMs: 10000
            property int btScanMs: 25000
            property int calendarIdleReturnMs: 2000
            property int weatherRetryMs: 30000
            property int weatherRefreshMs: 1200000
            property int recHistoryMax: 40
            property bool sysmonAutoTest: false
            property real lockPillW: 176
            property real lockPillH: 42
            property real lockAvatarSize: 120
            property int lockBeadMs: 350
            property real lockBlurSpread: 2.4
            property real lockBlurDarken: 0.62
            property real lockBlurSaturation: 1.0
            property real lockBlurVignette: 0.14
            property real lockBlurGrain: 0.012
        }
    }

    /**
     * Diff the freshly loaded document against our snapshot, then put back any
     * edit `set` held while this load was in flight.
     *
     * The replay is not optional: the reload has just written the file's values
     * over the adapter, so without it an edit made before the load landed would
     * be silently reverted and never persisted - the other half of the same bug.
     */
    function syncFromDisk() {
        for (var i = 0; i < keys.length; i++) {
            var k = keys[i];
            var v = dataAdapter[k];
            if (root.doc[k] !== v) {
                root.doc[k] = v;
                root.changed(k);
                root.rev++;
            }
        }
        root.loaded = true;
        root.note = "";

        var held = 0;
        for (var key in root.unsaved) {
            dataAdapter[key] = root.unsaved[key];
            root.doc[key] = root.unsaved[key];
            held++;
        }
        root.unsaved = ({});
        if (held > 0)
            saveTimer.restart();
    }

    /** Every mirrored flag key, in schema order. */
    readonly property var keys: [
        "dnd", "dndCritical", "osdOff", "osdTime", "notifSecs", "notifMuted", "keepAwake", "time12h", "clockSeconds", "showGlyphs",
        "style", "paletteMode", "colorScheme", "dynamicScheme", "dynamicContrast", "dynamicMode", "dynamicPrefer",
        "containerSaturation", "surfaceRole",
        "wallpaperDir", "useRustTools", "uiScale", "reduceMotion",
        "manualHue", "manualDark", "manualSat", "uiFont",
        "pillOpacity", "pillBlur", "topGap", "appGap",
        "notchStyle", "notchFlare", "autoHide", "vimKeys",
        "recordCountdown", "recordDir", "recordFps", "recordQuality",
        "recordCursor", "recordMic", "recordDesktop", "recordNotify", "recordClearedBefore",
        "idleLockMin", "idleScreenOffMin", "idleSuspendMin", "lockOnSuspend", "wakeAnimation", "lockPrivacy", "lockDotsMode",
        "lockFailAction", "lockFailLimit",
        "lockoutThreshold", "lockoutSeconds", "lockoutMax", "lockMedia", "lockViz",
        "lockClock", "lockBattery", "lockLink",
        "weatherCity", "desktopWidgets",
        "desktopWidgetClockEnabled", "desktopWidgetSystemEnabled", "desktopWidgetMoonEnabled",
        "desktopWidgetWeatherEnabled", "desktopWidgetMusicEnabled",
        "desktopWidgetClockStyle", "desktopWidgetMusicStyle", "desktopWidgetDigitalClockStyle",
        "desktopWidgetNotes",
        "desktopWidgetPhoto",
        "privacyPollMs", "privacyDot", "privacyScreen", "privacyAudioIn", "privacyCam", "privacyAudioOut",
        "privacyToneScreen", "privacyToneAudioIn", "privacyToneCam", "privacyToneAudioOut",
        "eventChime", "eventNotify", "musicViz", "vizStyle", "vizFps", "mediaStyle",
        "auraOn", "auraStrength", "auraShadow",
        "gameMode",
        "barEnabled", "barTerminalCommands", "barBottom", "barHeight", "barStyle", "barChips", "barOccupiedTags", "barFontScale",
        "nightLightMode", "nightLightTemp", "nightLightOnMin", "nightLightOffMin",
        "pillRestW", "pillRestH", "pillRestCorner", "pillNotchCorner", "pillHoverPad",
        "pillHoverH", "pillMixerH", "pillLauncherW", "pillLauncherH", "pillClipboardW",
        "pillClipboardH", "pillPowerW", "pillPowerH", "pillBatteryW", "pillMediaH",
        "pillTimerW", "pillTimerH", "pillWallpaperW",
        "pillWallpaperH", "pillSettingsW", "pillKeybindsW", "pillWorkspacesW", "pillStashW",
        "pillSpaceappsW", "pillSysmonW", "pillAppearanceW", "pillUpdatesW", "pillDisplayW",
        "pillInputW", "pillLookW", "pillIdlelockW", "pillAnimationW", "pillRecorderW",
        "pillFontpickerW", "pillWeatherW", "pillPolkitW", "pillOpenCorner", "pillToastW",
        "pillQuickChooseW", "pillQuickChooseH", "pillQuickCountW", "pillQuickCountH",
        "pillDragOverW", "pillDragOverH", "pillGameH", "pillAutoStripH", "memorySaver", "pillSurfaceIdleTimeout",
        "cornerNotchRadius", "cornerNormalRadius", "cornerGameRadius", "motionSpeed",
        "pillCleanupSec", "pillGameUnloadMs", "pillGameSweepSec", "pillHoverGraceMs", "osdHoldMs", "notifMs", "notifLowMs",
        "notifHistoryMax", "notifPopupMax", "notifDedupe", "notifSound", "notifPersist", "liteMode",
        "battLowPct", "battShowPacks", "periphLowNotify", "maxVolume", "wifiScanMs", "btScanMs",
        "calendarIdleReturnMs", "weatherRetryMs", "weatherRefreshMs", "recHistoryMax",
        "sysmonAutoTest",
        "lockPillW", "lockPillH", "lockAvatarSize", "lockBeadMs", "lockBlurSpread",
        "lockBlurDarken", "lockBlurSaturation", "lockBlurVignette", "lockBlurGrain"
    ]

    Timer {
        id: saveTimer
        interval: 120
        onTriggered: file.writeAdapter()
    }
}
