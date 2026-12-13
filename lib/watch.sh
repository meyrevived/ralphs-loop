#!/usr/bin/env bash
# Optional dashboard window. Sourced by the run recipe only, so `ralph prepare` and the private
# phase recipes never spawn one. Every failure is a WARNING: the loop's behavior, state,
# artifacts, and exit status never depend on the window.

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

ralph_watch_running() {  # $1 = pid file path
    local pidfile="$1" pid
    if [ ! -f "$pidfile" ]; then return 1; fi
    if ! pid=$(jq -r '.pid // empty' "$pidfile" 2>/dev/null); then return 1; fi
    if [ -z "$pid" ]; then return 1; fi
    kill -0 "$pid" 2>/dev/null
}

# Phase 1 runs in the invoking session and writes no state. A dashboard opened by
# `prepare` therefore waits for the deterministic run; 24h covers an interactive
# brainstorm without leaving a stale window forever.
RALPH_WATCH_PREPARE_WAIT_MS=${RALPH_WATCH_PREPARE_WAIT_MS:-86400000}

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
