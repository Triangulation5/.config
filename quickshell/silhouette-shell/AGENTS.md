# SilhouetteShell

Qt/QML desktop shell for Hyprland on Quickshell — one pill bar that morphs into
surfaces (calendar, clipboard, mixer, launcher, settings…).

## Conventions

- **Commits**: conventional commits, e.g. `feat(bar): …`, `fix(hypr): …`
- **Test the shell loads**: `qs -p .`
- **Comments**: every comment in QML/JS/GLSL is a `/** … */` doc comment — no
  `//` or `/*`. Every file's header comment states what it is for and any
  non-obvious decision. Python/shell/Lua keep their own idiom.
- **Tokens, never literals**: colours from `services/Theme.qml`, durations from
  `services/Motion.qml`, sizes from flags. Hex literals only in
  `ColorScheme.qml`/`Theme.qml`. One accent colour only.
- **State**: one value, one owner. Anything user-tunable is a flag reachable
  from the settings app; shared field metadata lives in
  `utils/settings/fields.js` (single source of truth for both settings UIs).
- **No `docs/`**: reasoning lives beside the code. `DESIGN.md` is the design
  language (legibility > effect, one body, tokens, one accent, motion explains,
  cost is a design decision); `README.md` covers dependencies and common
  failures.

## Checks before done

- `python3 utils/lint_qml.py` exits 0 (rich-text, bound-scope, untracked,
  doc-comment rules).
- `python3 tests/test_shell_integrity.py` passes.
- Surfaces work with `liteMode` on, `reduceMotion` on, and over light
  wallpapers.

## External dependencies

The shell shells out to tools that degrade gracefully if missing: `nmcli`,
`bluetoothctl`, `upower`, `cliphist`, `wl-clipboard`, `notify-send`, `cava`,
`brightnessctl`, `ddcutil`, `slurp`, `jq`, `curl`, `gpu-screen-recorder` (or
ffmpeg via `utils/recording/portal_capture.py`).

- **Recording on Fedora**: needs full `ffmpeg` (rpmfusion) for `libx264`;
  `ffmpeg-free` fails with "no video encoder was specified".
- **Reload**: `~/.config/scripts/reload.sh` (Super + R). `launch.sh` runs
  `scripts/migrate-state.sh` to move old `ricelin`-era state paths.
