#!/bin/bash
set -u
# An RG DS port may first receive a DRM lease for just the top panel.
# Exit quickly on that attempt: BananaOS retries with both panels released.
if [ -n "${BANANA_DRM_LEASE_FD:-}" ]; then
    echo 'Balatro needs both panels; retry with the Ports game panel disabled.' >&2
    exit 2
fi
APP_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P) || exit 1
mkdir -p "$APP_DIR/logs" "$APP_DIR/cache" "$APP_DIR/saves" || exit 1
LOG="$APP_DIR/logs/banana.log"
exec >"$LOG" 2>&1
printf '[Balatro BananaOS] %s\n' "$(date -Iseconds 2>/dev/null || date)"
if ! grep -qs '^ID=bananaos' /etc/os-release && [ ! -r /etc/banana/board ]; then
    echo "Requires BananaOS. For the original Wayland port use the Blood_roc release."
    exit 2
fi
. "$APP_DIR/platform.sh"
board=$(cat /etc/banana/board 2>/dev/null)
model=$(tr -d '\000' </proc/device-tree/model 2>/dev/null || true)
banana_profile "$board" "$model" || { echo "Unsupported board: $board / $model"; exit 2; }
BALATRO_BANANA_LANG=$(banana_ui_language /data/banana/settings.conf)
export BALATRO_BANANA_LANG
export BALATRO_RGDS_ROOT="$APP_DIR"
export BALATRO_RGDS_SESSION="$APP_DIR/logs/banana"
unset BALATRO_IMPORT_TEST BALATRO_RGDS_TEST BALATRO_DUAL_TEST BALATRO_DUAL_FIXTURE
unset BALATRO_PM_PERF_HUD BALATRO_DUAL_CAPTURE_INTRO BALATRO_DUAL_EVDEV_TOUCH
unset BALATRO_PM_SETUP_FILE BALATRO_PM_BUTTON_MAP_FILE
unset WAYLAND_DISPLAY PULSE_SERVER SDL_AUDIODRIVER
export SDL_VIDEODRIVER=offscreen SDL_BANANA_PANELS=side SDL_BANANA_TOP="${BANANA_TOP:-DSI-2}"
export SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS=1
export LOVE_GRAPHICS_USE_OPENGLES=1 ALSOFT_DRIVERS=alsa
# Use firmware SDL. Never prepend an SDL from the original Wayland package.
GPU_LIB=
case "${BANANA_PORT_GPU_LIB:-}" in
    /run/banana/port-mali-*) [ ! -d "$BANANA_PORT_GPU_LIB" ] || GPU_LIB="$BANANA_PORT_GPU_LIB:" ;;
esac
export LD_LIBRARY_PATH="${GPU_LIB}$APP_DIR/runtime/libs.aarch64:/usr/lib:/lib"
export BALATRO_PM_PERF_OPTIMIZATIONS=1 BALATRO_PM_FPS_CAP=60
export XDG_DATA_HOME="$APP_DIR/saves" XDG_CONFIG_HOME="$APP_DIR/saves"
if ! grep -aFqs SDL_BANANA_PANELS /usr/lib/libSDL2-2.0.so.0; then
    echo "This firmware does not provide BananaOS dual-panel SDL. Update BananaOS."
    exit 2
fi
LOVE="$APP_DIR/runtime/love.aarch64"
[ -r "$LOVE" ] || exit 2
chmod +x "$LOVE" 2>/dev/null || true
printf '[Balatro BananaOS] %s, each panel %sx%s, top %s\n' "$model" "$BALATRO_BANANA_W" "$BALATRO_BANANA_H" "$SDL_BANANA_TOP"
for knob in /sys/devices/platform/*joypad*/rumble_enable; do
    if [ -r "$knob" ]; then
        IFS= read -r enabled < "$knob" || enabled=unknown
        printf '[banana-rumble] kernel enabled=%s\n' "$enabled"
        break
    fi
done
BUILD_ID=$(cat "$APP_DIR/installer/build-id.txt") || exit 2
case "$BUILD_ID" in *[!a-f0-9]*|"") exit 2;; esac
[ "${#BUILD_ID}" -eq 64 ] || exit 2
BUILD_ID="$BUILD_ID-banana4-$BALATRO_BANANA_W"
GAME_DIR="$APP_DIR/cache/love/balatro-dual-installer/builds/$BUILD_ID/game"

child=
panel=
cleanup() {
    if [ -n "$child" ]; then
        kill -TERM "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
    fi
    restore_touch_control
    # run-port owns the idle state; on exit its one-panel helper restores both backlights.
    # On a direct launch no panel marker is consumed or touched.
}
. "$APP_DIR/dual_touch.sh"
trap cleanup EXIT
trap 'exit 143' TERM
trap 'exit 130' INT
trap 'exit 129' HUP
# Follow the platform's established dual-panel contract; don't remove the marker before a write succeeds.
if [ -r /run/banana/panel-off ]; then
    IFS= read -r panel </run/banana/panel-off || true
    case "$panel" in /sys/class/backlight/*)
        if [ -w "$panel/bl_power" ] && printf '0\n' >"$panel/bl_power"; then
            rm -f /run/banana/panel-off
        fi ;;
    esac
fi
run_child() {
    "$@" &
    child=$!
    wait "$child"
    rc=$?
    child=
    return "$rc"
}
cd "$APP_DIR" || exit 1
if ! run_child env XDG_DATA_HOME="$APP_DIR/cache" XDG_CONFIG_HOME="$APP_DIR/cache" "$LOVE" "$APP_DIR/installer"; then
    echo '[Balatro BananaOS] setup did not succeed'
    exit 2
fi
if [ ! -f "$GAME_DIR/main.lua" ] || [ "$(cat "$GAME_DIR/../ready.txt" 2>/dev/null)" != "$BUILD_ID" ]; then
    echo '[Balatro BananaOS] verified cache not found'
    exit 2
fi
run_child "$LOVE" "$GAME_DIR"
rc=$?
printf "[Balatro BananaOS] game exit=%s\n" "$rc"
exit "$rc"
