#!/usr/bin/env bash
# state.json access. Requires RALPH_STATE_FILE.

PHASE_ORDER=("brainstorm" "plan" "plan-testing" "revise" "execute" "verify" "qodo" "receive-review" "fix-plan")
LOOP_PHASES=("execute" "verify" "qodo" "receive-review" "fix-plan")

ralph_init_state() {
    local spec="$1" repo="$2" work="$3" sdir="$4" branch="$5" base="$6"
    # jq --arg escapes quotes/backslashes in user-supplied values
    jq -n --arg spec "$spec" --arg repo "$repo" --arg work "$work" --arg sdir "$sdir" \
        --arg branch "$branch" --arg base "$base" '{
      spec_path: $spec,
      repo_dir: $repo,
      work_dir: $work,
      spec_dir: $sdir,
      branch: $branch,
      base_commit: $base,
      iteration: 0,
      run_status: "active",
      current_phase: "brainstorm",
      phases: {
        "brainstorm": {status: "pending"},
        "plan": {status: "pending"},
        "plan-testing": {status: "pending"},
        "revise": {status: "pending"},
        "execute": {status: "pending"},
        "verify": {status: "pending"},
        "qodo": {status: "pending"},
        "receive-review": {status: "pending"},
        "fix-plan": {status: "pending"}
      }
    }' > "$RALPH_STATE_FILE"
}

ralph_get() {
    jq -r --arg k "$1" 'getpath($k | split("."))' "$RALPH_STATE_FILE"
}

ralph_jq_update() {
    local tmp
    tmp=$(mktemp "$RALPH_STATE_FILE.XXXXXX")
    jq "$@" "$RALPH_STATE_FILE" > "$tmp" && mv "$tmp" "$RALPH_STATE_FILE"
}

ralph_set() {
    ralph_jq_update --arg k "$1" --arg v "$2" 'setpath($k | split("."); $v)'
}

ralph_phase_status() {
    jq -r --arg p "$1" '.phases[$p].status' "$RALPH_STATE_FILE"
}

ralph_set_phase() {
    ralph_require_phase "$1"
    ralph_jq_update --arg p "$1" --arg s "$2" '.phases[$p].status = $s | .current_phase = $p'
}

ralph_fail_running_phases() {
    ralph_jq_update '.phases |= map_values(if .status == "running" then .status = "failed" else . end)'
}

ralph_require_phase() {
    local phase="$1" p
    for p in "${PHASE_ORDER[@]}"; do
        if [ "$p" = "$phase" ]; then
            return 0
        fi
    done
    echo "ERROR: Unknown phase '$phase'. Valid: ${PHASE_ORDER[*]}" >&2
    exit 1
}

ralph_start_iteration() {
    local p
    ralph_jq_update '.iteration += 1 | .current_phase = "execute"'
    for p in "${LOOP_PHASES[@]}"; do
        ralph_jq_update --arg p "$p" '.phases[$p].status = "pending"'
    done
}

# Absolute artifact paths, derived from state
ralph_path() {
    local sdir iter
    sdir=$(ralph_get spec_dir)
    iter=$(ralph_get iteration)
    case "$1" in
        reviewed_spec) echo "$sdir/spec-reviewed.md" ;;
        plan)          echo "$sdir/plan.md" ;;
        plan_testing)  echo "$sdir/plan-testing.md" ;;
        revised_plan)  echo "$sdir/plan-revised.md" ;;
        exec_plan)
            if [ "$iter" -eq 0 ]; then
                echo "$sdir/plan-revised.md"
            else
                echo "$sdir/iter-$((iter - 1))/fix-plan.md"
            fi ;;
        review)        echo "$sdir/iter-$iter/review.md" ;;
        fix_plan)      echo "$sdir/iter-$iter/fix-plan.md" ;;
        qodo_preflight) echo "$sdir/iter-$iter/qodo-preflight.json" ;;
        qodo_context)  echo "$sdir/iter-$iter/qodo-context.json" ;;
        qodo_error)    echo "$sdir/iter-$iter/qodo-error.txt" ;;
        pitfalls)      echo "$(ralph_get work_dir)/common-pitfalls.md" ;;
        *) echo "ERROR: unknown path '$1'" >&2; return 1 ;;
    esac
}
