#!/usr/bin/env bash
# Optional dashboard window launcher (gnome-terminal + bin/ralph-watch). Sourced by the `run` and
# `prepare` recipes in justfile (never by the private phase recipes). Every failure is a WARNING
# and returns 0: the loop's behavior, state, artifacts, and exit status never depend on the window.
#
# Key environment variables:
#   RALPH_INSTALL_DIR            (required by ralph_watch_autostart) install root for bin/ralph-watch
#   RALPH_WATCH                  1|yes|true forces launch, 0|no|false disables; auto (default)
#                                enables launch when DISPLAY or WAYLAND_DISPLAY is non-empty
#   RALPH_WATCH_COLOR            0|no|false omits --color; default (1) passes --color to override
#                                an inherited NO_COLOR in the parent tool shell
#   RALPH_WATCH_PREPARE_WAIT_MS  wait budget passed as RALPH_WATCH_WAIT_MS by `prepare` (default 24h)
#   DISPLAY, WAYLAND_DISPLAY     checked by ralph_watch_enabled in auto mode

# ralph_watch_enabled
# Returns 0 when dashboard autostart is enabled, 1 otherwise.
# Any value other than 0|no|false or 1|yes|true falls back to auto (graphical session check).
ralph_watch_enabled() {
    case "${RALPH_WATCH:-auto}" in
        0|no|false) return 1 ;;
        1|yes|true) return 0 ;;
        *)
            if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
                return 0
            fi
            return 1
            ;;
    esac
}

# ralph_watch_running <pid file>
# Returns 0 if <spec_dir>/watch.pid exists, parses a non-empty .pid, and kill -0 succeeds;
# returns 1 for missing, malformed, or stale pid files.
ralph_watch_running() {  # $1 = pid file path
    local pidfile="$1" pid
    if [ ! -f "$pidfile" ]; then return 1; fi
    if ! pid=$(jq -r '.pid // empty' "$pidfile" 2>/dev/null); then return 1; fi
    if [ -z "$pid" ]; then return 1; fi
    kill -0 "$pid" 2>/dev/null
}

# Phase 1 via `/ralph` runs in the invoking session and writes no state.json until
# `ralph <spec> --from plan` starts. A dashboard opened by `prepare` therefore waits for
# state.json; 86400000 ms (24h) covers an interactive brainstorm without leaving a stale window.
RALPH_WATCH_PREPARE_WAIT_MS=${RALPH_WATCH_PREPARE_WAIT_MS:-86400000}

# ralph_watch_autostart <spec path> <spec dir> <spec name> [wait ms]
# Spawns bin/ralph-watch in a detached gnome-terminal window (setsid, bounded by `timeout 10` so
# a wedged display server cannot stall the loop). No-op when disabled or when <spec dir>/watch.pid
# already points to a live watcher. When [wait ms] is supplied, passes it via RALPH_WATCH_WAIT_MS.
# Always returns 0; missing gnome-terminal or launch errors print a WARNING with a manual command.
ralph_watch_autostart() {  # $1 = spec path, $2 = spec dir, $3 = spec name, [$4 = wait ms]
    local spec="$1" spec_dir="$2" spec_name="$3" wait_ms="${4:-}" manual
    # The status encoding is functional, and a NO_COLOR inherited from the tool shell
    # would make the window unreadable. RALPH_WATCH_COLOR=0 opts out.
    local color_flag="--color"
    local -a color_args=("$color_flag")
    case "${RALPH_WATCH_COLOR:-1}" in
        0|no|false) color_flag=""; color_args=() ;;
    esac
    local -a launch=(setsid gnome-terminal --window --title="Ralph: $spec_name" --
                     "$RALPH_INSTALL_DIR/bin/ralph-watch" "${color_args[@]}" "$spec")
    if [ -n "$wait_ms" ]; then
        manual="RALPH_WATCH_WAIT_MS=$wait_ms ralph watch${color_flag:+ $color_flag} $(printf '%q' "$spec")"
        launch=(setsid env "RALPH_WATCH_WAIT_MS=$wait_ms" gnome-terminal --window
                --title="Ralph: $spec_name" -- "$RALPH_INSTALL_DIR/bin/ralph-watch" "${color_args[@]}" "$spec")
    else
        manual="ralph watch${color_flag:+ $color_flag} $(printf '%q' "$spec")"
    fi
    if ! ralph_watch_enabled; then return 0; fi
    if ralph_watch_running "$spec_dir/watch.pid"; then return 0; fi
    if ! command -v gnome-terminal >/dev/null 2>&1; then
        echo "WARNING: gnome-terminal not found; no dashboard window. Run it yourself: $manual" >&2
        return 0
    fi
    if ! timeout 10 "${launch[@]}" >/dev/null 2>&1; then
        echo "WARNING: could not open the dashboard window. Run it yourself: $manual" >&2
    fi
    return 0
}
