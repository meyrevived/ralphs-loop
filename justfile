# Ralph's Loop orchestration recipes (invoked by bin/ralph and /ralph).
# Public recipes: `run` and `prepare`. All phase recipes are `[private]`.

set shell := ["bash", "-euo", "pipefail", "-c"]

# Recipes and helpers locate lib/, templates/, bin/, extensions/, and fullreview/ through this, never caller cwd.
export RALPH_INSTALL_DIR := justfile_directory()

# Validates prerequisites, acquires <spec_dir>/.lock, creates or resumes the ralph/<spec>
# branch and state.json, runs phases 1-4 once, then loops phases 5-10 until receive-review
# outputs STOP or the 10-iteration cap (iterations 0-9) is reached.
# `from`: brainstorm (default) runs phase 1; plan skips phase 1 and requires a non-empty
# spec-reviewed.md already written by the invoking session (/ralph runs phase 1 itself).

# Run or resume Ralph's Loop for a spec (from: brainstorm|plan)
[no-exit-message]
run spec from="brainstorm":
    #!/usr/bin/env bash
    set -euo pipefail
    spec={{quote(spec)}}
    from={{quote(from)}}
    case "$from" in
        brainstorm|plan) ;;
        *) echo "ERROR: Unknown start phase '$from'. Allowed: brainstorm, plan" >&2; exit 2 ;;
    esac
    source "$RALPH_INSTALL_DIR/lib/spec.sh"
    source "$RALPH_INSTALL_DIR/lib/git.sh"
    source "$RALPH_INSTALL_DIR/lib/state.sh"
    source "$RALPH_INSTALL_DIR/lib/watch.sh"

    missing=()
    for bin in jq git just omp qodo; do
        command -v "$bin" >/dev/null 2>&1 || missing+=("$bin")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        ralph_err "Missing prerequisites: ${missing[*]}. Install them, then rerun."
        exit 1
    fi
    if [ ! -f "$spec" ]; then
        ralph_err "Spec not found: $spec"
        exit 1
    fi
    ralph_resolve_spec "$spec" || exit 1
    export RALPH_STATE_FILE="$RALPH_SPEC_DIR/state.json"
    rerun="ralph $(printf '%q' "$spec")"
    reviewed_spec="$RALPH_SPEC_DIR/spec-reviewed.md"
    if [ "$from" = plan ] && [ ! -f "$RALPH_STATE_FILE" ] && [ ! -s "$reviewed_spec" ]; then
        ralph_err "--from plan needs a non-empty $reviewed_spec. Run the brainstorm first: ralph prepare $(printf '%q' "$spec")"
        exit 1
    fi

    lock="$RALPH_SPEC_DIR/.lock"
    mkdir -p "$RALPH_SPEC_DIR"
    if ! mkdir "$lock" 2>/dev/null; then
        ralph_err "Lock held: $lock. If no ralph run is active for this spec, clear it: rmdir $(printf '%q' "$lock")"
        exit 1
    fi
    trap 'rmdir "$lock" 2>/dev/null || true' EXIT
    # Mark any running phase failed before exiting on INT/TERM so resume knows where to restart; EXIT still releases $lock.
    on_signal() {
        trap - INT TERM
        if [ -f "$RALPH_STATE_FILE" ]; then
            ralph_fail_running_phases
        fi
        ralph_err "Interrupted. Rerun to resume: $rerun"
        exit 130
    }
    trap on_signal INT TERM

    if [ ! -f "$RALPH_STATE_FILE" ]; then
        branch="ralph/$RALPH_SPEC_NAME"
        base=$(ralph_git_first_run "$RALPH_REPO_DIR" "$branch") || exit 1
        pitfalls="$RALPH_WORK_DIR/common-pitfalls.md"
        if [ ! -f "$pitfalls" ]; then
            cat > "$pitfalls" <<'PITFALLSEOF'
    # Common Pitfalls

    Shared across sessions. Read before debugging. Write when you find something new.

    Each entry:
    - **Problem:** what happened
    - **Root cause:** why it happened
    - **Fix:** what resolved it

    ---

    PITFALLSEOF
        fi
        ralph_init_state "$spec" "$RALPH_REPO_DIR" "$RALPH_WORK_DIR" "$RALPH_SPEC_DIR" "$branch" "$base"
        echo "Created branch $branch at $base. Work dir: $RALPH_SPEC_DIR"
    else
        recorded=$(ralph_get spec_path)
        if [ "$recorded" != "$spec" ]; then
            ralph_err "$RALPH_STATE_FILE belongs to a different spec: $recorded (this spec: $spec). Rename one of the spec files."
            exit 1
        fi
        ralph_git_resume_check "$RALPH_REPO_DIR" "$(ralph_get branch)" || exit 1
        ralph_fail_running_phases
        echo "Resuming $(ralph_get branch), iteration $(ralph_get iteration)."
    fi
    # --from plan: the invoking session already wrote the reviewed spec, so phase 1 is done
    if [ "$from" = plan ]; then
        if [ "$(ralph_phase_status brainstorm)" = complete ]; then
            echo "Brainstorm already complete; ignoring --from plan."
        else
            if [ ! -s "$reviewed_spec" ]; then
                ralph_err "--from plan needs a non-empty $reviewed_spec. Run the brainstorm first: ralph prepare $(printf '%q' "$spec")"
                exit 1
            fi
            ralph_set_phase brainstorm complete
            echo "Starting at phase 2: brainstorm complete from $reviewed_spec"
        fi
    fi
    # Re-read every run: editing test_cmd in the spec takes effect on resume
    ralph_set test_cmd "$RALPH_TEST_CMD"

    # Print final run metadata and every needs-discussion verdict from the last review.
    summary() {
        local review
        review=$(ralph_path review)
        echo ""
        echo "=== Ralph's Loop: $(ralph_get run_status) ==="
        echo "Branch:      $(ralph_get branch)"
        echo "Base commit: $(ralph_get base_commit)"
        echo "Iteration:   $(ralph_get iteration)"
        echo "Last review: $review"
        if [ -f "$review" ]; then
            echo "Needs discussion:"
            awk '
                /^## Phase [0-9]+:/ {
                    match($0, /^## Phase [0-9]+/)
                    phase = substr($0, RSTART + 3, RLENGTH - 3)
                }
                /^### / { title = substr($0, 5) }
                /\*\*Verdict:\*\* *needs-discussion/ {
                    q = $0; sub(/.*needs-discussion */, "", q)
                    prefix = phase == "" ? "" : phase " / "
                    print "  - " prefix title ": " q; n++
                }
                END { if (!n) print "  (none)" }
            ' "$review"
        fi
    }

    # Run one phase recipe unless already complete or skipped; record phase status in state.json.
    run_phase() {
        local phase="$1"
        case "$(ralph_phase_status "$phase")" in
            complete|skipped) return 0 ;;
        esac
        ralph_set_phase "$phase" running
        if just --justfile "$RALPH_INSTALL_DIR/justfile" "$phase"; then
            # A recipe may mark itself skipped (e.g. qodo without repository support).
            [ "$(ralph_phase_status "$phase")" = skipped ] || ralph_set_phase "$phase" complete
        else
            ralph_set_phase "$phase" failed
            ralph_err "Phase $phase failed. Fix the cause, then rerun: $rerun"
            exit 1
        fi
    }

    case "$(ralph_get run_status)" in
        complete|halted) summary; exit 0 ;;
    esac
    # Dashboard window, if any: after the lock is held and after the complete|halted early exit, so a
    # rerun that only prints the summary never opens one.
    ralph_watch_autostart "$spec" "$RALPH_SPEC_DIR" "$RALPH_SPEC_NAME"

    for phase in brainstorm plan plan-testing revise; do
        run_phase "$phase"
    done
    while true; do
        for phase in execute verify fullreview qodo receive-review; do
            run_phase "$phase"
        done
        decision=$(grep -oE '\*\*Loop decision:\*\* *(STOP|CONTINUE)' "$(ralph_path review)" | tail -n 1 | grep -oE 'STOP|CONTINUE' || true)
        if [ -z "$decision" ]; then
            ralph_set_phase receive-review failed
            ralph_err "Phase receive-review failed. Fix the cause, then rerun: $rerun"
            exit 1
        fi
        if [ "$decision" = STOP ]; then
            ralph_set run_status complete
            summary
            exit 0
        fi
        # Iterations are numbered from 0: iteration 9 is the 10th execution pass
        if [ "$(ralph_get iteration)" -ge 9 ]; then
            ralph_set run_status halted
            summary
            ralph_err "Iteration limit reached (10 execution passes). Review manually."
            exit 1
        fi
        run_phase fix-plan
        ralph_start_iteration
    done

