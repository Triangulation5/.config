pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Shared session flags persisted to a small JSON file and watched for external
 * change, so every shell daemon (pill, lock) reads and writes the same
 * Do-Not-Disturb and Keep-Awake state live without a second notification server
 * or idle inhibitor. Toggling in one surface updates the others on the next file
 * event, and the state survives a daemon restart.
 */
Singleton {
    id: root

    property alias dnd: adapter.dnd
    property alias dndCritical: adapter.dndCritical
    property alias keepAwake: adapter.keepAwake
    property alias time12h: adapter.time12h
    property alias clockSeconds: adapter.clockSeconds
    property alias showGlyphs: adapter.showGlyphs
    /**
     * The shell's design language: "washi" (the paper-flat look the shell was
     * built around) or "material" (Google's Material 3 / Material You shapes
     * and motion). Read by services/Style.qml. It is separate from
     * `paletteMode`: the palette decides colors; the style decides geometry and
     * motion.
     */
    property alias style: adapter.style
    property alias paletteMode: adapter.paletteMode
    /**
     * Which static palette the shell draws from when paletteMode is "static":
     * "legacy" (the shell's original theme, whose unparseable colour strings
     * paint the body black, and the default so nothing changes until you ask)
     * or "vague" (a proper port of the vague.nvim palette). Read by
     * services/ColorScheme.qml; dynamic and manual ignore it, because those
     * palettes are generated from the wallpaper and are already valid. Accented
     * keeps it: the wallpaper supplies only the accents, and this picks the
     * body and text they sit on.
     */
    property alias colorScheme: adapter.colorScheme
    /**
     * Material You options for the Dynamic palette. `dynamicScheme` is one of
     * matugen's scheme variants (tonal-spot, vibrant, expressive, …),
     * `dynamicContrast` its -1..1 contrast level, `dynamicMode` auto/light/dark
     * (auto becomes matugen's `smart`), and `dynamicPrefer` which colour
     * matugen takes when an image offers several. `surfaceRole` re-centres the
     * shell's surface ramp on an M3 role, and `containerSaturation` scales the
     * container chroma (0 flat grey, 1 the vague default, 2 Material's tint).
     * Static and manual palettes ignore all six. Accented uses the four that
     * shape the accent (scheme, contrast, prefer, container saturation); it
     * pins the mode to dark and the surface role to the neutral default, since
     * its surfaces come from the static scheme.
     */
    property alias dynamicScheme: adapter.dynamicScheme
    property alias dynamicContrast: adapter.dynamicContrast
    property alias dynamicMode: adapter.dynamicMode
    property alias dynamicPrefer: adapter.dynamicPrefer
    property alias containerSaturation: adapter.containerSaturation
    property alias surfaceRole: adapter.surfaceRole
    property alias wallpaperDir: adapter.wallpaperDir
    /** True when the session explicitly forced non-Rust fallback mode (e.g. no Rust toolchain). */
    readonly property bool rustDisabledByEnv: Quickshell.env("SILHOUETTE_NO_NATIVE") === "1"
        || Quickshell.env("SILHOUETTE_FORCE_SHELL") === "1"
        || Quickshell.env("SILHOUETTE_FORCE_PYTHON") === "1"
    /** Effective Rust preference: on when enabled in settings and not disabled by session env. */
    readonly property bool useRustTools: adapter.useRustTools && !root.rustDisabledByEnv
    property alias uiScale: adapter.uiScale
    property alias reduceMotion: adapter.reduceMotion
    property alias manualHue: adapter.manualHue
    property alias manualDark: adapter.manualDark
    property alias manualSat: adapter.manualSat
    property alias uiFont: adapter.uiFont
    property alias pillOpacity: adapter.pillOpacity
    property alias pillBlur: adapter.pillBlur
    property alias topGap: adapter.topGap
    property alias appGap: adapter.appGap
    property alias notchStyle: adapter.notchStyle
    property alias notchFlare: adapter.notchFlare
    property alias autoHide: adapter.autoHide
    property alias vimKeys: adapter.vimKeys
    property alias recordCountdown: adapter.recordCountdown
    property alias recordDir: adapter.recordDir
    property alias recordFps: adapter.recordFps
    property alias recordQuality: adapter.recordQuality
    property alias recordCursor: adapter.recordCursor
    property alias recordMic: adapter.recordMic
    property alias recordDesktop: adapter.recordDesktop
    property alias recordNotify: adapter.recordNotify
    property alias recordClearedBefore: adapter.recordClearedBefore
    property alias idleLockMin: adapter.idleLockMin
    property alias idleScreenOffMin: adapter.idleScreenOffMin
    property alias idleSuspendMin: adapter.idleSuspendMin
    property alias lockOnSuspend: adapter.lockOnSuspend
    property alias wakeAnimation: adapter.wakeAnimation
    property alias lockPrivacy: adapter.lockPrivacy
    property alias lockDotsMode: adapter.lockDotsMode
    property alias lockFailAction: adapter.lockFailAction
    property alias lockFailLimit: adapter.lockFailLimit
    property alias lockoutThreshold: adapter.lockoutThreshold
    property alias lockoutSeconds: adapter.lockoutSeconds
    property alias lockoutMax: adapter.lockoutMax
    property alias lockMedia: adapter.lockMedia
    property alias lockViz: adapter.lockViz
    property alias lockClock: adapter.lockClock
    property alias lockBattery: adapter.lockBattery
    property alias lockLink: adapter.lockLink
    property alias osdOff: adapter.osdOff
    property alias osdTime: adapter.osdTime
    property alias notifSecs: adapter.notifSecs
    property alias notifMuted: adapter.notifMuted
    property alias weatherCity: adapter.weatherCity
    property alias desktopWidgets: adapter.desktopWidgets
    property alias desktopWidgetClockEnabled: adapter.desktopWidgetClockEnabled
    property alias desktopWidgetSystemEnabled: adapter.desktopWidgetSystemEnabled
    property alias desktopWidgetMoonEnabled: adapter.desktopWidgetMoonEnabled
    property alias desktopWidgetWeatherEnabled: adapter.desktopWidgetWeatherEnabled
    property alias desktopWidgetMusicEnabled: adapter.desktopWidgetMusicEnabled
    property alias desktopWidgetClockStyle: adapter.desktopWidgetClockStyle
    property alias desktopWidgetMusicStyle: adapter.desktopWidgetMusicStyle
    property alias desktopWidgetDigitalClockStyle: adapter.desktopWidgetDigitalClockStyle
    property alias desktopWidgetNotes: adapter.desktopWidgetNotes
    property alias desktopWidgetPhoto: adapter.desktopWidgetPhoto
    /**
     * How often the privacy indicator re-reads PipeWire, in ms. One second by
     * default: a dot that takes ten seconds to appear is not an indicator, and
     * a probe measures 12.9 ms, so the tick is affordable. Each check is a
     * process spawn — raise this to trade detection speed back for idle CPU.
     *
     * Screen capture does not go through this at all: it reads the recorder
     * directly and is exact the instant a recording starts. See
     * `services/Privacy.qml`.
     */
    property alias privacyPollMs: adapter.privacyPollMs
    /** Master switch for the pill's privacy dot; off draws nothing and stops probing. */
    property alias privacyDot: adapter.privacyDot
    /** Report a screen recording. Not polled, so it is free. */
    property alias privacyScreen: adapter.privacyScreen
    /**
     * Report audio arriving from a device. Off by default, and deliberately so:
     * the most reliable consumer of a microphone is a visualiser like cava,
     * which holds it open all session, so an always-on capture row pins the dot
     * lit and teaches you to ignore it. On for anyone who would rather see it.
     */
    property alias privacyAudioIn: adapter.privacyAudioIn
    /** Report a live camera. */
    property alias privacyCam: adapter.privacyCam
    /**
     * Report audio being played. Off by default: a speaker in use is somebody
     * listening to something, and every media player would light a dot that
     * then means nothing.
     */
    property alias privacyAudioOut: adapter.privacyAudioOut
    /** Per-source dot tones: a swatch name, or "auto" for the source's own. */
    property alias privacyToneScreen: adapter.privacyToneScreen
    property alias privacyToneAudioIn: adapter.privacyToneAudioIn
    property alias privacyToneCam: adapter.privacyToneCam
    property alias privacyToneAudioOut: adapter.privacyToneAudioOut
    property alias eventChime: adapter.eventChime
    property alias eventNotify: adapter.eventNotify
    property alias musicViz: adapter.musicViz
    property alias vizStyle: adapter.vizStyle
    property alias vizFps: adapter.vizFps
    property alias mediaStyle: adapter.mediaStyle
    property alias auraOn: adapter.auraOn
    property alias auraStrength: adapter.auraStrength
    property alias auraShadow: adapter.auraShadow
    property alias gameMode: adapter.gameMode
    /**
     * The shell's second presentation: the minimal DWM-style bar in
     * modules/bar. While it is on the pill is not built at all, so the two
     * never share the top edge and the bar does not pay for the pill's tree. /
     */
    property alias barEnabled: adapter.barEnabled
    /** Add PATH commands to the minimal bar's launcher, using a detected terminal. */
    property alias barTerminalCommands: adapter.barTerminalCommands
    /** Anchor the minimal bar to the bottom edge instead of the top. */
    property alias barBottom: adapter.barBottom
    /** Minimal bar strip height, in logical px, scaled by uiScale where it draws. */
    property alias barHeight: adapter.barHeight
    /** Minimal bar look: "theme" follows the palette, "accent" fills with it, "plain" drops the backdrop. */
    property alias barStyle: adapter.barStyle
    property alias barChips: adapter.barChips
    /**
     * dwm's occupied-tag mark on the minimal bar: a small rectangle under the
     * digit of every workspace that has windows open on it. Bar-only — the
     * pill's dots never read it — and on by default, matching dwm.
     */
    property alias barOccupiedTags: adapter.barOccupiedTags
    property alias barFontScale: adapter.barFontScale
    property alias nightLightMode: adapter.nightLightMode
    property alias nightLightTemp: adapter.nightLightTemp
    property alias nightLightOnMin: adapter.nightLightOnMin
    property alias nightLightOffMin: adapter.nightLightOffMin
    /**
     * pill geometry and lifecycle: one flag per tunable size the pill ships
     * with
     */
    property alias pillRestW: adapter.pillRestW
    property alias pillRestH: adapter.pillRestH
    property alias pillRestCorner: adapter.pillRestCorner
    property alias pillNotchCorner: adapter.pillNotchCorner
    property alias pillHoverPad: adapter.pillHoverPad
    property alias pillHoverH: adapter.pillHoverH
    property alias pillMixerH: adapter.pillMixerH
    property alias pillLauncherW: adapter.pillLauncherW
    property alias pillLauncherH: adapter.pillLauncherH
    property alias pillClipboardW: adapter.pillClipboardW
    property alias pillClipboardH: adapter.pillClipboardH
    property alias pillPowerW: adapter.pillPowerW
    property alias pillPowerH: adapter.pillPowerH
    property alias pillBatteryW: adapter.pillBatteryW
    property alias pillMediaH: adapter.pillMediaH
    property alias pillTimerW: adapter.pillTimerW
    property alias pillTimerH: adapter.pillTimerH
    property alias pillWallpaperW: adapter.pillWallpaperW
    property alias pillWallpaperH: adapter.pillWallpaperH
    property alias pillSettingsW: adapter.pillSettingsW
    property alias pillKeybindsW: adapter.pillKeybindsW
    property alias pillWorkspacesW: adapter.pillWorkspacesW
    property alias pillStashW: adapter.pillStashW
    property alias pillSpaceappsW: adapter.pillSpaceappsW
    property alias pillSysmonW: adapter.pillSysmonW
    property alias pillAppearanceW: adapter.pillAppearanceW
    property alias pillUpdatesW: adapter.pillUpdatesW
    property alias pillDisplayW: adapter.pillDisplayW
    property alias pillInputW: adapter.pillInputW
    property alias pillLookW: adapter.pillLookW
    property alias pillIdlelockW: adapter.pillIdlelockW
    property alias pillAnimationW: adapter.pillAnimationW
    property alias pillRecorderW: adapter.pillRecorderW
    property alias pillFontpickerW: adapter.pillFontpickerW
    property alias pillWeatherW: adapter.pillWeatherW
    property alias pillPolkitW: adapter.pillPolkitW
    property alias pillOpenCorner: adapter.pillOpenCorner
    property alias pillToastW: adapter.pillToastW
    property alias pillQuickChooseW: adapter.pillQuickChooseW
    property alias pillQuickChooseH: adapter.pillQuickChooseH
    property alias pillQuickCountW: adapter.pillQuickCountW
    property alias pillQuickCountH: adapter.pillQuickCountH
    property alias pillDragOverW: adapter.pillDragOverW
    property alias pillDragOverH: adapter.pillDragOverH
    property alias pillGameH: adapter.pillGameH
    property alias pillAutoStripH: adapter.pillAutoStripH
    property alias memorySaver: adapter.memorySaver
    property alias pillSurfaceIdleTimeout: adapter.pillSurfaceIdleTimeout
    /**
     * The shell's own timings, sizes and motion — constants that used to be
     * minutes-of-thought baked into the components that use them (the corner
     * overlay's radii, the lock surface's box, every duration Motion hands
     * out). Same reason the pill's geometry is flags: what the settings app
     * cannot reach is not a setting, it is a rebuild. /
     */
    property alias cornerNotchRadius: adapter.cornerNotchRadius
    property alias cornerNormalRadius: adapter.cornerNormalRadius
    property alias cornerGameRadius: adapter.cornerGameRadius
    property alias motionSpeed: adapter.motionSpeed
    property alias pillCleanupSec: adapter.pillCleanupSec
    property alias pillGameUnloadMs: adapter.pillGameUnloadMs
    property alias pillGameSweepSec: adapter.pillGameSweepSec
    property alias pillHoverGraceMs: adapter.pillHoverGraceMs
    property alias osdHoldMs: adapter.osdHoldMs
    property alias notifMs: adapter.notifMs
    property alias notifLowMs: adapter.notifLowMs
    property alias notifHistoryMax: adapter.notifHistoryMax
    property alias notifPopupMax: adapter.notifPopupMax
    property alias notifDedupe: adapter.notifDedupe
    property alias notifSound: adapter.notifSound
    property alias notifPersist: adapter.notifPersist
    /**
     * Notification ids whose inbox row the reader has opened, comma separated.
     * A string rather than a list because the adapter has no `var` property and
     * this is the only place in the file that would need one.
     *
     * Scoped to a *reload*, not a reboot. Quickshell restores the tracked
     * notifications across an in-place config reload with their ids intact, so
     * without this a row being read snapped shut every time the shell
     * hot-reloaded -- which it does on every file save in this repo. A restart
     * hands out new ids, and Notifs.pruneExpandedEntries drops whatever no
     * longer matches a live notification, so nothing stale can reopen.
     */
    property alias notifOpenEntries: adapter.notifOpenEntries
    /** Performance: one switch for the shell's expensive GPU layers. */
    property alias liteMode: adapter.liteMode
    property alias lockPillW: adapter.lockPillW
    property alias lockPillH: adapter.lockPillH
    property alias lockAvatarSize: adapter.lockAvatarSize
    property alias lockBeadMs: adapter.lockBeadMs
    /**
     * The lock backdrop's blur and grade. Spread is the blur's reach; darken,
     * saturation, vignette and grain are what BlurredShot's grade shader lays
     * over the blurred grab — the constants that used to live in
     * modules/lock/BlurredShot.qml and its grade.frag. All five are Lock Screen
     * settings, so the whole backdrop look is tunable from the settings app. /
     */
    property alias lockBlurSpread: adapter.lockBlurSpread
    property alias lockBlurDarken: adapter.lockBlurDarken
    property alias lockBlurSaturation: adapter.lockBlurSaturation
    property alias lockBlurVignette: adapter.lockBlurVignette
    property alias lockBlurGrain: adapter.lockBlurGrain
    /**
     * Thresholds and cadences that used to be literals in the components that
     * use them: the two battery warnings, the wifi/bluetooth rescan gaps, the
     * calendar strip's idle return, the weather refresh pair and the recording
     * list's cap. Same reason the lock's own numbers are flags — what the
     * settings app cannot reach is not a setting. /
     */
    property alias battLowPct: adapter.battLowPct
    property alias battShowPacks: adapter.battShowPacks
    property alias periphLowNotify: adapter.periphLowNotify
    property alias maxVolume: adapter.maxVolume
    property alias wifiScanMs: adapter.wifiScanMs
    property alias btScanMs: adapter.btScanMs
    property alias calendarIdleReturnMs: adapter.calendarIdleReturnMs
    property alias lockClockIdleMs: adapter.lockClockIdleMs
    property alias weatherRetryMs: adapter.weatherRetryMs
    property alias weatherRefreshMs: adapter.weatherRefreshMs
    property alias recHistoryMax: adapter.recHistoryMax
    /**
     * Whether opening the system monitor runs its network speed test on its
     * own, or waits for the card's Test button. Off by default.
     */
    property alias sysmonAutoTest: adapter.sysmonAutoTest

    /**
     * True once the flag file has been read, or has been found absent and the
     * defaults written in its place. Surfaces that have to be right on their
     * first frame — the bar/pill choice in `BarSwap` is the one — wait on this
     * rather than acting on the adapter's declared defaults.
     *
     * `blockLoading` does not make the adapter synchronous: it only blocks a
     * direct `text()`/`data()` read, and the JsonAdapter is filled from the
     * load's `dataChanged` signal without ever asking for one. The file is read
     * on a worker thread, so the shell's root is built before the real values
     * land. This latches on the load's own completion, which is after the
     * adapter has been deserialized.
     */
    readonly property bool ready: root.loadSettled

    /** Latched by the FileView handlers below; see `ready`. */
    property bool loadSettled: false

    /**
     * Values that are on disk only because an older default wrote them, as
     * `{key: {from, to}}`.
     *
     * The stored value always beats the declared default, so moving a default
     * in the schema reaches only a fresh install -- which is precisely not the
     * machine that needs it. Anyone who ran the shell since a flag was
     * introduced carries that flag's first default on disk until something
     * moves it, and this is that something.
     *
     * It lives here rather than in the settings app's mirror because this
     * singleton is built by the shell on every session, while the mirror is
     * only built once the settings window is opened -- a migration that waited
     * on that would leave the dot slow for as long as nobody visited Settings.
     *
     * Narrow on purpose: a row moves only when it holds exactly the old
     * default, so a value someone deliberately picked is left alone unless it
     * happens to be that number.
     */
    readonly property var superseded: ({
        privacyPollMs: { from: 10000, to: 1000 }
    })

    /**
     * Move any row still holding a superseded default. Assigning goes through
     * `onAdapterUpdated`, so the file is rewritten on the spot and the next
     * read sees the new value; running twice is a no-op because the guard is
     * the old value.
     */
    function migrateSuperseded() {
        for (var key in root.superseded) {
            var rule = root.superseded[key];
            if (adapter[key] === rule.from)
                adapter[key] = rule.to;
        }
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/silhouette/flags.json"
        blockLoading: true
        watchChanges: true
        printErrors: false

        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        onLoaded: {
            root.migrateSuperseded();
            root.loadSettled = true;
        }
        onLoadFailed: function(error) {
            if (error === FileViewError.FileNotFound)
                writeAdapter();
            root.loadSettled = true;
        }

        JsonAdapter {
            id: adapter
            property bool dnd: false
            /** Whether a critical-urgency notification still pops while Do-Not-Disturb is on. */
            property bool dndCritical: true
            property bool keepAwake: false
            property bool time12h: true
            property bool clockSeconds: false
            property bool showGlyphs: false
            /** Design language: "washi" or "material". See services/Style.qml. */
            property string style: "washi"
            property string paletteMode: "static"
            /** Which static palette the shell paints from: "legacy" or "vague". */
            property string colorScheme: "legacy"
            /** Material You options for the Dynamic palette. */
            property string dynamicScheme: "auto"
            property real dynamicContrast: 0
            property string dynamicMode: "auto"
            property string dynamicPrefer: "saturation"
            /** Container saturation multiplier (0.0-2.0) — 1.0 = default vague blend. */
            property real containerSaturation: 1.0
            /**
             * Which M3 role the shell's base surface uses. "default" is the
             * neutral elevation ramp; the container roles tint the window and
             * the text ramp is rebuilt from that role's own on-container ink.
             */
            property string surfaceRole: "default"
            /**
             * Folder the wallpaper strip reads and picks land in. Kept exactly
             * as typed, so a leading ~ is expanded by whoever reads it —
             * Walls.wpDir in the shell, wallpaper.sh in the scripts — because a
             * tilde that arrives in a value is never expanded by the shell and
             * would otherwise be taken as a relative path. Empty means
             * autodetect: ~/Pictures first, then an existing collection in
             * ~/Pictures/rice-wallpapers, ~/Pictures/Wallpapers,
             * ~/Pictures/wallpapers, ~/Wallpapers or ~/wallpapers, else
             * ~/Pictures again (see wallpaper.sh for the chain). Lives in user
             * state so an in-app update never clobbers a custom folder.
             */
            property string wallpaperDir: ""
            /** Use Silhouette's optimized Rust tools when Rust is installed. */
            property bool useRustTools: true
            property real uiScale: 1.1
            property bool reduceMotion: false
            property int manualHue: 0
            property bool manualDark: true
            property real manualSat: 0.5
            property string uiFont: "JetBrainsMono Nerd Font Mono"
            property real pillOpacity: 1.0
            property bool pillBlur: true
            /** Top margin as a fraction of the shipped 8px. 0 sits the pill flush to the screen edge. */
            property real topGap: 0.7
            /** Pill-to-window band as a fraction of the shipped 12px. 0 tucks the windows flush under the pill. */
            property real appGap: 1.0
            /** True renders the pill as a notch-style bar (ears out, square top corners); false keeps the rounded pill. */
            property bool notchStyle: false
            /** Notch ear flare offset (px). Higher flares both notch ears out. */
            property real notchFlare: 1
            /** Retract the pill off the top edge until the pointer touches it. */
            property bool autoHide: false
            /** hjkl navigation instead of arrow keys in the pill menus. */
            property bool vimKeys: true
            property int recordCountdown: 5
            property string recordDir: ""
            property int recordFps: 60
            property string recordQuality: "high"
            property bool recordCursor: true
            property bool recordMic: true
            property bool recordDesktop: true
            /** Announce a finished recording with a notification (modules/recording). */
            property bool recordNotify: true
            property real recordClearedBefore: 0
            property int idleLockMin: 3
            property int idleScreenOffMin: 0
            property int idleSuspendMin: 0
            /** Lock the screen when suspending / sleeping the system. */
            property bool lockOnSuspend: false
            /** Play circular grow reveal when waking from Power Menu -> Sleep. */
            property bool wakeAnimation: true
            /**
             * Redact the lock screen until the session is authenticated: the
             * now-playing text and art, the wifi network name and the account's
             * real name each give way to a neutral placeholder. Off by default —
             * a lock screen a passer-by can read is not doing its job, but the
             * default here is behaviour, not advice: existing sessions keep the
             * lock they already had until they opt in from Settings › Lock Screen.
             */
            property bool lockPrivacy: false
            /** Lock-screen password bead entrance: "drop", "pulse", or "gpixel". */
            property string lockDotsMode: "gpixel"
            /**
             * What the lock does once the wrong-password streak reaches
             * `lockFailLimit`: "none" leaves only the time lockout, while "logout",
             * "reboot" and "shutdown" end the session through the same calls the
             * power surface makes. Defaults to "logout" — a keyboard left in
             * front of a locked screen ends the session rather than being left to
             * keep guessing. Read by modules/lock/Auth.qml.
             */
            property string lockFailAction: "logout"
            /**
             * Consecutive wrong passwords before `lockFailAction` runs. Counted
             * from the last successful unlock (that is what clears the streak),
             * and cleared again once the action fires, so a session that comes
             * back does not trip on its first mistake.
             */
            property int lockFailLimit: 10
            /**
             * AOSP-style retry lockout, read by modules/lock/Auth.qml: after
             * `lockoutThreshold` consecutive failures the field locks for
             * `lockoutSeconds`, doubling per repeat and capped at `lockoutMax`.
             * Distinct from the escalation above — the wait applies even with
             * `lockFailAction` set to "none".
             */
            property int lockoutThreshold: 5
            property int lockoutSeconds: 30
            property int lockoutMax: 600
            /**
             * Show the now-playing card on the lock screen while a player is
             * active. Read by modules/lock/LockPlayer.qml; `lockPrivacy` above
             * still decides whether its track details are legible.
             */
            property bool lockMedia: true
            /**
             * The lock screen's audio-reactive glow — its own cava capture, not
             * the pill's (services/Cava.qml). Independent of `musicViz`: a
             * locked screen can glow with the pill's visualizer switched off.
             */
            property bool lockViz: true
            /** Big time and date on the lock. Read by modules/lock/Content.qml. */
            property bool lockClock: true
            /** The lock's battery glance (modules/lock/BatterySurface.qml). */
            property bool lockBattery: true
            /** The lock's wifi/bluetooth glance (modules/lock/LinkSurface.qml). */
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
             * The dot's tone for each source: a swatch name from
             * `ColorScheme.privacySwatches`, or "auto" for that source's own
             * tone. A string rather than a colour because the palette stays the
             * palette's business — the settings app offers the same six
             * swatches the shell paints from, so a pick can never land on a
             * colour that no longer exists.
             */
            property string privacyToneScreen: "auto"
            property string privacyToneAudioIn: "auto"
            property string privacyToneCam: "auto"
            property string privacyToneAudioOut: "auto"
            /**
             * Calendar reminder effects, read by services/Events.qml: a timed
             * event's start plays an alarm chime and posts a desktop
             * notification. Each can be switched off on its own; the event is
             * still marked fired either way, so it never repeats.
             */
            property bool eventChime: true
            property bool eventNotify: true
            property bool musicViz: true
            /** Rest-pill spectrum renderer: bars, centered bars, or the flowing string. */
            property string vizStyle: "bars"
            /** Spectrum capture framerate (the pill EQ is visually identical at 30). */
            property int vizFps: 60
            /** Now-playing card backdrop: "bleed" blurred album art over a wallpaper-derived tint, "wash" the legacy warm tint, or "none" fully transparent. */
            property string mediaStyle: "bleed"
            /** Rest-pill ambient aura: the cover's colour bled around the pill. Off on mediaStyle "none" whatever this says, and off by default so a fresh install gets the bare pill until it is asked for. */
            property bool auraOn: false
            /** Multiplier on the backdrop mode's base aura opacity (bleed 0.32, wash 0.18). */
            property real auraStrength: 1.0
            /** Whether the cover's dominant colour also darkens the pill's shadow. */
            property bool auraShadow: true
            property bool gameMode: false
            property bool barEnabled: false
            property bool barTerminalCommands: false
            /**
             * Which edge the minimal bar owns. The bar still replaces the pill
             * either way; this only decides whether its band is reserved at the
             * top or the bottom of the output.
             */
            property bool barBottom: false
            property real barHeight: 35
            property string barStyle: "theme"
            /** Subtle rounded backdrops behind the bar's status readouts. */
            property bool barChips: false
            /** dwm's occupied-tag rectangle under workspaces with windows open (bar only). */
            property bool barOccupiedTags: true
            /**
             * Multiplies every readout's type on the minimal bar — tags, title,
             * status blocks and clock — so the strip can be read from further
             * back. The band's height is its own flag (Bar height), so a larger
             * type does not drag a taller strip along with it.
             */
            property real barFontScale: 1.0
            property string nightLightMode: "scheduled"
            property int nightLightTemp: 3600
            property int nightLightOnMin: 1200
            property int nightLightOffMin: 420
            /**
             * Pill geometry and lifecycle. Each is the shipped size in logical
             * pixels, multiplied by uiScale where the pill draws it, so the
             * app's sliders change the surface itself rather than a global
             * zoom. /
             */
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
            /** Height of the wake strip auto-hide leaves at the top edge, in logical px. */
            property real pillAutoStripH: 5
            /**
             * Memory saver: free a closed surface's object tree once its own
             * idle tier has passed (see the tier table in Pill.qml). Off holds
             * every closed surface resident for the rest of the session, so
             * reopening one is instant at the cost of the memory it keeps.
             */
            property bool memorySaver: true
            /**
             * Base tail in seconds for a closed surface. The two heaviest
             * surfaces (wallpaper, mixer) are reclaimed at exactly this; every
             * other surface gets double, so a quick re-toggle stays instant.
             * Floored at 10 s by Pill.qml, and only consulted while memory
             * saver is on.
             */
            property int pillSurfaceIdleTimeout: 12
            /** Screen-corner overlay: the radius each mode rounds the display to. */
            property real cornerNotchRadius: 12
            property real cornerNormalRadius: 8
            property real cornerGameRadius: 0
            /** Multiplier on every duration the shell's own motion hands out. */
            property real motionSpeed: 1.0
            /** How often the pill sweeps for surfaces to evict, in seconds. */
            property int pillCleanupSec: 10
            /**
             * Game mode's override of the memory saver above. While the mode is
             * on, Pill.qml reclaims a closed surface `pillGameUnloadMs` after it
             * closes instead of after its tier tail, and runs the eviction sweep
             * at most every `pillGameSweepSec` seconds — the desktop hands its
             * memory back to the game as fast as the close animations allow, even
             * with the saver itself off. Flags rather than constants so the
             * Timers page's read-only note reports the same numbers the shell
             * applies rather than a copy that could drift from them.
             */
            property int pillGameUnloadMs: 1000
            property int pillGameSweepSec: 2
            /** Grace before the pill collapses after the pointer leaves it. */
            property int pillHoverGraceMs: 300
            /** How long a volume, brightness or track overlay stays up. */
            property int osdHoldMs: 1800
            /** Pill flashes switched off: volume, brightness, battery, workspace, record, play (play and pause) and song. */
            property var osdOff: []
            /** Multiplier on how long every pill flash stays. */
            property real osdTime: 1.0
            /** Seconds a notification card stays in the pill; low urgency gets five eighths of it. */
            property real notifSecs: 4
            /** App names whose notifications skip the pill and only land in the inbox. */
            property var notifMuted: []
            /** How long a notification popup stays, by urgency. */
            property int notifMs: 6000
            property int notifLowMs: 4000
            /** Cap on the notification inbox's history list. */
            property int notifHistoryMax: 50
            /** Most notification popups stacked at once. */
            property int notifPopupMax: 3
            /**
             * Collapse a repeat of a notification that is already on screen
             * instead of stacking a second identical popup. The repeat is still
             * tracked, so the tray's group count still climbs.
             */
            property bool notifDedupe: true
            /** Play a blip for each notification shown. Off by default. */
            property bool notifSound: false
            /** Persist notification history in XDG_RUNTIME_DIR across shell reloads. Off by default. */
            property bool notifPersist: false
            /** Open inbox rows, by notification id. See the alias above. */
            property string notifOpenEntries: ""
            /**
             * Skip the shell's expensive GPU layers — the now-playing bleed
             * blur, the ambient aura blur, the Ame bead's blur, the pill's
             * closing blur, the tooltip/tray shadows and the lock backdrop's
             * blur and grain. Everything still works; it draws flat. Intended
             * for integrated GPUs, where those layers are the frame budget.
             */
            property bool liteMode: false
            /**
             * Low-battery warning threshold, shared by both warnings so the
             * laptop's and a peripheral's cannot drift: services/Battery.qml
             * flags a discharging battery at or below this, and
             * services/Peripherals.qml raises one notify-send per device when
             * it falls to it.
             */
            property int battLowPct: 20
            /** Show individual BAT0/BAT1 rows in the battery surface on multi-pack laptops. */
            property bool battShowPacks: false
            /** Notify once when a peripheral falls to `battLowPct` and is not charging. */
            property bool periphLowNotify: true
            /**
             * Ceiling the mixer's volume slider reaches, in percent. Above 100
             * lets the sink run past unity, which PipeWire allows; the shell's
             * own OSD and the mixer's readout follow it.
             */
            property int maxVolume: 100
            /**
             * Rescan gaps for the control center's link panels, in ms —
             * modules/controlcenter/LinkWifi.qml and LinkBt.qml.
             */
            property int wifiScanMs: 10000
            property int btScanMs: 25000
            /** How long the calendar strip hovers a day before gliding back to today. */
            property int calendarIdleReturnMs: 2000
            /**
             * How long an expanded lock clock stays up before it puts itself
             * away again. Long enough to read the date and seconds off it,
             * short enough that walking away from the keyboard does not leave
             * the lockscreen stuck in its other mode.
             */
            property int lockClockIdleMs: 7000
            /**
             * Weather cadence, in ms: while the machine has never been located
             * it retries every `weatherRetryMs` so a transient geolocation
             * failure heals quickly, else it refreshes the forecast every
             * `weatherRefreshMs`.
             */
            property int weatherRetryMs: 30000
            property int weatherRefreshMs: 1200000
            /** How many recent recordings the recorder's list looks up. */
            property int recHistoryMax: 40
            /**
             * Run the system monitor's Cloudflare speed test the moment the
             * surface opens. Off by default: a run moves tens of megabytes, so
             * the card waits for its Test button unless this is turned on.
             */
            property bool sysmonAutoTest: false
            /** The lock screen's password pill and avatar, in logical px. */
            property real lockPillW: 176
            property real lockPillH: 42
            property real lockAvatarSize: 120
            /** One password bead's flourish/delete animation. */
            property int lockBeadMs: 350
            /** Blur spread of the lock screen's wallpaper backdrop. */
            property real lockBlurSpread: 2.4
            /** How much the blurred backdrop is darkened (1 = untouched). */
            property real lockBlurDarken: 0.62
            /** Colour saturation of the backdrop (1 = untouched, 0 = greyscale). */
            property real lockBlurSaturation: 1.0
            /** How much darkness gathers at the backdrop's edges (0 = flat). */
            property real lockBlurVignette: 0.14
            /** Film grain mixed into the backdrop, as a 0-1 amplitude (0 = clean). */
            property real lockBlurGrain: 0.012
        }
    }

    /** Shared path to the compiled `silhouette-tools` Rust binary. */
    readonly property string rustBin: Quickshell.env("HOME") + "/.config/scripts/bin/silhouette-tools"

    /**
     * Touched by `scripts/build-rust-tools.sh` once a background build finishes,
     * so services that fell back while `silhouette-tools` was compiling re-arm
     * their Rust fast paths without waiting for a shell restart.
     */
    FileView {
        id: rustReadyFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/silhouette-rust-ready"
        watchChanges: true
        printErrors: false
        onLoadFailed: setText("0")
        onFileChanged: {
            if (root.useRustTools)
                root.useRustToolsChanged();
        }
    }
}
