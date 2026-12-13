#!/usr/bin/env bash
# state.json persistence, phase lifecycle transitions, iteration rollover, and
# derived artifact path resolution.
# Requires env var: RALPH_STATE_FILE (path to <spec_dir>/state.json; read by all
# helpers except ralph_utc_now and ralph_require_phase).
# Defines globals: PHASE_ORDER (all 10 phases) and LOOP_PHASES (the 6 phases
# repeated per iteration). Both arrays are mirrored in bin/ralph-watch.

PHASE_ORDER=("brainstorm" "plan" "plan-testing" "revise" "execute" "verify" "fullreview" "qodo" "receive-review" "fix-plan")
LOOP_PHASES=("execute" "verify" "fullreview" "qodo" "receive-review" "fix-plan")

# ralph_init_state <spec> <repo> <work> <sdir> <branch> <base>
# Creates or overwrites $RALPH_STATE_FILE with a fresh initial state:
# iteration 0, run_status "active", current_phase "brainstorm", all 10 phases
# "pending", and an empty history array (populated by ralph_start_iteration).
# test_cmd is not initialized here; justfile writes it via ralph_set on every
# run so spec edits take effect on resume.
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
        "fullreview": {status: "pending"},
        "qodo": {status: "pending"},
        "receive-review": {status: "pending"},
        "fix-plan": {status: "pending"}
      },
      history: []
    }' > "$RALPH_STATE_FILE"
}

# ralph_get <dot.path>
# Prints the value at dot-separated key path <dot.path> via jq -r ("null" if absent).
ralph_get() {
    jq -r --arg k "$1" 'getpath($k | split("."))' "$RALPH_STATE_FILE"
}

# ralph_jq_update <jq args...>
# Applies a jq filter to $RALPH_STATE_FILE via a sibling temp file and atomic mv.
# Replacing the file changes its inode on every write, which bin/ralph-watch uses
# for change detection.
ralph_jq_update() {
    local tmp
    tmp=$(mktemp "$RALPH_STATE_FILE.XXXXXX")
    jq "$@" "$RALPH_STATE_FILE" > "$tmp" && mv "$tmp" "$RALPH_STATE_FILE"
}

# ralph_set <dot.path> <value>
# Sets dot-separated key path <dot.path> to JSON string <value> in $RALPH_STATE_FILE.
ralph_set() {
    ralph_jq_update --arg k "$1" --arg v "$2" 'setpath($k | split("."); $v)'
}

# ralph_phase_status <phase>
# Prints .phases[<phase>].status from $RALPH_STATE_FILE ("null" if absent).
ralph_phase_status() {
    jq -r --arg p "$1" '.phases[$p].status' "$RALPH_STATE_FILE"
}

# ISO-8601 UTC timestamp shared by phase records and history.recorded_at.
ralph_utc_now() {
    date -u +%Y-%m-%dT%H:%M:%SZ
}

# ralph_set_phase <phase> <status>
# Validates <phase> (exiting 1 if unknown), sets .current_phase to <phase>, and
# updates .phases[<phase>] status and timestamps: running sets started_at and
# clears finished_at; complete|failed|skipped sets finished_at (preserving
# started_at); pending resets the phase object and clears both timestamps; any
# other status updates only status. A rerun replaces the prior attempt's timestamps.
ralph_set_phase() {
    ralph_require_phase "$1"
    local phase="$1" status="$2" now
    now=$(ralph_utc_now)
    case "$status" in
        running)
            ralph_jq_update --arg p "$phase" --arg s "$status" --arg t "$now" \
                '.phases[$p] = ((.phases[$p] // {}) + {status: $s, started_at: $t}) | del(.phases[$p].finished_at) | .current_phase = $p' ;;
        complete|failed|skipped)
            ralph_jq_update --arg p "$phase" --arg s "$status" --arg t "$now" \
                '.phases[$p] = ((.phases[$p] // {}) + {status: $s, finished_at: $t}) | .current_phase = $p' ;;
        pending)
            ralph_jq_update --arg p "$phase" --arg s "$status" \
                '.phases[$p] = {status: $s} | .current_phase = $p' ;;
        *)
            ralph_jq_update --arg p "$phase" --arg s "$status" \
                '.phases[$p] = ((.phases[$p] // {}) + {status: $s}) | .current_phase = $p' ;;
    esac
}

# ralph_fail_running_phases
# Marks every phase currently in status "running" as "failed" with finished_at
# set to current UTC time. Used on INT/TERM and when resuming after an unclean exit.
ralph_fail_running_phases() {
    ralph_jq_update --arg t "$(ralph_utc_now)" \
        '.phases |= map_values(if .status == "running" then .status = "failed" | .finished_at = $t else . end)'
}

# ralph_require_phase <phase>
# Succeeds if <phase> is in PHASE_ORDER; otherwise prints an error to stderr and
# terminates the shell with exit 1 (not return 1).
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

# ralph_start_iteration
# Begins the next loop iteration: archives the finished iteration's phase
# statuses and timestamps into .history, increments .iteration, sets
# .current_phase to "execute", and resets LOOP_PHASES to pending without timestamps.
ralph_start_iteration() {
    local p
    # Dashboard-only: the loop never reads history back. Captured before the reset so the
    # finished iteration's phase statuses survive. '.history // []' covers pre-history state files.
    ralph_jq_update --arg ts "$(ralph_utc_now)" \
        '.history = ((.history // []) + [{iteration: .iteration, recorded_at: $ts, phases: .phases}])'
    # Advance the iteration counter and enter the execute phase.
    ralph_jq_update '.iteration += 1 | .current_phase = "execute"'
    # Reset each loop phase so the new iteration starts clean and carries no stale timestamps.
    for p in "${LOOP_PHASES[@]}"; do
        ralph_jq_update --arg p "$p" '.phases[$p] = {status: "pending"}'
    done
}

# ralph_path <key>
# Prints the absolute path for a symbolic artifact key derived from spec_dir,
# iteration, and work_dir in $RALPH_STATE_FILE, or returns 1 for an unknown key.
# Note: exec_plan resolves to plan-revised.md on iteration 0 and
# iter-<iteration - 1>/fix-plan.md afterwards (mirrored in bin/ralph-watch).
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
        fullreview_dir)   echo "$sdir/fullreview" ;;
        fullreview_slots) echo "$sdir/iter-$iter/fullreview-slots.tsv" ;;
        qodo_preflight) echo "$sdir/iter-$iter/qodo-preflight.json" ;;
        qodo_context)  echo "$sdir/iter-$iter/qodo-context.json" ;;
        qodo_error)    echo "$sdir/iter-$iter/qodo-error.txt" ;;
        pitfalls)      echo "$(ralph_get work_dir)/common-pitfalls.md" ;;
        *) echo "ERROR: unknown path '$1'" >&2; return 1 ;;
    esac
}