# Creates no branch, lock, or state.json: /ralph runs phase 1 in the invoking session and
# then calls `run --from plan`. Opens the dashboard when enabled so /ralph shows a waiting
# frame during phase 1. Prints repo_dir=, spec_dir=, prompt=, reviewed_spec=.

# Render the phase 1 brainstorm prompt and print resolved paths
[no-exit-message]
prepare spec:
    #!/usr/bin/env bash
    set -euo pipefail
    spec={{quote(spec)}}
    source "$RALPH_INSTALL_DIR/lib/spec.sh"
    source "$RALPH_INSTALL_DIR/lib/state.sh"
    source "$RALPH_INSTALL_DIR/lib/models.sh"
    source "$RALPH_INSTALL_DIR/lib/watch.sh"

    [ -f "$spec" ] || { ralph_err "Spec not found: $spec"; exit 1; }
    ralph_resolve_spec "$spec" || exit 1
    export RALPH_STATE_FILE="$RALPH_SPEC_DIR/state.json"
    mkdir -p "$RALPH_SPEC_DIR/rendered"
    prompt="$RALPH_SPEC_DIR/rendered/1-brainstorm.md"

    if [ -f "$RALPH_STATE_FILE" ]; then
        source "$RALPH_INSTALL_DIR/lib/render.sh"
        recorded=$(ralph_get spec_path)
        if [ "$recorded" != "$spec" ]; then
            ralph_err "$RALPH_STATE_FILE belongs to a different spec: $recorded (this spec: $spec). Rename one of the spec files."
            exit 1
        fi
        prompt=$(ralph_render 1-brainstorm) || exit 1
    else
        RALPH_RENDER_STATELESS=1 \
        REPO_DIR="$RALPH_REPO_DIR" \
        SPEC_DIR="$RALPH_SPEC_DIR" \
        WORK_DIR="$RALPH_WORK_DIR" \
        ORIGINAL_SPEC="$spec" \
        REVIEWED_SPEC="$RALPH_SPEC_DIR/spec-reviewed.md" \
        MODEL="$(ralph_model brainstorm)" \
        "$RALPH_INSTALL_DIR/lib/render.sh" "$RALPH_INSTALL_DIR/templates/1-brainstorm.md" > "$prompt"
    fi

    # Two template engines walk into a bash recipe: just devours literal brace pairs like cousin
    # Shlomo devours free deli pickles, so build the pair at runtime.
    lb='{'
    if [ ! -s "$prompt" ] || grep -qF "$lb$lb" "$prompt"; then
        ralph_err "Brainstorm prompt is empty or unrendered: $prompt"
        exit 1
    fi
    # Phase 1 has no state.json yet; the dashboard shows a waiting frame until run starts.
    ralph_watch_autostart "$spec" "$RALPH_SPEC_DIR" "$RALPH_SPEC_NAME" "$RALPH_WATCH_PREPARE_WAIT_MS"
    printf 'repo_dir=%s\nspec_dir=%s\nprompt=%s\nreviewed_spec=%s\n' \
        "$RALPH_REPO_DIR" "$RALPH_SPEC_DIR" "$prompt" "$RALPH_SPEC_DIR/spec-reviewed.md"

