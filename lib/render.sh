#!/usr/bin/env bash
# Prompt template renderer (dual-mode: executable or sourced library).
#   Direct execution: render.sh <template>  -> writes rendered prompt to stdout.
#   Sourced:          sets RALPH_LIB_DIR, sources lib/state.sh and lib/models.sh,
#                     and defines ralph_render and ralph_require_output.
# Env vars read:
#   RALPH_STATE_FILE        Path to state.json (required unless RALPH_RENDER_STATELESS=1).
#   RALPH_RENDER_STATELESS  When 1, skips the state.json existence check (used by ralph prepare).
#   RALPH_INSTALL_DIR       Install root for default QODO_CAPTURE and FULLREVIEW_DIR paths
#                           (defaults to parent of RALPH_LIB_DIR).
#   Placeholder overrides   Any non-empty env var matching a {{KEY}} placeholder overrides the
#                           state.json lookup (except REPO_NAME and SPEC_NAME, which are always
#                           derived from REPO_DIR and ORIGINAL_SPEC). Non-state placeholders:
#                           QODO_CAPTURE, FULLREVIEW_DIR, FULLREVIEW_SLOTS (default ""),
#                           TASK_RANGE_START (default 1), TASK_RANGE_END (default 999).

RALPH_LIB_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$RALPH_LIB_DIR/state.sh"
source "$RALPH_LIB_DIR/models.sh"

# ralph_render <name> [out]
# Renders templates/<name>.md into <spec_dir>/rendered/<out>.md (<out> defaults
# to <name>) and prints the rendered path. Returns 1 if rendering fails, the
# output is empty, or any unrendered '{{' token remains.
ralph_render() {
    local name="$1" out="${2:-$1}" rendered
    rendered="$(ralph_get spec_dir)/rendered/$out.md"
    mkdir -p "$(dirname "$rendered")"
    "$RALPH_LIB_DIR/render.sh" "$RALPH_LIB_DIR/../templates/$name.md" > "$rendered" || return 1
    if [ ! -s "$rendered" ] || grep -qF '{{' "$rendered"; then
        echo "ERROR: Phase $(ralph_get current_phase) prompt is empty or unrendered: $rendered" >&2
        return 1
    fi
    echo "$rendered"
}

# ralph_require_output <file>
# Fails (returns 1, error on stderr naming current_phase) if <file> is missing or empty.
ralph_require_output() {
    if [ ! -s "$1" ]; then
        echo "ERROR: Phase $(ralph_get current_phase) did not write $1" >&2
        return 1
    fi
}

# Library mode stops here; direct execution renders <template> to stdout.
if [ "${BASH_SOURCE[0]}" != "$0" ]; then
    return 0
fi

set -euo pipefail
TEMPLATE="$1"

# val <env_var> <fallback cmd...>
# Prints ${!<env_var>} when non-empty; otherwise executes <fallback cmd...> to
# read from state.json. Lets `ralph prepare` render the phase 1 prompt before
# any state or branch exists.
val() {
    local name="$1"; shift
    if [ -n "${!name:-}" ]; then
        printf '%s' "${!name}"
    else
        "$@"
    fi
}

# In stateless mode (`ralph prepare`), state.json does not exist yet. `val` below still
# knocks on its door for any unset placeholder and survives on Bash `set -e` ignoring
# command-substitution exits inside argument lists — ugly as Uncle Motl's 1984 Buick,
# and somehow just as dependable.
if [ "${RALPH_RENDER_STATELESS:-0}" != 1 ] && [ ! -f "$RALPH_STATE_FILE" ]; then
    echo "ERROR: No state file at $RALPH_STATE_FILE" >&2
    exit 1
fi

# Literal split/join substitution via jq instead of sed: values containing |, &, \, or
# newlines pass through without waking anyone up at 3 AM to debug a spec named `a&b`.
jq -Rsj \
    --arg REPO_DIR "$(val REPO_DIR ralph_get repo_dir)" \
    --arg SPEC_DIR "$(val SPEC_DIR ralph_get spec_dir)" \
    --arg WORK_DIR "$(val WORK_DIR ralph_get work_dir)" \
    --arg ORIGINAL_SPEC "$(val ORIGINAL_SPEC ralph_get spec_path)" \
    --arg REVIEWED_SPEC "$(val REVIEWED_SPEC ralph_path reviewed_spec)" \
    --arg PLAN "$(val PLAN ralph_path plan)" \
    --arg PLAN_TESTING "$(val PLAN_TESTING ralph_path plan_testing)" \
    --arg REVISED_PLAN "$(val REVISED_PLAN ralph_path revised_plan)" \
    --arg EXEC_PLAN "$(val EXEC_PLAN ralph_path exec_plan)" \
    --arg REVIEW "$(val REVIEW ralph_path review)" \
    --arg FIX_PLAN "$(val FIX_PLAN ralph_path fix_plan)" \
    --arg QODO_PREFLIGHT "$(val QODO_PREFLIGHT ralph_path qodo_preflight)" \
    --arg QODO_CONTEXT "$(val QODO_CONTEXT ralph_path qodo_context)" \
    --arg QODO_ERROR "$(val QODO_ERROR ralph_path qodo_error)" \
    --arg QODO_CAPTURE "${QODO_CAPTURE:-${RALPH_INSTALL_DIR:-$(dirname "$RALPH_LIB_DIR")}/bin/qodo-capture}" \
    --arg FULLREVIEW_DIR "${FULLREVIEW_DIR:-${RALPH_INSTALL_DIR:-$(dirname "$RALPH_LIB_DIR")}/fullreview}" \
    --arg FULLREVIEW_SLOTS "${FULLREVIEW_SLOTS:-}" \
    --arg REPO_NAME "$(basename "$(val REPO_DIR ralph_get repo_dir)")" \
    --arg SPEC_NAME "$(basename "$(val ORIGINAL_SPEC ralph_get spec_path)" .md)" \
    --arg PITFALLS "$(val PITFALLS ralph_path pitfalls)" \
    --arg MODEL "$(val MODEL ralph_model "$(ralph_get current_phase)")" \
    --arg BASE_COMMIT "$(val BASE_COMMIT ralph_get base_commit)" \
    --arg BRANCH "$(val BRANCH ralph_get branch)" \
    --arg ITERATION "$(val ITERATION ralph_get iteration)" \
    --arg TEST_CMD "$(val TEST_CMD ralph_get test_cmd)" \
    --arg TASK_RANGE_START "${TASK_RANGE_START:-1}" \
    --arg TASK_RANGE_END "${TASK_RANGE_END:-999}" \
    'reduce ($ARGS.named | to_entries[]) as $e (.; split("{{" + $e.key + "}}") | join($e.value))' \
    "$TEMPLATE"
