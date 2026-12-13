#!/usr/bin/env bash
# Usage: render.sh <template>. Requires RALPH_STATE_FILE.
# When sourced, defines ralph_render and ralph_require_output instead.

RALPH_LIB_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$RALPH_LIB_DIR/state.sh"
source "$RALPH_LIB_DIR/models.sh"

# Renders templates/<name>.md into <spec dir>/rendered/<out>.md and prints the rendered path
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

ralph_require_output() {
    if [ ! -s "$1" ]; then
        echo "ERROR: Phase $(ralph_get current_phase) did not write $1" >&2
        return 1
    fi
}

if [ "${BASH_SOURCE[0]}" != "$0" ]; then
    return 0
fi

set -euo pipefail
TEMPLATE="$1"

# Non-empty environment value wins; otherwise read state. Lets `ralph prepare` render the
# phase 1 prompt before any state or branch exists.
val() {
    local name="$1"; shift
    if [ -n "${!name:-}" ]; then
        printf '%s' "${!name}"
    else
        "$@"
    fi
}

if [ "${RALPH_RENDER_STATELESS:-0}" != 1 ] && [ ! -f "$RALPH_STATE_FILE" ]; then
    echo "ERROR: No state file at $RALPH_STATE_FILE" >&2
    exit 1
fi

# Literal split/join substitution: values containing | & \ or newlines pass through unchanged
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