# Phase 1: Brainstorm the spec — interactive when a terminal is attached (RALPH_INTERACTIVE overrides)
[private]
[no-exit-message]
brainstorm:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 1-brainstorm)
    out=$(ralph_path reviewed_spec)
    model=$(ralph_model brainstorm)
    tools="read,write,edit,bash,grep,glob"

    if ralph_wants_interactive; then
        echo "=== Phase 1: brainstorm — interactive ($model) ==="
        echo "Answer the agent's questions in the session. The loop continues when you exit."
        omp --cwd "$(ralph_get repo_dir)" \
            --add-dir "$(ralph_get work_dir)" \
            --add-dir "$(ralph_get spec_dir)" \
            --add-dir "$(dirname "$(ralph_get spec_path)")" \
            --model "$model" \
            --tools "$tools" \
            --thinking auto \
            --extension "$RALPH_INSTALL_DIR/extensions/phase1-max-thinking.js" \
            "$(cat "$rendered")"
        ralph_require_output "$out"
        exit 0
    fi

    echo "=== Phase 1: brainstorm ($model, headless) ==="
    RALPH_THINKING=auto ralph_omp "$rendered" "$out" "$model" "$tools"

# Phase 2: Write the implementation plan
[private]
[no-exit-message]
plan:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 2-write-plan)
    echo "=== Phase 2: implementation plan ($(ralph_model plan)) ==="
    RALPH_THINKING=auto ralph_omp "$rendered" "$(ralph_path plan)" "$(ralph_model plan)" \
        "read,write,edit,bash,grep,glob"

# Phase 3: Plan the tests (the only phase that defines new test scope)
[private]
[no-exit-message]
plan-testing:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 3-plan-testing)
    echo "=== Phase 3: test plan ($(ralph_model plan-testing)) ==="
    RALPH_THINKING=auto ralph_omp "$rendered" "$(ralph_path plan_testing)" "$(ralph_model plan-testing)" \
        "read,write,edit,bash,grep,glob,eval,task"

# Phase 4: Merge plan and test plan into an executor-ready plan
[private]
[no-exit-message]
revise:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 4-revise-for-executor)
    echo "=== Phase 4: revise for executor ($(ralph_model revise)) ==="
    RALPH_THINKING=auto ralph_omp "$rendered" "$(ralph_path revised_plan)" "$(ralph_model revise)" \
        "read,write,edit,bash,grep,glob"

# Phase 5: Execute the plan (defaults to RALPH_EXECUTE_TIMEOUT=4h; completion marker disabled)
[private]
[no-exit-message]
execute:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    ralph_require_output "$(ralph_path exec_plan)"
    rendered=$(ralph_render 5-execute)
    echo "=== Phase 5: execute $(ralph_path exec_plan) (iteration $(ralph_get iteration), $(ralph_model execute)) ==="
    ralph_omp "$rendered" "$(ralph_path exec_plan)" "$(ralph_model execute)" \
        "read,write,edit,bash,grep,glob,task,wait" "" "${RALPH_EXECUTE_TIMEOUT:-4h}" 0

# Phase 6: Verify task reports in batches of 3
[private]
[no-exit-message]
verify:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    iteration=$(ralph_get iteration)
    review=$(ralph_path review)
    exec_plan=$(ralph_path exec_plan)
    mkdir -p "$(dirname "$review")"
    # Phases 6-9 append to the review file; a leftover from an earlier attempt would carry a stale loop decision
    if [ -f "$review" ]; then
        archive="$(ralph_get spec_dir)/archive"
        mkdir -p "$archive"
        archived="$archive/review-iter$iteration.$(date +%Y%m%dT%H%M%S).md"
        mv "$review" "$archived"
        echo "Archived previous review: $archived"
    fi
    task_count=$(grep -c '^### Task ' "$exec_plan" 2>/dev/null || true)
    task_count=${task_count:-0}
    if [ "$task_count" -eq 0 ]; then
        echo "ERROR: No tasks found in $exec_plan" >&2
        exit 1
    fi
    echo "=== Phase 6: verifying $task_count tasks in batches of 3 ($(ralph_model verify)) ==="
    cfg="$(ralph_get spec_dir)/omp/test-only.yml"
    ralph_write_test_config "$cfg" "$(ralph_get test_cmd)"
    batch_size=3
    batch_num=0
    for (( start=1; start<=task_count; start+=batch_size )); do
        end=$((start + batch_size - 1))
        if [ "$end" -gt "$task_count" ]; then
            end=$task_count
        fi
        batch_num=$((batch_num + 1))
        echo "--- Batch $batch_num: tasks $start–$end ---"
        rendered=$(TASK_RANGE_START=$start TASK_RANGE_END=$end ralph_render 6-verify-reports "6-verify-reports-batch$batch_num")
        RALPH_THINKING=auto ralph_omp "$rendered" "$review" "$(ralph_model verify)" \
            "read,write,edit,bash,grep,glob" "$cfg"
    done

# Phase 7: Full review — ten persona subagents on the phase model, challenger last
[private]
[no-exit-message]
fullreview:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    source "$RALPH_INSTALL_DIR/lib/fullreview.sh"
    review=$(ralph_path review)
    slots=$(ralph_path fullreview_slots)
    mkdir -p "$(dirname "$review")"
    # A rerun must not leave a second set of findings beside the failed attempt's
    ralph_fullreview_drop_section "$review"
    ralph_fullreview_allocate "$slots"
    echo "=== Phase 7: full review, 10 personas ($(ralph_model fullreview)) ==="
    cfg="$(ralph_get spec_dir)/omp/fullreview.yml"
    ralph_write_fullreview_config "$cfg" "$(ralph_get test_cmd)"
    rendered=$(FULLREVIEW_SLOTS="$(cat "$slots")" ralph_render 7-fullreview)
    ralph_omp "$rendered" "$review" "$(ralph_model fullreview)" \
        "read,write,edit,bash,grep,glob,task,wait" "$cfg"
    ralph_fullreview_conclude "$slots" "$review"

# Phase 8: Qodo code review (preflight checks repository support first; marks skipped if unexposed)
[private]
[no-exit-message]
qodo:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    iteration=$(ralph_get iteration)
    review=$(ralph_path review)
    preflight=$(ralph_path qodo_preflight)
    qodo_error=$(ralph_path qodo_error)
    mkdir -p "$(dirname "$review")" "$(dirname "$qodo_error")"
    rm -f "$qodo_error"
    echo "=== Phase 8: Qodo preflight and review ($(ralph_model qodo)) ==="
    set +e
    ralph_qodo_preflight "$(ralph_get repo_dir)" "$(ralph_get base_commit)" "$preflight"
    preflight_rc=$?
    set -e
    if [ "$preflight_rc" -eq 2 ]; then
        locator=$(jq -r '.repository // "unknown"' "$preflight" 2>/dev/null || echo unknown)
        echo "Qodo review skipped: repository '$locator' is not exposed to this account."
        {
            echo ""
            echo "## Phase 8: Qodo review skipped"
            echo ""
            echo "Qodo does not expose \`$locator\` to this account, so no Qodo review was attempted."
            echo "Register the repository in Qodo or rerun with an account that can access it."
        } >> "$review"
        ralph_set_phase qodo skipped
        exit 0
    fi
    if [ "$preflight_rc" -ne 0 ]; then
        exit 1
    fi
    cfg="$(ralph_get spec_dir)/omp/qodo.yml"
    ralph_write_qodo_config "$cfg"
    rendered=$(ralph_render 8-qodo-review)
    ralph_omp "$rendered" "$review" "$(ralph_model qodo)" \
        "read,write,edit,bash,wait,grep,glob" "$cfg"
    if [ -s "$qodo_error" ]; then
        echo "ERROR: Qodo review failed: $(head -n 3 "$qodo_error")" >&2
        exit 1
    fi

# Phase 9: Validate review findings and require '**Loop decision:** STOP|CONTINUE'
[private]
[no-exit-message]
receive-review:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 9-receive-review)
    review=$(ralph_path review)
    echo "=== Phase 9: validate review findings ($(ralph_model receive-review)) ==="
    cfg="$(ralph_get spec_dir)/omp/test-only.yml"
    ralph_write_test_config "$cfg" "$(ralph_get test_cmd)"
    RALPH_THINKING=auto ralph_omp "$rendered" "$review" "$(ralph_model receive-review)" \
        "read,write,edit,bash,grep,glob" "$cfg"
    if ! grep -qE '\*\*Loop decision:\*\* *(STOP|CONTINUE)' "$review" 2>/dev/null; then
        echo "ERROR: No '**Loop decision:** STOP|CONTINUE' line in $review" >&2
        exit 1
    fi

# Phase 10: Plan fixes from valid findings
[private]
[no-exit-message]
fix-plan:
    #!/usr/bin/env bash
    set -euo pipefail
    source "$RALPH_INSTALL_DIR/lib/agent.sh"
    rendered=$(ralph_render 10-plan-fixes)
    echo "=== Phase 10: plan fixes ($(ralph_model fix-plan)) ==="
    RALPH_THINKING=auto ralph_omp "$rendered" "$(ralph_path fix_plan)" "$(ralph_model fix-plan)" \
        "read,write,edit,grep,glob"
