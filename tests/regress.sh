#!/usr/bin/env bash
# Regression test suite for Ralph's Loop.
#
# Usage:
#   ./tests/regress.sh
#   Exits 0 when all checks pass, 1 when any check fails.
#
# Scope:
#   - install.sh symlink installation, guards, --standards-dir, and --uninstall
#   - bin/ralph CLI wrapper, `ralph prepare`, `ralph watch`, and `--from plan`
#   - Full 10-phase loop orchestration, model routing/overrides, Qodo preflight,
#     phase 7 fullreview (vendored persona blob hashes + slots.sh), multi-iteration
#     rollover/history/limit, failure/resume/timeout, and git/lock/spec guards
#   - bin/ralph-watch (--once rendering, durations, statuses, tasks, ANSI styling,
#     truncation, CLI guards, live helper units, autostart, PID/PTY lifecycle)
#   - extensions/phase1-max-thinking.js hook behavior (when `node` is on PATH)
#
# Environment & requirements:
#   - Runs offline with stubbed `omp`, `qodo`, and `gnome-terminal` inside a
#     throwaway `mktemp -d` directory removed on EXIT. No network or model calls.
#   - Requires: bash, git, jq, just, python3, timeout, GNU grep (-P).
#   - Optional: node (if absent, the phase-1 extension checks are skipped).
set -u

CLONE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
T="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$T"' EXIT
SYSPATH="$PATH"
pass=0
fail=0

# Assert a shell condition and record PASS/FAIL; dumps up to 40 lines of $out on failure.
# Args: $1 = check label, $2 = shell condition string passed to eval.
ck() {
    if eval "$2"; then
        echo "PASS  $1"
        pass=$((pass + 1))
    else
        echo "FAIL  $1"
        [ -n "${out:-}" ] && printf '      | %s\n' "${out//$'\n'/$'\n      | '}" | tail -n 40
        fail=$((fail + 1))
    fi
}

# --- stubs -----------------------------------------------------------------
# Fake `omp` and `qodo` binaries prepended to PATH so the suite runs offline.
mkdir -p "$T/stubs"
cat > "$T/stubs/omp" <<'EOF'
#!/usr/bin/env bash
# Stub omp binary. Phase comes from RALPH_PHASE_NAME (set by lib/agent.sh); outputs go to
# RALPH_PHASE_OUTPUT. Interactive phase 1 passes no phase env and takes the prompt as its
# last positional argument.
# Fault-injection env vars: STUB_LOG, STUB_PHASE_LOG, STUB_FAIL_PHASE, STUB_SKIP_OUTPUT,
# STUB_NO_MARKER, STUB_SLEEP_PHASE, STUB_STOP_AT, STUB_NO_DECISION, STUB_NO_TASKS,
# STUB_FULLREVIEW_MISSING, STUB_FULLREVIEW_BAD, STUB_FULLREVIEW_NO_SECTION.
set -u
last=""
for a in "$@"; do last="$a"; done
phase="${RALPH_PHASE_NAME:-}"
if [ -n "$phase" ]; then
    prompt=$(cat)
else
    prompt="$last"
fi
out="${RALPH_PHASE_OUTPUT:-}"
model="" tools="" config="" max_time="" max_cost=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --model) model="${2:-}"; shift 2 ;;
        --tools) tools="${2:-}"; shift 2 ;;
        --config) config="${2:-}"; shift 2 ;;
        --max-time) max_time="${2:-}"; shift 2 ;;
        --max-cost) max_cost="${2:-}"; shift 2 ;;
        --mode|--cwd|--add-dir|--approval-mode) shift 2 ;;
        -p|--no-session|--no-lsp) shift ;;
        *) shift ;;
    esac
done
if [ -z "$phase" ]; then
    echo "omp interactive" >> "$STUB_LOG"
    target=$(sed -n 's/^\*\*Output:\*\* //p' <<<"$prompt" | head -n 1)
    if [ -n "$target" ] && [ "${STUB_SKIP_OUTPUT:-}" != brainstorm ]; then
        mkdir -p "$(dirname "$target")"
        printf '# Reviewed\n\n## Goals\nG1. interactive answer\n' > "$target"
    fi
    exit 0
fi
source "$RALPH_INSTALL_DIR/lib/state.sh"
iter=$(ralph_get iteration)
echo "omp $phase $iter $model" >> "$STUB_LOG"
[ -n "${STUB_PHASE_LOG:-}" ] && printf '%s|%s|%s|%s\n' "$phase" "$model" "$tools" "$config" >> "$STUB_PHASE_LOG"
[ "${STUB_SLEEP_PHASE:-}" = "$phase" ] && { touch "$STUB_LOG.sleeping"; exec sleep 30; }

echo "not json"
printf '{"type":"session","version":3,"id":"stub"}\n'
printf '{"type":"message_start","message":{"role":"assistant","provider":"stub","model":"%s","content":[]}}\n' "$model"
printf '{"type":"tool_execution_start","toolName":"write","args":{"path":"/stub/%s"}}\n' "$phase"
printf '{"type":"tool_execution_end","toolName":"write","result":{"content":[{"type":"text","text":"ok"}]},"isError":false}\n'
printf '{"type":"turn_end","message":{"role":"assistant","usage":{"input":10,"output":5,"cost":{"total":0.01}}}}\n'
printf '{"type":"agent_end","isTerminal":true}\n'

write_out() {
    [ -n "$out" ] || return 0
    mkdir -p "$(dirname "$out")"
}
if [ "${STUB_SKIP_OUTPUT:-}" != "$phase" ]; then
    case "$phase" in
        brainstorm)
            write_out
            printf '# Reviewed\n\n## Goals\nG1. do the thing\n' > "$out" ;;
        plan)
            write_out
            printf '# Plan\n\n### Task 1: a\n### Task 2: b\n' > "$out" ;;
        plan-testing)
            write_out
            printf '# Test Plan\n\n### Test Task 1: cover a\n' > "$out" ;;
        revise)
            write_out
            if [ -n "${STUB_NO_TASKS:-}" ]; then
                printf '# none\n' > "$out"
            else
                printf '# Revised\n\n### Task 1: a\n### Task 2: b\n### Task 3: c\n### Task 4: d\n' > "$out"
            fi ;;
        execute)
            echo "change $iter" > "$(ralph_get repo_dir)/change-$iter.txt" ;;
        verify)
            write_out
            printf '# Code Review Comments\n\n### Finding 1: scope\n' >> "$out" ;;
        fullreview)
            write_out
            # The rendered prompt lists "<skill><TAB><path>" for every persona; write what the
            # subagents would. MISSING writes no file ("all" = none), BAD writes an invalid one.
            while IFS=$'\t' read -r skill path; do
                case " ${STUB_FULLREVIEW_MISSING:-} " in *" $skill "*|*" all "*) continue ;; esac
                mkdir -p "$(dirname "$path")"
                case " ${STUB_FULLREVIEW_BAD:-} " in
                    *" $skill "*) printf 'half a review\n' > "$path" ;;
                    *) printf -- '---\nskill: %s\n---\n## Verdict\nno findings\n\n## Findings\n\n## Coverage\nstub\n' "$skill" > "$path" ;;
                esac
            done < <(grep -P '^[a-z][a-z-]*\t/.*__r[0-9]+\.md$' <<<"$prompt")
            [ -n "${STUB_FULLREVIEW_NO_SECTION:-}" ] || printf '## Phase 7: Full Review\n\n**Challenger:** completed\n\nNo findings.\n' >> "$out" ;;
        qodo)
            write_out
            printf '## Phase 8: Qodo Review\n\nNo findings.\n' >> "$out" ;;
        receive-review)
            write_out
            printf '**Verdict:** needs-discussion (is X in scope?)\n' >> "$out"
            if [ -z "${STUB_NO_DECISION:-}" ]; then
                d=CONTINUE
                [ "$iter" -ge "${STUB_STOP_AT:-0}" ] && d=STOP
                printf -- '- **Loop decision:** %s\n' "$d" >> "$out"
            fi ;;
        fix-plan)
            write_out
            printf '# Fix Plan\n\n### Task 1: fix\n' > "$out" ;;
    esac
    target=$(grep -oP 'append this exact line to `\K[^`]+' <<<"$prompt" | head -n 1)
    marker=$(grep -xE '<!-- ralph:done [0-9a-f]+ -->' <<<"$prompt" | head -n 1)
    if [ "${STUB_NO_MARKER:-}" != "$phase" ] && [ -n "$target" ] && [ -n "$marker" ]; then
        printf '%s\n' "$marker" >> "$target"
    fi
fi
[ "${STUB_FAIL_PHASE:-}" = "$phase" ] && exit 42
exit 0
EOF

cat > "$T/stubs/qodo" <<'EOF'
#!/usr/bin/env bash
# Stub qodo binary handling `--version`, `read whoami`, and `codebase search-repos`.
# Fault-injection env vars: STUB_QODO_AUTH_FAIL=1, STUB_QODO_UNSUPPORTED=1.
set -u
args="$*"
case "$args" in
    *"--version"*) echo "qodo 0.1.0-next.40"; exit 0 ;;
    *"read whoami"*)
        [ "${STUB_QODO_AUTH_FAIL:-}" = 1 ] && { echo '{"error":{"code":"unauthenticated"}}' >&2; exit 1; }
        echo '{"email":"test@example.com"}'; exit 0 ;;
    *"codebase search-repos"*)
        [ "${STUB_QODO_UNSUPPORTED:-}" = 1 ] && { echo '{"repos":[],"truncated":false}'; exit 0; }
        q=""
        prev=""
        for a in "$@"; do
            [ "$prev" = "--query" ] && q="$a"
            prev="$a"
        done
        printf '{"repos":[{"full_name":"%s","provider":"github"}],"truncated":false}\n' "$q"
        exit 0 ;;
    *) exit 0 ;;
esac
EOF
chmod +x "$T/stubs/"*

# --- install into temp locations -------------------------------------------
PREFIX="$T/prefix"
OMPDIR="$T/omp-agent"
out=$(PATH="$T/stubs:$SYSPATH" "$CLONE/install.sh" --prefix "$PREFIX" --omp-agent-dir "$OMPDIR" 2>&1); rc=$?
ck "install: bin, /ralph, extension, and bundled skills symlinks created" '[ $rc -eq 0 ] && [ -L "$PREFIX/bin/ralph" ] && [ -L "$OMPDIR/commands/ralph.md" ] && [ -L "$OMPDIR/extensions/phase1-max-thinking.js" ] && [ -L "$OMPDIR/skills/brainstorming" ] && [ -L "$OMPDIR/skills/go-coding-standards" ] && [ "$(ls -1 "$OMPDIR/skills" | wc -l)" -eq 9 ]'
ck "install: ralph-watch symlink points into the clone" '[ -L "$PREFIX/bin/ralph-watch" ] && [ "$(readlink "$PREFIX/bin/ralph-watch")" = "$CLONE/bin/ralph-watch" ]'
export PATH="$T/stubs:$PREFIX/bin:$SYSPATH"
export STUB_LOG="$T/calls.log"
unset STUB_FAIL_PHASE STUB_SKIP_OUTPUT STUB_STOP_AT STUB_NO_DECISION STUB_SLEEP_PHASE
unset STUB_NO_TASKS STUB_NO_MARKER STUB_QODO_AUTH_FAIL STUB_QODO_UNSUPPORTED STUB_PHASE_LOG
unset STUB_FULLREVIEW_MISSING STUB_FULLREVIEW_BAD STUB_FULLREVIEW_NO_SECTION
unset RALPH_PHASE_TIMEOUT RALPH_EXECUTE_TIMEOUT RALPH_MAX_COST_USD
unset RALPH_MODEL_DEFAULT RALPH_MODEL_BRAINSTORM RALPH_MODEL_PLAN RALPH_MODEL_PLAN_TESTING \
      RALPH_MODEL_REVISE RALPH_MODEL_EXECUTE RALPH_MODEL_VERIFY RALPH_MODEL_FULLREVIEW \
      RALPH_MODEL_QODO RALPH_MODEL_RECEIVE_REVIEW RALPH_MODEL_FIX_PLAN
export RALPH_WATCH=0
export COLUMNS=100
unset NO_COLOR DISPLAY WAYLAND_DISPLAY GT_FAIL

# --- helpers ---------------------------------------------------------------
# Fixture and assertion helpers shared across sections.
n=0
# Create a clean git repo on branch `main` with an `origin` remote and remote-tracking ref.
mkrepo() {
    mkdir -p "$1"
    git -C "$1" init -q -b main
    echo base > "$1/README"
    git -C "$1" add README
    git -C "$1" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -qm init
    git -C "$1" remote add origin "https://github.com/example/$(basename "$1").git"
    git -C "$1" update-ref refs/remotes/origin/main HEAD
}
# Write a minimal valid spec file at $1 pointing `repo:` at $2.
mkspec() {
    mkdir -p "$(dirname "$1")"
    printf -- '---\ntitle: x\nrepo: %s\ntest_cmd: go test\n---\n# Spec\n' "$2" > "$1"
}
# Allocate a fresh isolated repo/spec/work-dir case (sets C, R, SPEC, ST, S) and clear STUB_LOG.
fresh() {
    n=$((n + 1))
    C="$T/c$n"
    R="$C/repo"
    SPEC="$C/specs/feat.md"
    ST="$C/repo-ralph-work/feat/state.json"
    S="$C/repo-ralph-work/feat"
    mkrepo "$R"
    mkspec "$SPEC" ../repo
    : > "$STUB_LOG"
}
# Run `ralph "$SPEC"` non-interactively, capturing combined output in $out and exit code in $rc.
ralph_run() {
    out=$(ralph "$SPEC" 2>&1 </dev/null)
    rc=$?
}
# Query the current case's state.json ($ST) with jq -r.
js() { jq -r "$1" "$ST"; }
# Summarize recorded stub omp invocations as "omp <phase> <iter>;...".
calls() { cut -d' ' -f1-3 "$STUB_LOG" | tr '\n' ';'; }
# Build a minimal PATH directory at $1 containing symlinks to the named binaries only.
minpath() { mkdir -p "$1"; local d="$1" b; shift; for b in "$@"; do ln -sf "$(PATH="$T/stubs:$SYSPATH" command -v "$b")" "$d/$b"; done; }
ESC=$'\x1b'
# Allocate a fresh standalone dashboard directory (sets W and WST).
wdash() { n=$((n+1)); W="$T/w$n"; WST="$W/state.json"; mkdir -p "$W"; }
mkstate() { # mkstate FILE ITERATION EXECUTE_STATUS RUN_STATUS
    mkdir -p "$(dirname "$1")"
    jq -n --argjson it "$2" --arg ex "$3" --arg rs "$4" '{
      spec_path: "/specs/feat.md", branch: "ralph/feat",
      base_commit: "0123456789abcdef", run_status: $rs, iteration: $it,
      current_phase: "execute", history: [],
      phases: {"brainstorm":{status:"complete"},"plan":{status:"complete"},
        "plan-testing":{status:"complete"},"revise":{status:"complete"},
        "execute":{status:$ex},"verify":{status:"pending"},"fullreview":{status:"pending"},"qodo":{status:"pending"},
        "receive-review":{status:"pending"},"fix-plan":{status:"pending"}}}' > "$1"
}
# Render one ralph-watch frame against $WST; captures output in $out and status in $rc.
wonce() { out=$(COLUMNS="${COLUMNS:-100}" "$CLONE/bin/ralph-watch" --state "$WST" --once "$@" 2>&1 </dev/null); rc=$?; }
# Print the maximum character length across lines read from stdin.
maxlen() { python3 -c 'import sys; print(max((len(l) for l in sys.stdin.read().splitlines()), default=0))'; }
# Render one ralph-watch frame by resolving a spec file path ($1) instead of --state.
wspec_once() { out=$("$CLONE/bin/ralph-watch" "$1" --once 2>&1 </dev/null); rc=$?; }
# Run the Python helper-unit fixture; its JSON result lands in $units.
watch_units() { units=$(WATCH_BIN="$CLONE/bin/ralph-watch" python3 "$T/watch_units.py" "$ST" "$ST.bad" "$S"); }
# Poll a shell condition string up to 100 times (5s); returns 1 on timeout.
waitfor() { local i; for i in $(seq 1 100); do eval "$1" && return 0; sleep 0.05; done; return 1; }
# Poll a file for a literal string up to 100 times (5s); returns 1 on timeout.
waitfor_file() { local i; for i in $(seq 1 100); do grep -qF -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; return 1; }
# Start a live watcher in the background; sets wpid and truncates live.out/live.err.
wstart() {
    local st="$1"; shift
    : > "$T/live.out"; : > "$T/live.err"
    COLUMNS=200 LINES=60 "$CLONE/bin/ralph-watch" --state "$st" --no-color --interval 50 "$@" \
        >"$T/live.out" 2>"$T/live.err" </dev/null &
    wpid=$!
}
# Stop the live watcher (TERM, then KILL after 5s); sets wrc to its exit status.
wstop() {
    local i
    kill -TERM "$wpid" 2>/dev/null
    for i in $(seq 1 100); do
        if ! kill -0 "$wpid" 2>/dev/null; then wait "$wpid" 2>/dev/null; wrc=$?; return; fi
        sleep 0.05
    done
    kill -KILL "$wpid" 2>/dev/null; wait "$wpid" 2>/dev/null; wrc=99
}
# Return 0 when watch.pid ($1) holds numeric pid $2 and an ISO-8601 UTC started_at timestamp.
watch_pid_ok() { jq -e ".pid == $2" "$1" >/dev/null 2>&1 && jq -e '.started_at | test("^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$")' "$1" >/dev/null 2>&1; }

# --- wrapper ---------------------------------------------------------------
# CLI usage, --from validation, `ralph watch` dispatch, and prerequisite gating in bin/ralph.
out=$(ralph 2>&1 </dev/null); rc=$?
ck "wrapper: no args -> usage, exit 2" '[ $rc -eq 2 ] && grep -q "Usage: ralph" <<<"$out"'
out=$(ralph --help 2>&1 </dev/null); rc=$?
ck "wrapper: --help exit 0" '[ $rc -eq 0 ] && grep -q "Usage: ralph" <<<"$out"'
out=$(ralph "$T/nope.md" --from bogus 2>&1 </dev/null); rc=$?
ck "wrapper: unknown --from rejected before any work" '[ $rc -eq 2 ] && grep -q "unknown start phase" <<<"$out"'
out=$(ralph --help 2>&1 </dev/null); rc=$?
ck "wrapper: usage documents ralph watch" '[ $rc -eq 0 ] && grep -qF "ralph watch <spec.md> [--state PATH] [--once] [--no-color] [--interval MS]" <<<"$out" && grep -qF "open the read-only dashboard for the spec" <<<"$out"'
out=$(ralph 2>&1 </dev/null); rc=$?
ck "wrapper: no-argument usage lists the watch form" '[ $rc -eq 2 ] && grep -qF "ralph watch <spec.md>" <<<"$out"'
out=$(ralph watch --help 2>&1 </dev/null); rc=$?
ck "wrapper: watch --help is the dashboard help" '[ $rc -eq 0 ] && grep -q "^usage: ralph watch" <<<"$out" && grep -qF -- "--once" <<<"$out" && grep -qF "Read-only dashboard for one Ralph" <<<"$out" && ! grep -qF "Usage: ralph <spec.md>" <<<"$out"'
out=$(ralph watch 2>&1 </dev/null); rc=$?
ck "wrapper: watch with no arguments exits 2" '[ $rc -eq 2 ] && grep -qF "give <spec.md> or --state PATH" <<<"$out"'
fresh
minpath "$T/nopy" bash readlink dirname
exp="ERROR: python3 is not on PATH. Install Python 3 to use 'ralph watch'."
out=$(PATH="$T/nopy" "$PREFIX/bin/ralph" watch "$SPEC" --once 2>&1 </dev/null); rc=$?
ck "wrapper: watch refuses a missing python3" '[ $rc -eq 1 ] && [ "$(wc -l <<<"$out")" -eq 1 ] && [ "$out" = "$exp" ]'
minpath "$T/np3nojust" bash readlink dirname
out=$(PATH="$T/np3nojust" "$PREFIX/bin/ralph" watch "$SPEC" --once 2>&1 </dev/null); rc=$?
ck "wrapper: python3 gate precedes the just gate" '[ $rc -eq 1 ] && [ "$out" = "$exp" ] && ! grep -qF "just" <<<"$out"'
minpath "$T/py3only" bash readlink dirname python3
wdash; mkstate "$WST" 0 complete complete
out=$(PATH="$T/py3only" "$PREFIX/bin/ralph" watch --state "$WST" --once --no-color 2>&1 </dev/null); rc=$?
ck "wrapper: watch runs without just" '[ $rc -eq 0 ] && grep -qx "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: complete  iteration: 0" <<<"$out" && ! grep -q "is not on PATH" <<<"$out"'
fresh; mkstate "$ST" 0 complete complete; printf '### Task 1: a\n**Report:** done\n' > "$S/plan-revised.md"
out=$(ralph watch "$SPEC" --once --no-color 2>&1 </dev/null); rc=$?
direct=$(COLUMNS=100 "$CLONE/bin/ralph-watch" "$SPEC" --once --no-color 2>&1 </dev/null); rc_d=$?
ck "wrapper: watch output is byte-identical to the dashboard" '[ $rc -eq 0 ] && [ $rc_d -eq 0 ] && [ "$out" = "$direct" ]'
out=$(cd "$C" && ralph watch specs/feat.md --once --no-color 2>&1 </dev/null); rc=$?
ck "watch subcommand: a relative spec path resolves" '[ $rc -eq 0 ] && grep -qx "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: complete  iteration: 0" <<<"$out"'
out=$(ralph watch --state "$T/no-such/state.json" --once 2>&1 </dev/null); rc=$?
printf "not json\n" > "$T/bad-state.json"
out2=$(ralph watch --state "$T/bad-state.json" --once 2>&1 </dev/null); rc2=$?
ck "wrapper: dashboard exit statuses propagate" '[ $rc -eq 1 ] && [ "$out" = "ERROR: state file not found: $T/no-such/state.json" ] && [ $rc2 -eq 2 ] && grep -qF "ERROR: cannot parse $T/bad-state.json:" <<<"$out2"'

# --- interactive brainstorm -------------------------------------------------
fresh
out=$(ralph prepare "$SPEC" 2>&1 </dev/null); rc=$?
ck "prepare: renders phase 1 prompt without state or branch" '[ $rc -eq 0 ] && grep -qx "reviewed_spec=$S/spec-reviewed.md" <<<"$out" && [ -s "$S/rendered/1-brainstorm.md" ] && [ ! -f "$ST" ] && [ -z "$(git -C "$R" branch --list ralph/feat)" ]'
ck "prepare: prompt is substituted and interactive" '! grep -qF "{{" "$S/rendered/1-brainstorm.md" && grep -q "This phase is \*\*interactive\*\*" "$S/rendered/1-brainstorm.md"'
fresh; ralph_run
mkspec "$C/other/feat.md" ../repo
out=$(ralph prepare "$C/other/feat.md" 2>&1 </dev/null); rc=$?
ck "prepare: state of another spec refused" '[ $rc -eq 1 ] && grep -q "belongs to a different spec" <<<"$out"'
fresh
out=$(RALPH_INTERACTIVE=1 ralph "$SPEC" 2>&1 </dev/null); rc=$?
ck "brainstorm: interactive path used when forced" '[ $rc -eq 0 ] && grep -qx "omp interactive" "$STUB_LOG" && [ "$(grep -c "^omp brainstorm" "$STUB_LOG")" -eq 0 ]'
ck "brainstorm: interactive output accepted, phase complete" '[ "$(js ".phases.brainstorm.status")" = complete ] && grep -q "G1. interactive answer" "$S/spec-reviewed.md"'
fresh; RALPH_INTERACTIVE=1 STUB_SKIP_OUTPUT=brainstorm ralph_run
ck "brainstorm: interactive session without output fails phase" '[ $rc -eq 1 ] && grep -q "did not write" <<<"$out"'

# --- --from plan (the /ralph command path) ---------------------------------
fresh
out=$(ralph "$SPEC" --from plan 2>&1 </dev/null); rc=$?
ck "--from plan: missing reviewed spec refused before branch" '[ $rc -eq 1 ] && grep -q "needs a non-empty" <<<"$out" && [ ! -f "$ST" ] && [ -z "$(git -C "$R" branch --list ralph/feat)" ]'
fresh
mkdir -p "$S"; printf '# Reviewed\n\n## Goals\nG1. agreed with the user\n' > "$S/spec-reviewed.md"
out=$(ralph "$SPEC" --from plan 2>&1 </dev/null); rc=$?
ck "--from plan: starts at plan and keeps the reviewed spec" '[ $rc -eq 0 ] && [ "$(calls)" = "omp plan 0;omp plan-testing 0;omp revise 0;omp execute 0;omp verify 0;omp verify 0;omp fullreview 0;omp qodo 0;omp receive-review 0;" ]'
ck "--from plan: brainstorm marked complete, spec untouched" '[ "$(js ".phases.brainstorm.status")" = complete ] && grep -qx "G1. agreed with the user" "$S/spec-reviewed.md" && grep -q "Starting at phase 2" <<<"$out"'
ck "--from plan: brainstorm has finished_at but no started_at" '[ -n "$(js ".phases.brainstorm.finished_at")" ] && [ "$(js ".phases.brainstorm.started_at")" = null ]'
ck "state: completed phases carry ordered ISO timestamps" 'jq -e ".phases.plan.started_at and .phases.plan.finished_at and (.phases.plan.started_at <= .phases.plan.finished_at)" "$ST" >/dev/null'
fresh; STUB_FAIL_PHASE=brainstorm ralph_run
printf '# Reviewed\n\n## Goals\nG1. recovered by hand\n' > "$S/spec-reviewed.md"
out=$(ralph "$SPEC" --from plan 2>&1 </dev/null); rc=$?
ck "--from plan: recovers a run whose brainstorm never completed" '[ $rc -eq 0 ] && [ "$(js ".phases.brainstorm.status")" = complete ] && [ "$(js .run_status)" = complete ]'

# --- happy path ------------------------------------------------------------
fresh
base=$(git -C "$R" rev-parse HEAD)
ralph_run
sonnet_model="anthropic-enmaas/claude-sonnet-5-5"
gemini_model="openai-enmaas/gemini-4-neon"
ck "happy: exit 0, complete at iteration 0" '[ $rc -eq 0 ] && [ "$(js .run_status)" = complete ] && [ "$(js .iteration)" = 0 ]'
ck "happy: phase order includes plan-testing" '[ "$(calls)" = "omp brainstorm 0;omp plan 0;omp plan-testing 0;omp revise 0;omp execute 0;omp verify 0;omp verify 0;omp fullreview 0;omp qodo 0;omp receive-review 0;" ]'
ck "models: plan opus, execute glm, brainstorm/fullreview/qodo/receive-review sonnet, plan-testing/revise/verify gemini" '
    grep -qx "omp brainstorm 0 $sonnet_model" "$STUB_LOG" &&
    grep -qx "omp plan 0 anthropic-enmaas/claude-opus-5" "$STUB_LOG" &&
    grep -qx "omp plan-testing 0 $gemini_model" "$STUB_LOG" &&
    grep -qx "omp revise 0 $gemini_model" "$STUB_LOG" &&
    grep -qx "omp execute 0 enmaas-glm-5-3/rits/zai-org/glm-5-3" "$STUB_LOG" &&
    [ "$(grep -cx "omp verify 0 $gemini_model" "$STUB_LOG")" -eq 2 ] &&
    grep -qx "omp fullreview 0 $sonnet_model" "$STUB_LOG" &&
    grep -qx "omp qodo 0 $sonnet_model" "$STUB_LOG" &&
    grep -qx "omp receive-review 0 $sonnet_model" "$STUB_LOG"'
ck "git: base recorded, branch checked out, nothing committed" '[ "$(js .base_commit)" = "$base" ] && [ "$(git -C "$R" branch --show-current)" = ralph/feat ] && [ "$(git -C "$R" rev-parse HEAD)" = "$base" ]'
ck "artifacts: spec-reviewed, plan, plan-testing, revised, review" '[ -f "$S/spec-reviewed.md" ] && [ -f "$S/plan.md" ] && [ -f "$S/plan-testing.md" ] && [ -f "$S/plan-revised.md" ] && [ -f "$S/iter-0/review.md" ]'
ck "state: plan-testing complete" '[ "$(js ".phases[\"plan-testing\"].status")" = complete ]'
ck "state: completed phases carry ordered ISO timestamps" 'jq -e ".phases.execute.started_at and .phases.execute.finished_at and (.phases.execute.started_at <= .phases.execute.finished_at)" "$ST" >/dev/null'
ck "state: pending phases carry no timestamps" 'jq -e "(.phases[\"fix-plan\"] | has(\"started_at\") or has(\"finished_at\")) | not" "$ST" >/dev/null'
ck "rendered: all prompts substituted" '! grep -q "{{" "$S"/rendered/*.md'
ck "lock released" '[ ! -e "$S/.lock" ]'
ck "summary lists needs-discussion" 'grep -q "scope: (is X in scope?)" <<<"$out" && grep -q "Branch:      ralph/feat" <<<"$out"'
ck "progress: model, tool, and turn lines" 'grep -q "● stub/$sonnet_model" <<<"$out" && grep -q "→ write /stub/brainstorm" <<<"$out" && grep -q "✓ turn: 10 in / 5 out tokens" <<<"$out"'
ck "verify: test-only config generated from test_cmd" 'jq -e ".bash.patterns[0].match == \"go test\" and .bash.patterns[1].match == \"go test *\" and .bash.patterns[2].approval == \"deny\"" "$S/omp/test-only.yml" >/dev/null'
ck "qodo: preflight artifact written" 'jq -e ".supported == true and .repository == \"example/repo\" and .base_commit == \"$base\"" "$S/iter-0/qodo-preflight.json" >/dev/null'
ck "execute: early stop allowed, change applied, no extra marker" '[ -f "$R/change-0.txt" ] && [ "$(grep -c "ralph:done" "$S/plan-revised.md")" -eq 1 ]'
ck "original spec untouched" '[ "$(sed -n 3p "$SPEC")" = "repo: ../repo" ]'
: > "$STUB_LOG"; ralph_run
ck "rerun of complete prints summary, no agent calls" '[ $rc -eq 0 ] && grep -q "Ralph.s Loop: complete" <<<"$out" && [ ! -s "$STUB_LOG" ]'

# --- model overrides -------------------------------------------------------
fresh; : > "$STUB_LOG"
RALPH_MODEL_DEFAULT="x/default" RALPH_MODEL_PLAN="x/plan" RALPH_MODEL_EXECUTE="x/exec" RALPH_MODEL_FULLREVIEW="x/fr" ralph_run
ck "models: environment overrides apply (phase override beats default)" 'grep -qx "omp plan 0 x/plan" "$STUB_LOG" && grep -qx "omp execute 0 x/exec" "$STUB_LOG" && grep -qx "omp fullreview 0 x/fr" "$STUB_LOG" && [ "$(grep -c " x/default$" "$STUB_LOG")" -eq 7 ]'

# --- qodo preflight --------------------------------------------------------
fresh; STUB_QODO_UNSUPPORTED=1 ralph_run
ck "qodo: unsupported repo skips the phase and continues" '[ $rc -eq 0 ] && grep -q "Qodo review skipped" <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG" && [ "$(js ".phases.qodo.status")" = skipped ] && [ "$(js .run_status)" = complete ]'
ck "qodo: skip records preflight and review note" 'jq -e ".supported == false and .repository == \"example/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null && grep -q "Phase 8: Qodo review skipped" "$S/iter-0/review.md"'
fresh; STUB_QODO_AUTH_FAIL=1 ralph_run
ck "qodo: unauthenticated fails before the review session" '[ $rc -eq 1 ] && grep -q "not authenticated. Run .qodo login." <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG"'
fresh; git -C "$R" update-ref -d refs/remotes/origin/main; ralph_run
ck "qodo: unpushed base fails before the review session" '[ $rc -eq 1 ] && grep -q "not on any remote-tracking branch" <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG"'
fresh; git -C "$R" remote set-url origin "git@github.com:owner/repo.git"; : > "$STUB_LOG"; ralph_run
ck "qodo: scp-style origin parsed" 'jq -e ".repository == \"owner/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null'
fresh; git -C "$R" remote set-url origin "ssh://git@gitlab.com/group/sub/repo.git"; : > "$STUB_LOG"; ralph_run
ck "qodo: ssh URL with subgroup parsed" 'jq -e ".repository == \"group/sub/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null'

# --- full review (phase 7) -------------------------------------------------
skills="challenger correctness cross-repo-contracts docs-currency intent-coherence risk-assessment security security-triage style-conventions user-experience"
want_files() { local s; for s in $skills; do printf '%s__repo__feat__r%s.md\n' "$s" "$1"; done; }
personas_ok() {
    local f
    [ "$(ls "$CLONE/fullreview/personas" | wc -l)" -eq 10 ] || return 1
    for f in "$CLONE"/fullreview/personas/*.md; do
        [ "$(sed -n 's/^name: //p' "$f" | head -n 1)" = "$(basename "$f" .md)" ] || return 1
    done
}
# Blob hashes of skills/pr-review/sub-agents/*.md in fullsend-ai/agents at e09a6458. Re-sync: update both.
personas_verbatim() {
    local h f
    while read -r h f; do
        [ "$(git hash-object "$CLONE/fullreview/personas/$f.md")" = "$h" ] || { echo "modified: $f"; return 1; }
    done <<'HASHES'
d577e00e11f17f31721ada8cda43549969e8fe2d challenger
c152ace62b92bcb03c24eba93e6c891abddb7560 correctness
4c5d7ecb78aca41afc790eefb963b4e3bcb258cc cross-repo-contracts
aa78a2cb6c0662d47e7fc7faab7a93e91528bc48 docs-currency
a1650b2fe6baca2fb67d70d208773ecc80d7479e intent-coherence
95dc86495ea2e7746b091f63b952bccac9b10012 risk-assessment
6f69e92aed7fa17c7817906b6e83130e180482aa security-triage
7612b24d9506b30a5ff68c1c66e30db42fd48171 security
88ece2c4dad1758d34d58cca613ed3a3471f587b style-conventions
782c2fcca7fada12e93b1588d498a48edce95ed3 user-experience
HASHES
}
ck "fullreview: ten personas vendored, each named after its file" 'personas_ok'
ck "fullreview: personas are verbatim copies of upstream" 'personas_verbatim'

fresh; : > "$T/fr.log"; STUB_PHASE_LOG="$T/fr.log" ralph_run
ck "fullreview: one review file per persona, named skill__repo__spec__round" '[ $rc -eq 0 ] && [ "$(ls "$S/fullreview" | sort)" = "$(want_files 1 | sort)" ]'
ck "fullreview: allocation recorded for the iteration" '[ "$(wc -l < "$S/iter-0/fullreview-slots.tsv")" -eq 10 ] && [ "$(grep "^correctness" "$S/iter-0/fullreview-slots.tsv" | cut -f2)" = "$S/fullreview/correctness__repo__feat__r1.md" ]'
ck "fullreview: session gets task and wait, the phase model, and its own policy" 'grep -qF "fullreview|$sonnet_model|read,write,edit,bash,grep,glob,task,wait|$S/omp/fullreview.yml" "$T/fr.log"'
ck "fullreview: policy allows read-only git, jq and test_cmd, nothing that mutates" 'jq -e "
    [.bash.patterns[] | select(.approval == \"allow\") | .match] as \$a
    | (\$a | index(\"git diff *\") != null) and (\$a | index(\"git -C * diff *\") != null)
      and (\$a | index(\"jq *\") != null) and (\$a | index(\"go test *\") != null)
      and (\$a | index(\"git *\") == null)
      and ([\$a[] | select(test(\"checkout|stash|reset|clean|restore|commit|push\"))] | length == 0)
      and (.bash.patterns | last | .match == \"*\" and .approval == \"deny\")" "$S/omp/fullreview.yml" >/dev/null'
ck "fullreview: prompt lists every allocated path and the vendored personas" '! grep -qF "{{" "$S/rendered/7-fullreview.md" && [ "$(grep -c "__r1\.md" "$S/rendered/7-fullreview.md")" -ge 10 ] && grep -qF "$CLONE/fullreview/personas/" "$S/rendered/7-fullreview.md" && grep -q "append this exact line to .$S/iter-0/review.md.:" "$S/rendered/7-fullreview.md"'
ck "fullreview: section appended to review.md, no gaps recorded" 'grep -qx "## Phase 7: Full Review" "$S/iter-0/review.md" && ! grep -q "Incomplete personas" "$S/iter-0/review.md" && grep -q "10/10 personas completed" <<<"$out"'
ck "fullreview: receive-review is told to carry incomplete personas into its summary" 'grep -q "Incomplete full-review personas" "$S/rendered/9-receive-review.md"'

fresh; STUB_STOP_AT=1 ralph_run
ck "fullreview: rounds count across iterations, r1 then r2" '[ "$(ls "$S/fullreview" | sort)" = "$( { want_files 1; want_files 2; } | sort)" ] && grep -q "__r2\.md" "$S/iter-1/fullreview-slots.tsv" && ! grep -q "__r1\.md" "$S/iter-1/fullreview-slots.tsv"'

fresh; STUB_FAIL_PHASE=fullreview ralph_run
ck "fullreview: failed session fails the phase and stops before qodo" '[ $rc -eq 1 ] && [ "$(js ".phases.fullreview.status")" = failed ] && ! grep -q "omp qodo" "$STUB_LOG"'
ralph_run
ck "fullreview: rerun takes the next round and leaves one set of findings" '[ $rc -eq 0 ] && [ "$(ls "$S/fullreview" | sort)" = "$( { want_files 1; want_files 2; } | sort)" ] && [ "$(grep -c "^## Phase 7: Full Review" "$S/iter-0/review.md")" -eq 1 ]'

fresh; STUB_FULLREVIEW_MISSING="security docs-currency" ralph_run
ck "fullreview: missing personas are recorded as incomplete and the loop continues" '[ $rc -eq 0 ] && [ "$(js .run_status)" = complete ] && [ "$(js ".phases.fullreview.status")" = complete ] && grep -q "^### Incomplete personas" "$S/iter-0/review.md" && grep -q "^- .security.: no review file written" "$S/iter-0/review.md" && grep -q "^- .docs-currency.: no review file written" "$S/iter-0/review.md" && [ "$(grep -c "^- .*: no review file written" "$S/iter-0/review.md")" -eq 2 ] && grep -q "8/10 personas completed" <<<"$out" && grep -q "omp qodo" "$STUB_LOG"'
fresh; STUB_FULLREVIEW_BAD=correctness ralph_run
ck "fullreview: a file without a Verdict does not count as a review" '[ $rc -eq 0 ] && grep -q "^- .correctness.: review file has no .## Verdict. section" "$S/iter-0/review.md" && grep -q "9/10 personas completed" <<<"$out"'
fresh; STUB_FULLREVIEW_MISSING=all ralph_run
ck "fullreview: no usable review at all fails the phase and stops the loop" '[ $rc -eq 1 ] && [ "$(js ".phases.fullreview.status")" = failed ] && grep -q "none of the 10 personas produced a usable review" <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG" && [ "$(grep -c "^- .*: no review file written" "$S/iter-0/review.md")" -eq 10 ] && [ "$(js .run_status)" = active ]'
ralph_run
ck "fullreview: rerun after a total failure replaces the gap record" '[ $rc -eq 0 ] && [ "$(grep -c "^### Incomplete personas" "$S/iter-0/review.md")" -eq 0 ] && [ "$(grep -c "^## Phase 7: Full Review" "$S/iter-0/review.md")" -eq 1 ]'
# Valid persona files alone are not enough: review.md itself must carry "## Phase 7: Full Review".
fresh; STUB_FULLREVIEW_NO_SECTION=1 ralph_run
ck "fullreview: review files without the review section fail the phase" '[ $rc -eq 1 ] && grep -q "has no .## Phase 7: Full Review. section" <<<"$out" && [ "$(js ".phases.fullreview.status")" = failed ]'
fresh; STUB_FAIL_PHASE=verify ralph_run
jq 'del(.phases.fullreview)' "$ST" > "$ST.x" && mv "$ST.x" "$ST"
ralph_run
ck "fullreview: a state file from before the phase resumes and runs it" '[ $rc -eq 0 ] && [ "$(js ".phases.fullreview.status")" = complete ] && [ "$(js .run_status)" = complete ]'

out=$(bash -c 'source "$1/lib/agent.sh"; source "$1/lib/fullreview.sh"; ralph_fullreview_token "$2"' _ "$CLONE" 'my_feat v2'); rc=$?
ck "fullreview: file-name token maps unsafe characters to hyphens" '[ $rc -eq 0 ] && [ "$out" = "my-feat-v2" ]'
out=$(bash -c 'source "$1/lib/agent.sh"; source "$1/lib/fullreview.sh"; ralph_fullreview_token "$2"' _ "$CLONE" '.hidden/x'); rc=$?
ck "fullreview: file-name token starts alphanumeric" '[ $rc -eq 0 ] && [ "$out" = "hidden-x" ]'
cat > "$T/drop.md" <<'DROPEOF'
# Code Review Comments — Iteration 0

## Phase 6: Task Report Verification (m)

### Finding 1: keep me

## Phase 7: Full Review (m)

### Finding 1: stale finding

### Incomplete personas

- x

<!-- ralph:done aaa -->
## Phase 8: Qodo Review

No findings.
DROPEOF
bash -c 'source "$1/lib/agent.sh"; source "$1/lib/fullreview.sh"; ralph_fullreview_drop_section "$2"' _ "$CLONE" "$T/drop.md"
ck "fullreview: dropping a section leaves its neighbours intact" '! grep -q "Phase 7\|stale finding\|Incomplete" "$T/drop.md" && grep -q "Phase 6" "$T/drop.md" && grep -q "keep me" "$T/drop.md" && grep -q "Phase 8: Qodo Review" "$T/drop.md"'

SL="$T/slots/out"; rm -rf "$T/slots"
out=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" repo feat); rc=$?
ck "slots: ten personas, all round 1, absolute paths in the review dir" '[ $rc -eq 0 ] && [ "$(wc -l <<<"$out")" -eq 10 ] && [ "$(grep -c "__r1\.md$" <<<"$out")" -eq 10 ] && [ "$(grep "^correctness" <<<"$out" | cut -f2)" = "$SL/correctness__repo__feat__r1.md" ]'
touch "$SL/correctness__repo__feat__r1.md" "$SL/correctness__repo__feat__r9.md" "$SL/correctness__repo__feat__r10.md" "$SL/security-triage__repo__feat__r4.md"
out=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" repo feat); rc=$?
ck "slots: next round is numeric max plus one, per skill, security not confused with security-triage" '[ "$(grep "^correctness" <<<"$out" | grep -o "__r[0-9]*\.md")" = "__r11.md" ] && [ "$(grep "^security-triage" <<<"$out" | grep -o "__r[0-9]*\.md")" = "__r5.md" ] && [ "$(grep "^security	" <<<"$out" | grep -o "__r[0-9]*\.md")" = "__r1.md" ]'
out=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" other feat); out2=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" repo other)
ck "slots: another repo or spec starts again at round 1" '[ "$(grep -c "__r1\.md$" <<<"$out")" -eq 10 ] && [ "$(grep -c "__r1\.md$" <<<"$out2")" -eq 10 ]'
out=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" a__b feat 2>&1); rc=$?
out2=$(FULLREVIEW_TMP="$SL" bash "$CLONE/fullreview/slots.sh" repo -x 2>&1); rc2=$?
out3=$(env -u FULLREVIEW_TMP bash "$CLONE/fullreview/slots.sh" repo feat 2>&1); rc3=$?
ck "slots: a name containing the field separator, a leading hyphen, or no directory is refused" '[ $rc -eq 2 ] && [ $rc2 -eq 2 ] && [ $rc3 -ne 0 ] && grep -q "FULLREVIEW_TMP" <<<"$out3"'

# --- loop ------------------------------------------------------------------
fresh; STUB_STOP_AT=1 ralph_run
ck "CONTINUE then STOP: iteration 1, complete" '[ $rc -eq 0 ] && [ "$(js .iteration)" = 1 ] && [ "$(js .run_status)" = complete ]'
ck "history: iteration 0 recorded before rollover" '[ "$(jq -r ".history | length" "$ST")" = 1 ] && [ "$(jq -r ".history[0].iteration" "$ST")" = 0 ]'
ck "history: finished phases preserved for the dashboard" '[ "$(jq -r ".history[0].phases.execute.status" "$ST")" = complete ] && [ "$(jq -r ".history[0].phases.brainstorm.status" "$ST")" = complete ] && [ "$(jq -r ".history[0].phases | length" "$ST")" = 10 ]'
ck "history: timestamps preserved for finished iterations" 'jq -e ".history[0].phases.execute.started_at and .history[0].phases.execute.finished_at and .history[0].phases[\"fix-plan\"].started_at and .history[0].phases[\"fix-plan\"].finished_at" "$ST" >/dev/null'
ck "history: reset phases drop timestamps" 'jq -e "(.phases[\"fix-plan\"] | has(\"started_at\") or has(\"finished_at\")) | not" "$ST" >/dev/null'
ck "history: recorded_at is ISO-8601 UTC" '[ "$(jq -r ".history[0].recorded_at" "$ST" | grep -cE "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$")" -eq 1 ]'
ck "fix plan used as next execution plan (and uses gemini)" 'grep -q "^omp execute 1 " "$STUB_LOG" && grep -qx "omp fix-plan 0 $gemini_model" "$STUB_LOG"'
fresh; STUB_STOP_AT=99 ralph_run
ck "iteration limit: 10 executes, halted, exit 1" '[ $rc -eq 1 ] && [ "$(grep -c "^omp execute" "$STUB_LOG")" -eq 10 ] && [ "$(js .run_status)" = halted ] && [ "$(js .iteration)" = 9 ]'
ck "history: ten execution passes record nine rollovers" '[ "$(jq -r ".history | length" "$ST")" = 9 ] && [ "$(jq -r ".history[8].iteration" "$ST")" = 8 ]'
fresh; STUB_STOP_AT=2 ralph_run
ck "history: one entry per completed iteration" '[ "$(jq -r ".history[].iteration" "$ST" | paste -sd, -)" = "0,1" ] && [ "$(jq -r ".iteration" "$ST")" = 2 ]'

# --- failure and resume ----------------------------------------------------
fresh; STUB_FAIL_PHASE=execute ralph_run
ck "state: failed phase records finished_at" 'jq -e ".phases.execute.status == \"failed\" and .phases.execute.started_at and .phases.execute.finished_at" "$ST" >/dev/null'
: > "$STUB_LOG"; ralph_run
ck "failed phase resumes at itself" '[ $rc -eq 0 ] && [ "$(head -n 1 "$STUB_LOG" | cut -d" " -f2)" = execute ]'
fresh; STUB_SKIP_OUTPUT=revise ralph_run
ck "missing output fails phase" '[ $rc -eq 1 ] && grep -q "did not write $S/plan-revised.md" <<<"$out" && grep -q "Phase revise failed" <<<"$out"'
fresh; STUB_NO_MARKER=revise ralph_run
ck "missing marker fails phase" '[ $rc -eq 1 ] && grep -q "ended unfinished" <<<"$out"'
fresh; STUB_NO_DECISION=1 ralph_run
ck "missing decision line fails receive-review" '[ $rc -eq 1 ] && [ "$(js ".phases[\"receive-review\"].status")" = failed ]'
fresh; STUB_NO_TASKS=1 ralph_run
ck "zero tasks -> clean No tasks found" '[ $rc -eq 1 ] && grep -q "No tasks found" <<<"$out" && ! grep -q "integer expected" <<<"$out"'
fresh; start=$SECONDS; RALPH_PHASE_TIMEOUT=1s STUB_SLEEP_PHASE=brainstorm ralph_run
ck "timeout: phase killed, failed, lock released" '[ $rc -eq 1 ] && grep -q "timed out after 1s. Raise RALPH_PHASE_TIMEOUT" <<<"$out" && [ "$(js ".phases.brainstorm.status")" = failed ] && [ ! -e "$S/.lock" ] && [ $((SECONDS - start)) -lt 20 ]'

# --- git and lock guards ---------------------------------------------------
fresh; echo dirty > "$R/untracked"; ralph_run
ck "git: dirty first run refused" '[ $rc -eq 1 ] && grep -q "Commit or stash first" <<<"$out" && [ ! -f "$ST" ]'
fresh; git -C "$R" branch ralph/feat; ralph_run
ck "git: existing branch refused" '[ $rc -eq 1 ] && grep -q "Delete it or rename the spec" <<<"$out"'
fresh; mkdir -p "$S/.lock"; ralph_run
ck "lock: concurrent run refused" '[ $rc -eq 1 ] && grep -q "Lock held: $S/.lock" <<<"$out"'
rmdir "$S/.lock"
fresh; STUB_FAIL_PHASE=revise ralph_run; git -C "$R" switch -q main; ralph_run
ck "git: wrong branch on resume refused" '[ $rc -eq 1 ] && grep -q "on branch .main., expected .ralph/feat." <<<"$out"'

# --- spec parsing ----------------------------------------------------------
fresh; printf '# no frontmatter\n' > "$SPEC"; ralph_run
ck "spec: no frontmatter" '[ $rc -eq 1 ] && grep -q "no frontmatter" <<<"$out" && [ ! -f "$ST" ]'
fresh; printf -- '---\nrepo: ../repo\n---\n' > "$SPEC"; ralph_run
ck "spec: missing test_cmd refused" '[ $rc -eq 1 ] && grep -q "no .test_cmd:. key" <<<"$out"'
fresh; printf -- '---\nrepo: ../repo\ntest_cmd: go test *\n---\n' > "$SPEC"; ralph_run
ck "spec: wildcard test_cmd refused" '[ $rc -eq 1 ] && grep -q "invalid .test_cmd:. value" <<<"$out"'
fresh; mkspec "$SPEC" ../nope; ralph_run
ck "spec: missing repo path" '[ $rc -eq 1 ] && grep -q "does not exist" <<<"$out"'

fresh; : > "$SPEC"
exp="ERROR: Spec $SPEC has no frontmatter: file is empty."
wspec_once "$SPEC"
ck "watch spec: empty file is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; printf "# no frontmatter\n" > "$SPEC"
exp="ERROR: Spec $SPEC has no frontmatter: first line must be '---'."
wspec_once "$SPEC"
ck "watch spec: first line not --- is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; printf -- "---\nrepo: ../repo\ntest_cmd: go test\n" > "$SPEC"
exp="ERROR: Spec $SPEC has no closing '---' for its frontmatter."
wspec_once "$SPEC"
ck "watch spec: unclosed frontmatter is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; printf -- "---\ntest_cmd: go test\n---\n" > "$SPEC"
exp="ERROR: Spec $SPEC has no 'repo:' key in its frontmatter. Add 'repo: <path to target repo>'."
wspec_once "$SPEC"
ck "watch spec: missing repo key is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; printf -- "---\nrepo:\nrepo: ../repo\ntest_cmd: go test\n---\n" > "$SPEC"
exp="ERROR: Spec $SPEC has no 'repo:' key in its frontmatter. Add 'repo: <path to target repo>'."
wspec_once "$SPEC"
ck "watch spec: first duplicate repo key wins even when empty" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
out=$(ralph "$SPEC" 2>&1 </dev/null); rc=$?
ck "spec: first duplicate repo key wins even when empty" '[ $rc -eq 1 ] && grep -qxF "$exp" <<<"$out" && [ ! -f "$ST" ]'
fresh; printf -- "---\nrepo: ../repo\n---\n" > "$SPEC"
exp="ERROR: Spec $SPEC has no 'test_cmd:' key in its frontmatter. Add the prefix of the repo's test command, e.g. 'test_cmd: go test' or 'test_cmd: python3 -m unittest'."
wspec_once "$SPEC"
ck "watch spec: missing test_cmd is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; mkspec "$SPEC" ../repo; printf -- "---\nrepo: ../repo\ntest_cmd: go test (unit)\n---\n" > "$SPEC"
exp="ERROR: Spec $SPEC has an invalid 'test_cmd:' value: go test (unit). Parentheses and '*' are not allowed."
wspec_once "$SPEC"
ck "watch spec: parenthesised test_cmd is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; mkspec "$SPEC" ../repo; printf -- "---\nrepo: ../repo\ntest_cmd: go test *\n---\n" > "$SPEC"
exp="ERROR: Spec $SPEC has an invalid 'test_cmd:' value: go test *. Parentheses and '*' are not allowed."
wspec_once "$SPEC"
ck "watch spec: wildcard test_cmd is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; mkspec "$SPEC" ../nope
exp="ERROR: Repo path does not exist: $C/nope (from 'repo:' in $SPEC)."
wspec_once "$SPEC"
ck "watch spec: non-existent repo path is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; mkdir -p "$R/sub"; mkspec "$SPEC" ../repo/sub
exp="ERROR: Repo path is not a git repository top level: $R/sub. Point 'repo:' at the repo root."
wspec_once "$SPEC"
ck "watch spec: repo below a git top level is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; mkspec "$C/specs/feat..x.md" ../repo
wspec_once "$C/specs/feat..x.md"
exp="ERROR: Spec name 'feat..x' (from the spec file name) is not valid in a git branch name. Rename the spec file."
ck "watch spec: spec name invalid in a branch is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'
fresh; printf -- '---\nrepo: "../repo"\ntest_cmd: go test\n---\n# Spec\n' > "$SPEC"
mkstate "$ST" 0 running active
wspec_once "$SPEC"
ck "watch spec: quoted repo value resolves" '[ $rc -eq 0 ] && grep -qx "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: active  iteration: 0" <<<"$out" '
wspec_once "$T/missing.md"
exp="ERROR: Spec not found: $T/missing.md"
ck "watch spec: missing spec file is refused" '[ $rc -eq 1 ] && [ "$out" = "$exp" ]'

# --- special paths ---------------------------------------------------------
fresh; X="$T/special/a b&c|d\"e'f"; mkrepo "$X/repo"; mkspec "$X/sp ec&s/feat.md" ../repo
ST="$X/repo-ralph-work/feat/state.json"; S="$X/repo-ralph-work/feat"; R="$X/repo"; SPEC="$X/sp ec&s/feat.md"
: > "$STUB_LOG"; ralph_run
ck "special chars in spec and repo paths" '[ $rc -eq 0 ] && [ "$(js .repo_dir)" = "$R" ] && [ "$(js .spec_path)" = "$SPEC" ]'
ck "special chars survive rendering" 'grep -qF "Read the plan at \`$X/repo-ralph-work/feat/plan-revised.md\`" "$S/rendered/5-execute.md"'

# --- lib units -------------------------------------------------------------
out=$(RALPH_STATE_FILE=/dev/null bash -c 'source "$1/lib/state.sh"; ralph_require_phase verfy' _ "$CLONE" 2>&1); rc=$?
ck "state: unknown phase rejected" '[ $rc -eq 1 ] && grep -q "Unknown phase" <<<"$out"'
fresh; mkrepo "$T/loc/repo"; git -C "$T/loc/repo" remote set-url origin "git@github.com:owner/r.git"
out=$(bash -c 'source "$1/lib/agent.sh"; ralph_qodo_repo_locator "$2"' _ "$CLONE" "$T/loc/repo" 2>&1); rc=$?
ck "qodo locator: scp form" '[ $rc -eq 0 ] && [ "$out" = "owner/r" ]'
git -C "$T/loc/repo" remote set-url origin "https://gitlab.com/g/sub/repo.git"
out=$(bash -c 'source "$1/lib/agent.sh"; ralph_qodo_repo_locator "$2"' _ "$CLONE" "$T/loc/repo" 2>&1); rc=$?
ck "qodo locator: https subgroup form" '[ $rc -eq 0 ] && [ "$out" = "g/sub/repo" ]'
mkdir -p "$S"; jq -n '{iteration: 0, phases: {execute: {status: "complete"}}}' > "$ST"
out=$(RALPH_STATE_FILE="$ST" bash -c 'source "$1/lib/state.sh"; ralph_start_iteration' _ "$CLONE" 2>&1); rc=$?
ck "history: rollover of a pre-history state file starts the array" '[ $rc -eq 0 ] && [ "$(jq -r ".history[0].iteration" "$ST")" = 0 ] && [ "$(jq -r ".history[0].phases.execute.status" "$ST")" = complete ] && [ "$(jq -r ".iteration" "$ST")" = 1 ] && [ "$(jq -r ".phases.execute.status" "$ST")" = pending ]'
mkdir -p "$S"
out=$(RALPH_STATE_FILE="$ST" bash -c 'source "$1/lib/state.sh"; ralph_init_state /spec /repo /work /sdir branch base' _ "$CLONE" 2>&1); rc=$?
ck "history: init writes an empty history array" 'jq -e ".history == []" "$ST" >/dev/null'

# --- watch --once frame ----------------------------------------------------
wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 3: gamma\n**Report:** _(to be filled by executor — summarize what was done)_\n' > "$W/plan-revised.md"
want100=$(cat <<'WEOF'
Ralph: feat.md  branch: ralph/feat  base: 0123456  status: active  iteration: 0

Iteration 0
  Brainstorm
  Plan
  Plan testing
  Revise
  Execute
    Task 1: alpha
    Task 2: beta
    Task 3: gamma
  Verify
  Full review
  Qodo
  Receive review
  Fix plan
WEOF
)

LINES=3 wonce --no-color
ck "watch frame: iteration 0 renders the exact frame" '[ $rc -eq 0 ] && [ "$out" = "$want100" ]'
ck "watch frame: iteration 0 lists all ten phases in order" '[ "$(grep "^  [A-Z]" <<<"$out" | sed "s/^  //" | paste -sd, -)" = "Brainstorm,Plan,Plan testing,Revise,Execute,Verify,Full review,Qodo,Receive review,Fix plan" ]'
ck "watch frame: tasks listed by number and title in order" '[ "$(grep "^    Task " <<<"$out" | sed "s/^    //" | paste -sd, -)" = "Task 1: alpha,Task 2: beta,Task 3: gamma" ]'

cp "$WST" "$W/before"
wonce --no-color
ck "watch frame: --once does not create watch.pid or rewrite state" '[ $rc -eq 0 ] && cmp -s "$WST" "$W/before" && [ ! -e "$W/watch.pid" ]'

wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 3: gamma\n**Report:** _(to be filled by executor — summarize what was done)_\n' > "$W/plan-revised.md"
jq '.history = []' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color; o1=$out
jq 'del(.history)' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color; o2=$out
ck "watch frame: empty and absent history render only the current block" '[ "$o1" = "$want100" ] && [ "$o2" = "$want100" ] && [ "$(grep -c "^Iteration " <<<"$o1")" -eq 1 ] && [ "$(grep -c "^Iteration " <<<"$o2")" -eq 1 ]'

wdash; mkstate "$WST" 1 running active
mkdir -p "$W/iter-0"
printf '### Task 1: fix\n**Report:** done\n' > "$W/iter-0/fix-plan.md"
wonce --no-color
ck "watch frame: iteration 1 lists the six loop phases in order" '[ "$(grep "^  [A-Z]" <<<"$out" | sed "s/^  //" | paste -sd, -)" = "Execute,Verify,Full review,Qodo,Receive review,Fix plan" ] && grep -qx "Iteration 1" <<<"$out"'

wdash; mkdir -p "$W/iter-0"
jq -n '{spec_path: "/specs/feat.md", branch: "ralph/feat", base_commit: "0123456789abcdef",
  run_status: "active", iteration: 1,
  history: [{iteration: 0, recorded_at: "2026-01-01T00:00:00Z",
    phases: {"brainstorm":{"status":"complete"},"plan":{"status":"complete"},
      "plan-testing":{"status":"complete"},"revise":{"status":"complete"},
      "execute":{"status":"complete"},"verify":{"status":"complete"},
      "fullreview":{"status":"complete"},"qodo":{"status":"complete"},"receive-review":{"status":"complete"},
      "fix-plan":{"status":"complete"}}}],
  phases: {"execute":{status:"complete"},"verify":{status:"pending"},
    "fullreview":{status:"pending"},"qodo":{status:"pending"},"receive-review":{status:"pending"},
    "fix-plan":{status:"pending"}}}' > "$WST"
printf '### Task 1: alpha\n**Report:** done\n' > "$W/plan-revised.md"
printf '### Task 1: first fix\n**Report:** done\n' > "$W/iter-0/fix-plan.md"
want_hist=$(cat <<'WEOF'
Ralph: feat.md  branch: ralph/feat  base: 0123456  status: active  iteration: 1

Iteration 0
  Brainstorm
  Plan
  Plan testing
  Revise
  Execute
    Task 1: alpha
  Verify
  Full review
  Qodo
  Receive review
  Fix plan

Iteration 1
  Execute
    Task 1: first fix
  Verify
  Full review
  Qodo
  Receive review
  Fix plan
WEOF
)
wonce --no-color
ck "watch frame: history block then current block, ten then six" '[ "$out" = "$want_hist" ]'

wdash; printf '{}\n' > "$WST"
want_empty=$(cat <<'WEOF'
Ralph: ?  branch: ?  base: ?  status: ?  iteration: 0

Iteration 0
  Brainstorm
  Plan
  Plan testing
  Revise
  Execute
    (plan not written yet)
  Verify
  Full review
  Qodo
  Receive review
  Fix plan
WEOF
)
wonce --no-color
ck "watch frame: missing header fields fall back to question marks" '[ "$out" = "$want_empty" ]'

wdash; printf '{"base_commit":"abc"}\n' > "$WST"
wonce --no-color
ck "watch frame: short base_commit is not padded" '[ "$(head -n 1 <<<"$out")" = "Ralph: ?  branch: ?  base: abc  status: ?  iteration: 0" ]'

wdash; printf '{"iteration":"0","run_status":"halted"}\n' > "$WST"
wonce --no-color
ck "watch frame: string iteration coerced and status read from state" '[ "$(head -n 1 <<<"$out")" = "Ralph: ?  branch: ?  base: ?  status: halted  iteration: 0" ] && grep -qx "  Brainstorm" <<<"$out"'

wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 3: gamma\n**Report:** _(to be filled by executor — summarize what was done)_\n' > "$W/plan-revised.md"
jq '.phases.bogus = {"status":"complete"}' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color
ck "watch frame: unknown phase keys are ignored" '[ "$out" = "$want100" ] && ! grep -qi "bogus" <<<"$out"'

# --- watch durations -------------------------------------------------------
wdash; mkstate "$WST" 0 complete complete
jq '.phases.brainstorm += {started_at:"2026-01-01T00:00:00Z", finished_at:"2026-01-01T00:13:02Z"}
    | .phases.plan += {started_at:"2026-01-01T00:20:00Z", finished_at:"2026-01-01T01:00:00Z"}
    | .phases.execute += {started_at:"2026-01-01T01:00:00Z", finished_at:"2026-01-01T02:30:00Z"}
    | .phases.verify += {status:"complete"}
    | .phases.qodo += {status:"complete", finished_at:"2026-01-01T03:10:00Z"}' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color
ck "watch duration: completed phases carry compact durations" 'grep -qx "  Brainstorm (13m02s)" <<<"$out" && grep -qx "  Plan (40m00s)" <<<"$out" && grep -qx "  Execute (1h30m)" <<<"$out"'
ck "watch duration: a missing start or finish omits the duration" 'grep -qx "  Verify" <<<"$out" && grep -qx "  Qodo" <<<"$out"'

wdash; mkstate "$WST" 0 running active
started_at=$(date -u -d '90 seconds ago' +%Y-%m-%dT%H:%M:%SZ)
jq --arg t "$started_at" '.phases.execute += {started_at:$t}' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color
ck "watch duration: running phase counts up" 'grep -Eq "^  Execute \([0-9]+m[0-9][0-9]s\)$" <<<"$out"'

wdash; mkstate "$WST" 0 complete complete
jq '.phases.plan += {started_at:"not-a-time", finished_at:"2026-01-01T01:00:00Z"}
    | .phases.verify += {status:"complete", started_at:"2026-01-01T02:00:00Z", finished_at:"2026-01-01T01:00:00Z"}' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce --no-color
ck "watch duration: malformed or inverted stamps omit the duration" 'grep -qx "  Plan" <<<"$out" && grep -qx "  Verify" <<<"$out" && ! grep -qi traceback <<<"$out"'

wdash; mkdir -p "$W/iter-0"
jq -n '{spec_path: "/specs/feat.md", branch: "ralph/feat", base_commit: "0123456789abcdef",
  run_status: "active", iteration: 1,
  history: [{iteration: 0, phases: {execute: {status:"complete",
    started_at:"2026-01-01T00:00:00Z", finished_at:"2026-01-01T01:00:00Z"}}}],
  phases: {execute:{status:"pending"}, verify:{status:"pending"}, qodo:{status:"pending"},
    "receive-review":{status:"pending"}, "fix-plan":{status:"pending"}}}' > "$WST"
printf '### Task 1: alpha\n**Report:** done\n' > "$W/plan-revised.md"
wonce --no-color
ck "watch duration: history blocks keep their own durations" '[ "$(grep -c "^  Execute (1h00m)$" <<<"$out")" -eq 1 ]'

# --- watch status ----------------------------------------------------------
# Unknown, missing, failed, and skipped phase status formatting and SGR colours.
wdash; mkdir -p "$W/iter-0"; printf '### Task 1: a\n**Report:** done\n' > "$W/iter-0/fix-plan.md"
printf '{"iteration":1,"phases":{"execute":{"status":"complete"},"verify":{},"qodo":{"status":"bogus"},"receive-review":{"status":null}}}\n' > "$WST"
wonce
ck "watch status: unknown and missing phase statuses render pending grey" '[ $rc -eq 0 ] && grep -qxF "$ESC[38;5;244m  Verify$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Qodo$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Receive review$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Fix plan$ESC[0m" <<<"$out" && ! grep -qi "traceback\|keyerror" <<<"$out"'

wdash
printf '{"iteration":1,"history":[{"iteration":0,"phases":{"execute":{"status":"complete"}}}],"phases":{"execute":{"status":"pending"},"verify":{"status":"pending"},"qodo":{"status":"pending"},"receive-review":{"status":"pending"},"fix-plan":{"status":"pending"}}}\n' > "$WST"
wonce
ck "watch status: history entry missing phase keys renders grey" '[ $rc -eq 0 ] && grep -qxF "$ESC[38;5;244m  Brainstorm$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Fix plan$ESC[0m" <<<"$out" && ! grep -qi "keyerror" <<<"$out"'

wdash; mkdir -p "$W/iter-0"; printf '### Task 1: a\n**Report:** done\n' > "$W/iter-0/fix-plan.md"
mkstate "$WST" 1 complete active
jq '.phases.verify.status = "failed" | .phases.qodo.status = "skipped" | .phases["receive-review"].status = "complete"' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
wonce
ck "watch status: failed and skipped phases carry suffix and colour" 'grep -qxF "$ESC[31m  Verify (failed)$ESC[0m" <<<"$out" && grep -qxF "$ESC[33m  Qodo (skipped)$ESC[0m" <<<"$out" && grep -qxF "$ESC[32m  Execute$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Fix plan$ESC[0m" <<<"$out" && ! grep -qF "(failed) (failed)" <<<"$out"'

# --- watch tasks -----------------------------------------------------------
# Plan task parsing (ordering, CRLF, Report placeholders, truncated writes) and running-task state.
wdash; mkstate "$WST" 0 complete active
printf '### Task 3: third\n**Report:** done\n\n### Task 1: first\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 2: second\n' > "$W/plan-revised.md"
wonce --no-color
ck "watch tasks: headings keep file order" '[ "$(grep "^    Task " <<<"$out" | paste -sd"|" -)" = "    Task 3: third|    Task 1: first|    Task 2: second" ]'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: parse a:b c\n**Report:** done\n' > "$W/plan-revised.md"
wonce --no-color
ck "watch tasks: title containing a colon is preserved" 'grep -qxF "    Task 1: parse a:b c" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '# Plan\r\n\r\n### Task 1: windows line\r\n**Report:** done\r\n' > "$W/plan-revised.md"
wonce --no-color
ck "watch tasks: CRLF heading parsed without a carriage return" 'grep -qxF "    Task 1: windows line" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: padded   \n**Report:** done\n' > "$W/plan-revised.md"
wonce --no-color
ck "watch tasks: trailing whitespace stripped from the title" 'grep -qxF "    Task 1: padded" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: alpha\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 2: beta\n**Report:**   (to be filled later)\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: both placeholder Report forms are incomplete" '[ $rc -eq 0 ] && grep -qxF "$ESC[38;5;244m    Task 1: alpha$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m    Task 2: beta$ESC[0m" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: shipped\n**Report:** done at 10:00\n\n### Task 2: missing\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: filled Report is complete, missing Report is pending" 'grep -qxF "$ESC[32m    Task 1: shipped$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m    Task 2: missing$ESC[0m" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '**Report:** stray value\n\n### Task 1: real\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: Report before the first heading is ignored" 'grep -qxF "$ESC[38;5;244m    Task 1: real$ESC[0m" <<<"$out" && [ "$(grep -c "    Task " <<<"$out")" -eq 1 ]'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: first-report\n**Report:** _(to be filled by executor)_\n**Report:** actually done\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: first Report after a heading wins" 'grep -qxF "$ESC[38;5;244m    Task 1: first-report$ESC[0m" <<<"$out"'

wdash; mkstate "$WST" 0 pending active
wonce
ck "watch tasks: missing plan renders the grey note under Execute" '[ $rc -eq 0 ] && grep -qxF "$ESC[38;5;244m    (plan not written yet)$ESC[0m" <<<"$out" && [ "$(grep -cF "(plan not written yet)" <<<"$out")" -eq 1 ] && [ "$(grep -nF "$ESC[38;5;244m  Execute$ESC[0m" <<<"$out" | cut -d: -f1)" -eq $(( $(grep -nF "$ESC[38;5;244m    (plan not written yet)$ESC[0m" <<<"$out" | cut -d: -f1) - 1 )) ]'

wdash; mkstate "$WST" 0 pending active
printf '# Revised\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: plan without headings renders the grey no-tasks note" 'grep -qxF "$ESC[38;5;244m    (no tasks)$ESC[0m" <<<"$out" && [ "$(grep -cF "(no tasks)" <<<"$out")" -eq 1 ] && ! grep -qF "(plan not written yet)" <<<"$out"'

wdash; mkstate "$WST" 0 complete active
printf '# Plan\n\n### Task 1: full\n**Report:** done\n\n### Task 2: half-writ' > "$W/plan-revised.md"
wonce --no-color
ck "watch tasks: half-written trailing heading is dropped" 'grep -qxF "    Task 1: full" <<<"$out" && ! grep -q "half-writ" <<<"$out"'

wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** (to be filled later)\n\n### Task 3: gamma\n**Report:** (to be filled later)\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: first unfilled task is running while Execute runs" 'grep -qxF "$ESC[32m    Task 1: alpha$ESC[0m" <<<"$out" && grep -qxF "$ESC[1;97m    Task 2: beta$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m    Task 3: gamma$ESC[0m" <<<"$out" && [ "$(grep -cF "$ESC[1;97m    Task" <<<"$out")" -eq 1 ]'

wdash; mkstate "$WST" 0 complete active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** (to be filled later)\n\n### Task 3: gamma\n**Report:** (to be filled later)\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: incomplete tasks are pending when Execute is complete" 'grep -qxF "$ESC[32m    Task 1: alpha$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m    Task 2: beta$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m    Task 3: gamma$ESC[0m" <<<"$out" && [ "$(grep -cF "$ESC[1;97m" <<<"$out")" -eq 0 ]'

wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** done\n\n### Task 3: gamma\n**Report:** done\n' > "$W/plan-revised.md"
wonce
ck "watch tasks: running Execute with every Report filled marks no task running" 'grep -qxF "$ESC[1;97m  Execute$ESC[0m" <<<"$out" && grep -qxF "$ESC[32m    Task 1: alpha$ESC[0m" <<<"$out" && grep -qxF "$ESC[32m    Task 2: beta$ESC[0m" <<<"$out" && grep -qxF "$ESC[32m    Task 3: gamma$ESC[0m" <<<"$out" && [ "$(grep -cF "$ESC[1;97m    Task" <<<"$out")" -eq 0 ]'

wdash
printf '### Task 1: hist-done\n**Report:** done\n\n### Task 2: hist-open\n**Report:** (to be filled later)\n' > "$W/plan-revised.md"
mkdir -p "$W/iter-0"
printf '### Task 1: cur-done\n**Report:** done\n' > "$W/iter-0/fix-plan.md"
printf '%s' '{"iteration":1,"history":[{"iteration":0,"phases":{"brainstorm":{"status":"complete"},"plan":{"status":"complete"},"plan-testing":{"status":"complete"},"revise":{"status":"complete"},"execute":{"status":"running"},"verify":{"status":"complete"},"fullreview":{"status":"complete"},"qodo":{"status":"complete"},"receive-review":{"status":"complete"},"fix-plan":{"status":"complete"}}}],"phases":{"execute":{"status":"complete"},"verify":{"status":"pending"},"fullreview":{"status":"pending"},"qodo":{"status":"pending"},"receive-review":{"status":"pending"},"fix-plan":{"status":"pending"}}}' > "$WST"
wonce
ck "watch tasks: history block never marks a task running" '[ "$(grep -cF "$ESC[1;97m  Execute$ESC[0m" <<<"$out")" -eq 1 ] && grep -qxF "$ESC[38;5;244m    Task 2: hist-open$ESC[0m" <<<"$out" && grep -qxF "$ESC[32m    Task 1: cur-done$ESC[0m" <<<"$out" && [ "$(grep -cF "$ESC[1;97m" <<<"$out")" -eq 1 ]'

# --- watch style & truncation ----------------------------------------------
# SGR colour table, NO_COLOR/--color/--no-color precedence, and COLUMNS clipping with ellipsis.
wdash; mkstate "$WST" 0 running active
jq '.phases.verify.status = "failed" | .phases.qodo.status = "skipped"' "$WST" > "$W/tmp" && mv "$W/tmp" "$WST"
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** done\n\n### Task 3: gamma\n**Report:** _(to be filled by executor)_\n\n### Task 4: delta\n**Report:** _(to be filled by executor)_\n' > "$W/plan-revised.md"
wonce
ck "watch style: complete, running, and pending phases use the exact SGR table" 'grep -qxF "$ESC[32m  Brainstorm$ESC[0m" <<<"$out" && grep -qxF "$ESC[1;97m  Execute$ESC[0m" <<<"$out" && grep -qxF "$ESC[38;5;244m  Receive review$ESC[0m" <<<"$out"'
ck "watch style: failed phase is red with the failed suffix" 'grep -qxF "$ESC[31m  Verify (failed)$ESC[0m" <<<"$out"'
ck "watch style: skipped phase is yellow with the skipped suffix" 'grep -qxF "$ESC[33m  Qodo (skipped)$ESC[0m" <<<"$out"'
wonce --no-color
ck "watch style: --no-color emits no escape bytes" '[ $rc -eq 0 ] && ! grep -qF "$ESC[" <<<"$out" && grep -qx "  Execute" <<<"$out"'
NO_COLOR=1 wonce
ck "watch style: NO_COLOR=1 disables styling" '! grep -qF "$ESC[" <<<"$out"'
NO_COLOR=1 wonce --color
ck "watch style: --color overrides NO_COLOR" 'grep -qxF "$ESC[32m  Brainstorm$ESC[0m" <<<"$out"'
NO_COLOR=1 wonce --color --no-color
ck "watch style: --no-color wins over --color" '! grep -qF "$ESC[" <<<"$out"'
NO_COLOR=0 wonce
ck "watch style: NO_COLOR=0 (non-empty) disables styling" '! grep -qF "$ESC[" <<<"$out"'
NO_COLOR= wonce
ck "watch style: empty NO_COLOR keeps styling on a piped frame" 'grep -qxF "$ESC[32m  Brainstorm$ESC[0m" <<<"$out"'

wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 3: gamma\n**Report:** _(to be filled by executor — summarize what was done)_\n' > "$W/plan-revised.md"
COLUMNS=20 wonce --no-color
ck "watch style: COLUMNS=20 clips every line to 20 with an ellipsis" '[ $rc -eq 0 ] && [ "$(printf "%s\n" "$out" | maxlen)" -le 20 ] && grep -q "…" <<<"$out"'
COLUMNS=5 wonce --no-color
want5=$(cat <<'WEOF'
Ralp…

Iter…
  Br…
  Pl…
  Pl…
  Re…
  Ex…
    …
    …
    …
  Ve…
  Fu…
  Qo…
  Re…
  Fi…
WEOF
)
ck "watch style: COLUMNS=5 produces the exact clipped frame" '[ "$out" = "$want5" ]'
COLUMNS=1 wonce --no-color
ck "watch style: COLUMNS=1 emits a one-character ellipsis per non-empty line" '[ $rc -eq 0 ] && [ -z "$(printf "%s\n" "$out" | grep -v "^…$" | grep -v "^$")" ]'
COLUMNS=0 wonce --no-color; o0=$out
COLUMNS=abc wonce --no-color; oa=$out
ck "watch style: COLUMNS=0 and COLUMNS=abc fall back to 100" '[ "$o0" = "$want100" ] && [ "$oa" = "$want100" ] && ! grep -q "…" <<<"$o0" && ! grep -q "…" <<<"$oa"'
COLUMNS=5 "$CLONE/bin/ralph-watch" --state "$WST" --once > "$W/color5.out" 2>&1
ck "watch style: truncation runs on plain text, not escape bytes" '[ "$(sed -n 4p "$W/color5.out")" = "$ESC[32m  Br…$ESC[0m" ] && [ "$(sed -n 4p "$W/color5.out" | wc -c)" -eq 17 ]'

# --- watch CLI & --once guards ---------------------------------------------
# Missing/malformed state errors, flag validation, --interval clamping, broken pipe, and watch.pid bypass.
wdash
start=$SECONDS; wonce
ck "watch once: missing state exits 1 immediately" '[ $rc -eq 1 ] && [ "$out" = "ERROR: state file not found: $WST" ] && [ $((SECONDS - start)) -le 2 ]'
wdash; printf "{bad\n" > "$WST"
wonce
ck "watch once: invalid JSON exits 2 with a parse error" '[ $rc -eq 2 ] && grep -qF "ERROR: cannot parse $WST: " <<<"$out" && ! grep -qi traceback <<<"$out" '
wdash; printf "[]\n" > "$WST"
wonce
ck "watch once: non-object JSON exits 2" '[ $rc -eq 2 ] && [ "$out" = "ERROR: cannot parse $WST: state is not a JSON object" ]'
out=$("$CLONE/bin/ralph-watch" 2>&1 </dev/null); rc=$?
ck "watch cli: neither spec nor --state exits 2" '[ $rc -eq 2 ] && grep -qF "give <spec.md> or --state PATH" <<<"$out" '
out=$("$CLONE/bin/ralph-watch" --state /nonexistent --bogus 2>&1 </dev/null); rc=$?
ck "watch cli: unknown flag exits 2" '[ $rc -eq 2 ] && grep -qF "unrecognized arguments: --bogus" <<<"$out" '
fresh; printf "# no frontmatter\n" > "$SPEC"; mkstate "$ST" 0 running active
out=$("$CLONE/bin/ralph-watch" --state "$ST" --once --no-color 2>&1 </dev/null); rc=$?
ck "watch cli: --state skips spec resolution" '[ $rc -eq 0 ] && grep -qx "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: active  iteration: 0" <<<"$out" '
mkdir -p "$T/rel"; printf "not json\n" > "$T/rel/state.json"
out=$(cd "$T/rel" && "$CLONE/bin/ralph-watch" --state ./state.json --once 2>&1 </dev/null); rc=$?
ck "watch cli: relative --state is realpath'd in the error" '[ $rc -eq 2 ] && grep -qF "ERROR: cannot parse $T/rel/state.json:" <<<"$out" && ! grep -qF "cannot parse ./state.json" <<<"$out" '
wdash
cpu=$( { TIMEFORMAT=%U; time COLUMNS=100 RALPH_WATCH_WAIT_MS=1000 "$CLONE/bin/ralph-watch" --state "$WST" --interval 0 >/dev/null 2>&1 </dev/null; } 2>&1 ); rc=$?
ck "watch cli: --interval below the floor is clamped" '[ $rc -eq 1 ] && awk -v c="$cpu" "BEGIN{exit !(c+0 < 0.5)}"'
mkdir -p "$T/big"
jq -n '{spec_path:"/specs/feat.md",branch:"ralph/feat",base_commit:"0123456789abcdef",run_status:"running",iteration:1,current_phase:"execute",phases:{"execute":{"status":"running"}},history:[range(0;2000)|{iteration:1,recorded_at:"2026-01-01T00:00:00Z",phases:{"execute":{"status":"complete"},"verify":{"status":"complete"},"fullreview":{"status":"complete"},"qodo":{"status":"complete"},"receive-review":{"status":"complete"},"fix-plan":{"status":"complete"}}}]}' > "$T/big/state.json"
"$CLONE/bin/ralph-watch" --state "$T/big/state.json" --once 2>/dev/null | head -n 1 > "$T/big/first"; rc=${PIPESTATUS[0]}
ck "watch cli: a closed stdout pipe exits 0" '[ $rc -eq 0 ] && grep -qx "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: running  iteration: 1" "$T/big/first" '
wdash; mkstate "$WST" 0 running active
printf '### Task 1: alpha\n**Report:** done\n\n### Task 2: beta\n**Report:** _(to be filled by executor — summarize what was done)_\n\n### Task 3: gamma\n**Report:** _(to be filled by executor — summarize what was done)_\n' > "$W/plan-revised.md"
printf '{"pid": %d, "started_at": "2026-01-01T00:00:00Z"}\n' $$ > "$W/watch.pid"
cp "$W/watch.pid" "$W/before"
wonce --no-color
ck "watch once: a live watch.pid is ignored" '[ $rc -eq 0 ] && grep -qx "Iteration 0" <<<"$out" && ! grep -q "already running" <<<"$out" && cmp -s "$W/watch.pid" "$W/before" '

# --- watch live helper units -----------------------------------------------
cat > "$T/watch_units.py" <<'PYEOF'
import json, os, runpy, sys
mod = runpy.run_path(os.environ["WATCH_BIN"], run_name="ralph_watch")
state_ok, state_bad, spec_dir = sys.argv[1], sys.argv[2], sys.argv[3]
Line = mod["Line"]
lines = lambda n, running=-1: [Line(f"L{i}", "running" if i == running else "pending") for i in range(n)]
rows = [f"L{i}" for i in range(10)]
print(json.dumps({
    "quits": [list(mod["apply_key"](k, 7, 10, 100)) for k in ("q", "Q", "\x03")],
    "clamp": [list(mod["apply_key"](*a)) for a in (("\x1b[A",0,10,100),("\x1b[B",100,10,100),("\x1b[A",0,10,0),("\x1b[B",0,10,0))],
    "unknown": list(mod["apply_key"]("x", 5, 10, 100)),
    "page": [list(mod["apply_key"](*a)) for a in (("\x1b[6~",0,10,100),("\x1b[5~",10,10,100),("\x1b[6~",95,10,100))],
    "page_floor": [list(mod["apply_key"](*a)) for a in (("\x1b[6~",0,0,100),("\x1b[5~",2,-3,100))],
    "center": [mod["initial_offset"](lines(100, running=50), 10), mod["initial_offset"](lines(100, running=3), 10), mod["initial_offset"](lines(100, running=99), 10), mod["initial_offset"](lines(100), 10), mod["initial_offset"](lines(100, running=50), 0), mod["initial_offset"](lines(5, running=2), 10)],
    "viewport": [["|".join(v), o] for v, o in (mod["viewport"](rows,3,3), mod["viewport"](rows,99,3), mod["viewport"](rows,-4,3), mod["viewport"](rows,9,0), mod["viewport"]([],5,3))],
    "home_end": [mod["apply_key"]("\x1b[H", 5, 10, 100)[0], mod["apply_key"]("\x1b[F", 5, 10, 100)[0], mod["apply_key"]("\x1b[1~", 5, 10, 100)[0], mod["apply_key"]("\x1b[4~", 5, 10, 100)[0]],
    "poll_ok": (lambda f: [str(f is not None).lower(), f[0].text, f[0].status, any(l.status == "running" for l in f)])(mod["poll_frame"](state_ok, spec_dir)),
    "poll_bad": mod["poll_frame"](state_bad, spec_dir) is None,
    "poll_none": mod["poll_frame"](state_ok + ".absent", spec_dir) is None,
}))
PYEOF
fresh; mkdir -p "$S"; mkstate "$ST" 0 running running; printf "not json" > "$ST.bad"
watch_units
ck "watch keys: q, Q, and Ctrl-C quit with the offset unchanged" '[ "$(jq -c .quits <<<"$units")" = "[[7,true],[7,true],[7,true]]" ]'
ck "watch keys: Up/Down clamp at zero and max_offset" '[ "$(jq -c .clamp <<<"$units")" = "[[0,false],[100,false],[0,false],[0,false]]" ]'
ck "watch keys: an unbound key neither scrolls nor quits" '[ "$(jq -c .unknown <<<"$units")" = "[5,false]" ]'
ck "watch keys: PageDown/PageUp move exactly one height" '[ "$(jq -c .page <<<"$units")" = "[[10,false],[0,false],[100,false]]" ]'
ck "watch keys: page step floors the height at one" '[ "$(jq -c .page_floor <<<"$units")" = "[[1,false],[1,false]]" ]'
ck "watch viewport: initial offset centres the running line and clamps" '[ "$(jq -c .center <<<"$units")" = "[45,0,90,0,0,0]" ]'
ck "watch viewport: slices by height and clamps the offset" '[ "$(jq -c .viewport <<<"$units")" = "[[\"L3|L4|L5\",3],[\"L7|L8|L9\",7],[\"L0|L1|L2\",0],[\"L9\",9],[\"\",0]]" ]'
ck "watch keys: Home and End jump to the frame edges" '[ "$(jq -c .home_end <<<"$units")" = "[0,100,0,100]" ]'
ck "watch live: poll_frame renders a readable state" '[ "$(jq -c .poll_ok <<<"$units")" = "[\"true\",\"Ralph: feat.md  branch: ralph/feat  base: 0123456  status: running  iteration: 0\",\"plain\",true]" ]'
ck "watch live: poll_frame returns None for malformed or missing state" '[ "$(jq -c .poll_bad <<<"$units")" = true ] && [ "$(jq -c .poll_none <<<"$units")" = true ]'

# --- slash command ---------------------------------------------------------
ck "command: /ralph installed and uses no bash deadline" 'grep -q "timeout: 0" "$OMPDIR/commands/ralph.md" && grep -q "^description:" "$OMPDIR/commands/ralph.md"'

# --- watch autostart -------------------------------------------------------
# lib/watch.sh gnome-terminal spawn rules, RALPH_WATCH/RALPH_WATCH_COLOR, warnings, and prepare wait.
mkdir -p "$T/gnt"
printf '%s\n' '#!/usr/bin/env bash' 'set -u' '[ -n "${GT_ENV_LOG:-}" ] && printf "%s\n" "${RALPH_WATCH_WAIT_MS:-}" >> "$GT_ENV_LOG"' 'printf "%s\n" "$@" >> "${GT_LOG:?}"' '[ -n "${GT_FAIL:-}" ] && exit 1' 'exit 0' > "$T/gnt/gnome-terminal"
chmod +x "$T/gnt/gnome-terminal"
export GT_LOG="$T/gt.log"
WSPEC="$T/specs/feat.md"
wspawn() { # wspawn SPEC_DIR [VAR=VALUE ...]
    local d="$1"; shift
    ( unset RALPH_WATCH DISPLAY WAYLAND_DISPLAY
      local kv; for kv in "$@"; do export "$kv"; done
      export RALPH_INSTALL_DIR="$CLONE" GT_LOG
      PATH="${WPATH:-$PATH}" "$BASH" -euo pipefail -c \
        'source "$1/lib/watch.sh"; ralph_watch_autostart "$2" "$3" feat' \
        _ "$CLONE" "$WSPEC" "$d" )
}

mkdir -p "$T/wd1"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd1" DISPLAY=:0 2>&1); rc=$?
ck "watch autostart: auto opens one window when DISPLAY is set" '[ $rc -eq 0 ] && [ -z "$out" ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ]'
mkdir -p "$T/wd2"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd2" DISPLAY= WAYLAND_DISPLAY=wayland-0 2>&1); rc=$?
ck "watch autostart: auto opens one window when only WAYLAND_DISPLAY is set" '[ $rc -eq 0 ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ]'
mkdir -p "$T/wd3"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd3" 2>&1); rc=$?
ck "watch autostart: auto is a silent no-op without a display" '[ $rc -eq 0 ] && [ -z "$out" ] && [ ! -s "$GT_LOG" ]'
mkdir -p "$T/wd4"
: > "$GT_LOG"
for v in 0 no false; do out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd4" RALPH_WATCH=$v DISPLAY=:0 2>&1); rc=$?; [ $rc -eq 0 ] || break; done
ck "watch autostart: 0/no/false disable the window even with a display" '[ $rc -eq 0 ] && [ -z "$out" ] && [ ! -s "$GT_LOG" ]'
mkdir -p "$T/wd5"
: > "$GT_LOG"
for v in 1 yes true; do out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd5" RALPH_WATCH=$v 2>&1); rc=$?; [ $rc -eq 0 ] || break; done
ck "watch autostart: 1/yes/true force the window without a display" '[ $rc -eq 0 ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 3 ]'
mkdir -p "$T/wd6"
: > "$GT_LOG"
PATH="$T/gnt:$PATH" wspawn "$T/wd6" RALPH_WATCH=maybe DISPLAY=:0; first=$(grep -c "^--window$" "$GT_LOG"); : > "$GT_LOG"; PATH="$T/gnt:$PATH" wspawn "$T/wd6" RALPH_WATCH=maybe
ck "watch autostart: unknown value falls back to the display check" '[ "$first" -eq 1 ] && [ ! -s "$GT_LOG" ]'
mkdir -p "$T/wd7"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd7" RALPH_WATCH=1 2>&1); rc=$?
ck "watch autostart: spawn argv is exactly the documented vector" '[ $rc -eq 0 ] && [ "$(tr "\n" "|" < "$GT_LOG")" = "--window|--title=Ralph: feat|--|$CLONE/bin/ralph-watch|--color|$WSPEC|" ]'
mkdir -p "$T/wd12"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd12" RALPH_WATCH=1 RALPH_WATCH_COLOR=0 2>&1); rc=$?
ck "watch autostart: RALPH_WATCH_COLOR=0 omits --color" '[ $rc -eq 0 ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ] && ! grep -qx -- "--color" "$GT_LOG"'
mkdir -p "$T/empty"
: > "$GT_LOG"
out=$(PATH="$T/empty" wspawn "$T/wd8" RALPH_WATCH=1 2>&1); rc=$?
ck "watch autostart: missing gnome-terminal warns once and returns 0" '[ $rc -eq 0 ] && [ "$(grep -c "^WARNING:" <<<"$out")" -eq 1 ] && [ "$out" = "WARNING: gnome-terminal not found; no dashboard window. Run it yourself: ralph watch --color $WSPEC" ] && [ ! -s "$GT_LOG" ]'
mkdir -p "$T/wd9"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd9" RALPH_WATCH=1 GT_FAIL=1 2>&1); rc=$?
ck "watch autostart: failed spawn warns once and returns 0" '[ $rc -eq 0 ] && [ "$(grep -c "^WARNING:" <<<"$out")" -eq 1 ] && [ "$out" = "WARNING: could not open the dashboard window. Run it yourself: ralph watch --color $WSPEC" ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ]'
mkdir -p "$T/wd10"
printf '{"pid": %d, "started_at": "2026-01-01T00:00:00Z"}\n' $$ > "$T/wd10/watch.pid"
: > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" wspawn "$T/wd10" RALPH_WATCH=1 2>&1); rc=$?
ck "watch autostart: a live watch.pid suppresses the window" '[ $rc -eq 0 ] && [ -z "$out" ] && [ ! -s "$GT_LOG" ]'
mkdir -p "$T/wd11"
printf '{"pid": %d, "started_at": "2026-01-01T00:00:00Z"}\n' "$(cat /proc/sys/kernel/pid_max)" > "$T/wd11/watch.pid"
out1=$(PATH="$T/gnt:$PATH" wspawn "$T/wd11" RALPH_WATCH=1 2>&1); rc=$?
stale1=$(grep -c "^--window$" "$GT_LOG"); : > "$GT_LOG"
printf "not json" > "$T/wd11/watch.pid"
out2=$(PATH="$T/gnt:$PATH" wspawn "$T/wd11" RALPH_WATCH=1 2>&1); rc2=$?
stale2=$(grep -c "^--window$" "$GT_LOG")
ck "watch autostart: a stale or unreadable watch.pid still spawns" '[ $rc -eq 0 ] && [ $rc2 -eq 0 ] && [ -z "$out1" ] && [ -z "$out2" ] && [ "$stale1" -eq 1 ] && [ "$stale2" -eq 1 ]'
fresh; : > "$GT_LOG"
PATH="$T/gnt:$PATH" RALPH_WATCH=1 GT_LOG="$GT_LOG" ralph_run
ck "watch autostart: a run opens exactly one window and exits 0" '[ $rc -eq 0 ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ] && [ "$(grep -cF "$CLONE/bin/ralph-watch" "$GT_LOG")" -eq 1 ] && ! grep -q "^WARNING:" <<<"$out" && [ "$(js .run_status)" = complete ]'
: > "$GT_LOG"
PATH="$T/gnt:$PATH" RALPH_WATCH=1 GT_LOG="$GT_LOG" ralph_run
ck "watch autostart: a completed rerun opens no window" '[ $rc -eq 0 ] && grep -q "Ralph.s Loop: complete" <<<"$out" && [ "$(js .run_status)" = complete ] && [ ! -s "$GT_LOG" ]'
fresh; : > "$GT_LOG"; : > "$T/gt.env"
out=$(PATH="$T/gnt:$PATH" RALPH_WATCH=1 GT_LOG="$GT_LOG" GT_ENV_LOG="$T/gt.env" ralph prepare "$SPEC" 2>&1 </dev/null); prc=$?
ck "watch autostart: prepare opens the dashboard with the pre-state wait" '[ $prc -eq 0 ] && [ "$(grep -c "^--window$" "$GT_LOG")" -eq 1 ] && [ "$(grep -cF "$CLONE/bin/ralph-watch" "$GT_LOG")" -eq 1 ] && [ "$(cat "$T/gt.env")" = 86400000 ]'
fresh; : > "$GT_LOG"
out=$(PATH="$T/gnt:$PATH" RALPH_WATCH=0 GT_LOG="$GT_LOG" ralph prepare "$SPEC" 2>&1 </dev/null); prc=$?
ck "watch autostart: prepare respects RALPH_WATCH=0" '[ $prc -eq 0 ] && [ ! -s "$GT_LOG" ]'
fresh; : > "$GT_LOG"
PATH="$T/gnt:$PATH" RALPH_WATCH=1 GT_FAIL=1 GT_LOG="$GT_LOG" ralph_run
ck "watch autostart: a failed window leaves the run complete" '[ $rc -eq 0 ] && [ "$(js .run_status)" = complete ] && [ "$(js '.phases.execute.status')" = complete ] && [ "$(grep -c "could not open the dashboard window" <<<"$out")" -eq 1 ] && [ -f "$S/iter-0/review.md" ]'

# --- watch lifecycle -------------------------------------------------------
# Live watcher PID ownership/staleness, waiting frames, malformed-state recovery, signals, and PTY behavior.
wdash; mkstate "$WST" 0 running active
wstart "$WST"
waitfor '[ -s "$W/watch.pid" ]'
ck "watch pid: live run claims watch.pid with its own pid and a UTC timestamp" '[ "$(jq -r .pid "$W/watch.pid")" = "$wpid" ] && watch_pid_ok "$W/watch.pid" "$wpid"'
wstop

wdash; mkstate "$WST" 0 running active
printf '{"pid": %d, "started_at": "2026-01-01T00:00:00Z"}\n' $$ > "$W/watch.pid"
cp "$W/watch.pid" "$W/before"
out=$(RALPH_WATCH_WAIT_MS=2000 timeout 5 "$CLONE/bin/ralph-watch" --state "$WST" --no-color </dev/null 2>&1); rc=$?
ck "watch pid: live owner refuses a second watcher and keeps the file" '[ $rc -eq 0 ] && [ "$out" = "ralph watch already running (pid $$)" ] && cmp -s "$W/watch.pid" "$W/before"'

W="$T/wd3/deep/nested"; WST="$W/state.json"; rm -rf "$T/wd3"
out=$(RALPH_WATCH_WAIT_MS=1000 timeout 5 "$CLONE/bin/ralph-watch" --state "$WST" --no-color --interval 50 </dev/null 2>&1); rc=$?
ck "watch pid: a missing spec dir is created and released on the wait deadline" '[ $rc -eq 1 ] && [ -d "$W" ] && [ ! -e "$W/watch.pid" ] && grep -qF "ERROR: no state file at $WST after 1s." <<<"$out"'

wdash; mkstate "$WST" 0 running active
dead=$(cat /proc/sys/kernel/pid_max)
printf '{"pid": %d, "started_at": "2026-01-01T00:00:00Z"}\n' "$dead" > "$W/watch.pid"
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"'
ck "watch pid: a stale dead pid is replaced" 'watch_pid_ok "$W/watch.pid" "$wpid" && ! grep -q "already running" "$T/live.out"'
wstop

wdash; mkstate "$WST" 0 running active
printf "not json" > "$W/watch.pid"
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"'
ck "watch pid: a non-JSON pid file is replaced" 'watch_pid_ok "$W/watch.pid" "$wpid" && ! grep -q "already running" "$T/live.out"'
wstop

wdash; mkstate "$WST" 0 running active
printf '{"pid": "%d", "started_at": "2026-01-01T00:00:00Z"}\n' $$ > "$W/watch.pid"
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"'
ck "watch pid: a string pid is treated as stale" 'watch_pid_ok "$W/watch.pid" "$wpid" && ! grep -q "already running" "$T/live.out"'
wstop

wdash; mkstate "$WST" 0 running active
absent_ok=0; absent_live=0
printf '{"started_at": "2026-01-01T00:00:00Z"}\n' > "$W/watch.pid"
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"' && absent_ok=1
absent_live=$(grep -c "already running" "$T/live.out")
wstop
array_ok=0
printf '[123]\n' > "$W/watch.pid"
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"' && array_ok=1
ck "watch pid: an absent pid or non-object JSON is replaced" '[ "$absent_ok" -eq 1 ] && [ "$absent_live" -eq 0 ] && [ "$array_ok" -eq 1 ] && ! grep -q "already running" "$T/live.out"'
wstop


fresh
out=$(COLUMNS=200 LINES=60 RALPH_WATCH_WAIT_MS=1000 timeout 5 "$CLONE/bin/ralph-watch" "$SPEC" --no-color --interval 50 </dev/null 2>"$T/e"); rc=$?
ck "watch live: missing state draws the waiting frame once, then exits 1 with the spec hint" '[ $rc -eq 1 ] && [ "$(grep -cxF "Waiting for $ST…" <<<"$out")" -eq 1 ] && [ "$(cat "$T/e")" = "ERROR: no state file at $ST after 1s. Start the loop first: ralph $SPEC" ] && ! grep -qF "$ESC[?1049h" <<<"$out"'

mkdir -p "$T/w sp"; WST="$T/w sp/state.json"; q="'$WST'"
out=$(RALPH_WATCH_WAIT_MS=1000 timeout 5 "$CLONE/bin/ralph-watch" --state "$WST" --no-color --interval 50 </dev/null 2>"$T/e"); rc=$?
ck "watch live: --state hint shell-quotes a path containing a space" '[ $rc -eq 1 ] && grep -qF "ERROR: no state file at $WST after 1s. Start the loop first: ralph watch --state $q" "$T/e"'

wdash
RALPH_WATCH_WAIT_MS=30000 wstart "$WST"
waitfor_file "$T/live.out" "Waiting for $WST"
mkstate "$WST" 0 running active
waitfor_file "$T/live.out" "Ralph: feat.md"
ck "watch live: state appearing after start switches frames without a restart" '[ "$(grep -n "^Waiting for " "$T/live.out" | cut -d: -f1)" -lt "$(grep -n "^Ralph: " "$T/live.out" | cut -d: -f1)" ] && grep -qxF "    (plan not written yet)" "$T/live.out"'
wstop

wdash; printf '{bad\n' > "$WST"
RALPH_WATCH_WAIT_MS=30000 wstart "$WST"
waitfor_file "$T/live.out" "Waiting for $WST"
mkstate "$WST" 0 running active
waitfor_file "$T/live.out" "Ralph: feat.md"
ck "watch live: a malformed state at launch retries until it becomes readable" '[ "$(grep -c "^Waiting for " "$T/live.out")" -ge 1 ] && [ "$(grep -c "^Ralph: " "$T/live.out")" -ge 1 ] && kill -0 "$wpid" && [ ! -s "$T/live.err" ]'
wstop
ck "watch live: malformed launch exits cleanly on SIGTERM" '[ "$wrc" -eq 0 ]'

wdash; mkstate "$WST" 0 running active
RALPH_WATCH_WAIT_MS=30000 wstart "$WST"
waitfor_file "$T/live.out" "status: active"
h1=$(grep -c "^Ralph: " "$T/live.out")
printf '{"iteration": 0, "phases":' > "$WST"
sleep 0.5
h2=$(grep -c "^Ralph: " "$T/live.out")
kept=0
[ "$h1" -eq 1 ] && [ "$h2" -eq "$h1" ] && kill -0 "$wpid" && [ ! -s "$T/live.err" ] && kept=1
mkstate "$WST" 0 complete halted
waitfor_file "$T/live.out" "status: halted"
ck "watch live: malformed state keeps the last good frame and recovers" '[ "$kept" -eq 1 ] && [ "$(grep -c "^Ralph: " "$T/live.out")" -eq 2 ]'
wstop

wdash; mkstate "$WST" 0 complete complete
out=$(COLUMNS=200 LINES=60 RALPH_WATCH_WAIT_MS=200 timeout 2 "$CLONE/bin/ralph-watch" --state "$WST" --no-color --interval 50 </dev/null 2>"$T/e"); rc=$?
ck "watch live: a complete run renders once and exits" '[ $rc -eq 0 ] && [ "$(grep -cxF "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: complete  iteration: 0" <<<"$out")" -eq 1 ] && grep -qxF "Iteration 0" <<<"$out" && [ ! -s "$T/e" ]'

wdash; mkstate "$WST" 0 running halted
out=$(COLUMNS=200 LINES=60 RALPH_WATCH_WAIT_MS=200 timeout 2 "$CLONE/bin/ralph-watch" --state "$WST" --no-color --interval 50 </dev/null 2>"$T/e"); rc=$?
ck "watch live: a halted run renders once and exits" '[ $rc -eq 0 ] && [ "$(grep -cxF "Ralph: feat.md  branch: ralph/feat  base: 0123456  status: halted  iteration: 0" <<<"$out")" -eq 1 ] && [ ! -s "$T/e" ]'

# PTY harness for live ralph-watch checks. Modes: "" (quit & restore), "winch" (SIGWINCH redraw),
# "resize" (TIOCSWINSZ re-measure), "scroll" (full-frame dump to scrollback on quit).
cat > "$T/pty_watch.py" <<'PYEOF'
import fcntl, os, pty, select, signal, struct, sys, termios, time

bin_path, state = sys.argv[1], sys.argv[2]
mode = sys.argv[3] if len(sys.argv) > 3 else ""
pid, fd = pty.fork()
if pid == 0:
    if mode in ("resize", "scroll"):
        os.environ.pop("COLUMNS", None)
        os.environ.pop("LINES", None)
    else:
        os.environ["COLUMNS"] = "200"
        os.environ["LINES"] = "60"
    os.execv(bin_path, [bin_path, "--state", state, "--no-color", "--interval", "50"])

if mode in ("resize", "scroll"):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))

def drain(deadline, needle=None):
    """Read pty bytes until deadline, EOF, or needle; return what arrived."""
    buf = b""
    while time.time() < deadline:
        ready, _, _ = select.select([fd], [], [], 0.05)
        if not ready:
            continue
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        if needle is not None and needle in buf:
            break
    return buf

out = drain(time.time() + 5, b"Ralph: ")
if mode == "winch":
    os.kill(pid, signal.SIGWINCH)
    out += drain(time.time() + 5, b"\x1b[H\x1b[2J")
    sys.stdout.write("CLEARS %d\n" % out.count(b"\x1b[H\x1b[2J"))
if mode == "resize":
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 20, 40, 0, 0))
    os.kill(pid, signal.SIGWINCH)
    needle = b"Ralph: feat.md  branch: ralph/feat  bas\xe2\x80\xa6"
    out += drain(time.time() + 5, needle)
    sys.stdout.write("TRUNC %d\n" % out.count(needle))
os.write(fd, b"q")
tail = drain(time.time() + 5, b"Press Enter")
os.write(fd, b"\r")
tail += drain(time.time() + 5)
sys.stdout.write("RESTORE %d\n" % tail.count(b"\x1b[?25h\x1b[?1049l"))
sys.stdout.write("CLEAR3 %d\n" % tail.count(b"\x1b[2J\x1b[3J\x1b[H"))
if mode == "scroll":
    sys.stdout.write("DUMP %d\n" % tail.count(b"Task 60"))
status = None
deadline = time.time() + 5
while time.time() < deadline:
    got, st = os.waitpid(pid, os.WNOHANG)
    if got:
        status = st
        break
    time.sleep(0.05)
if status is None:
    os.kill(pid, signal.SIGKILL)
    _, status = os.waitpid(pid, 0)
code = os.WEXITSTATUS(status) if os.WIFEXITED(status) else 128 + os.WTERMSIG(status)
sys.stdout.write("RC %d\n" % code)
PYEOF

wdash; mkstate "$WST" 0 running active
wstart "$WST"
waitfor 'watch_pid_ok "$W/watch.pid" "$wpid"'
sleep 0.2
wstop
ck "watch live: SIGTERM removes watch.pid and exits 0" '[ "$wrc" -eq 0 ] && [ ! -e "$W/watch.pid" ] && [ ! -s "$T/live.err" ]'

wdash
out=$(RALPH_WATCH_WAIT_MS=30000 timeout --preserve-status -s INT 2 "$CLONE/bin/ralph-watch" --state "$WST" --no-color --interval 50 </dev/null 2>&1); rc=$?
ck "watch live: SIGINT removes watch.pid and exits 0" '[ $rc -eq 0 ] && grep -qF "Waiting for $WST" <<<"$out" && [ ! -e "$W/watch.pid" ]'

wdash; mkstate "$WST" 0 running active
out=$(timeout 20 python3 "$T/pty_watch.py" "$CLONE/bin/ralph-watch" "$WST"); rc=$?
ck "watch live: q in a real terminal exits 0 and removes watch.pid" '[ $rc -eq 0 ] && grep -qx "RC 0" <<<"$out" && [ ! -e "$W/watch.pid" ]'
ck "watch live: q restores the cursor and primary screen" '[ "$(awk "/^RESTORE /{print \$2}" <<<"$out")" -eq 1 ]'

out=$(timeout 20 python3 "$T/pty_watch.py" "$CLONE/bin/ralph-watch" "$WST" winch); rc=$?
ck "watch live: SIGWINCH redraws the frame" '[ "$(awk "/^CLEARS /{print \$2}" <<<"$out")" -ge 2 ] && grep -qx "RC 0" <<<"$out"'

wdash; mkstate "$WST" 0 running active
out=$(timeout 20 python3 "$T/pty_watch.py" "$CLONE/bin/ralph-watch" "$WST" resize); rc=$?
ck "watch live: TIOCSWINSZ re-measures the frame" '[ $rc -eq 0 ] && [ "$(awk "/^TRUNC /{print \$2}" <<<"$out")" -ge 1 ] && grep -qx "RC 0" <<<"$out" && [ ! -e "$W/watch.pid" ]'

wdash; mkstate "$WST" 0 running active
{ for i in $(seq 1 60); do printf '### Task %d: task %d\n**Report:** _(to be filled by executor)_\n\n' "$i" "$i"; done; } > "$W/plan-revised.md"
out=$(timeout 20 python3 "$T/pty_watch.py" "$CLONE/bin/ralph-watch" "$WST" scroll); rc=$?
ck "watch live: q dumps the full frame for native scrolling" '[ $rc -eq 0 ] && [ "$(awk "/^DUMP /{print \$2}" <<<"$out")" -ge 1 ] && [ "$(awk "/^CLEAR3 /{print \$2}" <<<"$out")" -ge 1 ] && grep -qx "RC 0" <<<"$out" && [ ! -e "$W/watch.pid" ]'

wdash; W1="$W"; WST1="$WST"; mkstate "$WST1" 0 running active
wdash; W2="$W"; WST2="$WST"; mkstate "$WST2" 0 running active
wstart "$WST1"; p1=$wpid
wstart "$WST2"; p2=$wpid
waitfor '[ -s "$W1/watch.pid" ] && [ -s "$W2/watch.pid" ]'
ck "watch live: two specs keep independent pid files" 'kill -0 "$p1" && kill -0 "$p2" && [ "$p1" != "$p2" ] && [ "$(jq -r .pid "$W1/watch.pid")" = "$p1" ] && [ "$(jq -r .pid "$W2/watch.pid")" = "$p2" ]'
kill -TERM "$p1" "$p2"; wait "$p1" "$p2" 2>/dev/null

wdash; mkstate "$WST" 0 running active
wstart "$WST"
waitfor '[ -s "$W/watch.pid" ]'
first=$(jq -r .pid "$W/watch.pid")
out=$(RALPH_WATCH_WAIT_MS=2000 timeout 5 "$CLONE/bin/ralph-watch" --state "$WST" --no-color </dev/null 2>&1); rc=$?
ck "watch live: a second watcher for the same spec exits 0" '[ $rc -eq 0 ] && [ "$out" = "ralph watch already running (pid $first)" ] && [ "$(jq -r .pid "$W/watch.pid")" = "$first" ] && kill -0 "$first"'
wstop

# --- phase-1 extension -----------------------------------------------------
# Tests extensions/phase1-max-thinking.js `input` and `tool_call` hooks in Node (skipped if `node` is absent).
if command -v node >/dev/null 2>&1; then
    cp "$CLONE/extensions/phase1-max-thinking.js" "$T/phase1.mjs"
    cat > "$T/phase1_test.mjs" <<'JSEOF'
import { pathToFileURL } from "node:url";

const mod = await import(pathToFileURL(process.argv[2]).href);
const handlers = {};
const pi = { on: (name, fn) => { handlers[name] = fn; } };
mod.default(pi);
const context = (id) => ({ sessionManager: { getSessionId: () => id } });
const clean = (value) => (value === undefined ? null : value);
const out = {};

const one = context("s1");
out.marker = clean(await handlers.input({ text: "Ralph's Loop — Phase 1" }, one));
out.prose = clean(await handlers.input({ text: "hello" }, one));
out.slash = clean(await handlers.input({ text: "/exit" }, one));
out.indented = clean(await handlers.input({ text: "  /hotkeys" }, one));
out.already = clean(await handlers.input({ text: "hello ultrathink" }, one));
await handlers.tool_call({ toolName: "write", input: { path: "/x/spec-reviewed.md" } }, one);
out.afterSpec = clean(await handlers.input({ text: "hello" }, one));

const two = context("s2");
await handlers.input({ text: "Phase 1 — interactive brainstorm" }, two);
await handlers.tool_call({ toolName: "bash", input: { command: "ralph spec.md --from plan" } }, two);
out.afterLoop = clean(await handlers.input({ text: "hello" }, two));

console.log(JSON.stringify(out));
JSEOF
    out=$(node "$T/phase1_test.mjs" "$T/phase1.mjs" 2>&1); rc=$?
    ck "extension: phase-1 marker is not rewritten" '[ $rc -eq 0 ] && [ "$(jq -r .marker <<<"$out")" = null ]'
    ck "extension: prose gets ultrathink during phase 1" '[ "$(jq -r .prose.text <<<"$out")" = "hello ultrathink" ]'
    ck "extension: slash commands are never rewritten" '[ "$(jq -r .slash <<<"$out")" = null ] && [ "$(jq -r .indented <<<"$out")" = null ]'
    ck "extension: writing spec-reviewed ends phase-1 rewriting" '[ "$(jq -r .afterSpec <<<"$out")" = null ]'
    ck "extension: starting the loop ends phase-1 rewriting" '[ "$(jq -r .afterLoop <<<"$out")" = null ]'
fi

# --- install guards --------------------------------------------------------
# Prerequisite failure behavior, foreign-file refusal, --standards-dir, optional deps, and --uninstall.
mkdir -p "$T/noomp"
for b in bash dirname readlink just jq git qodo; do ln -sf "$(PATH="$T/stubs:$SYSPATH" command -v "$b")" "$T/noomp/$b"; done
out=$(PATH="$T/noomp" "$CLONE/install.sh" --prefix "$T/p2" --omp-agent-dir "$T/oa2" 2>&1); rc=$?
ck "install: missing omp reported, nothing installed" '[ $rc -eq 1 ] && grep -q "MISSING: omp" <<<"$out" && [ ! -e "$T/p2/bin/ralph" ]'
ck "install: required-prerequisite failure stays silent about optional ones" '! grep -q "MISSING (optional)" <<<"$out"'
mkdir -p "$T/p3/bin"; echo foreign > "$T/p3/bin/ralph"
out=$("$CLONE/install.sh" --prefix "$T/p3" --omp-agent-dir "$T/oa3" 2>&1); rc=$?
ck "install: refuses to overwrite foreign ralph" '[ $rc -eq 1 ] && [ "$(cat "$T/p3/bin/ralph")" = foreign ]'
out=$("$CLONE/install.sh" --prefix "$PREFIX" --omp-agent-dir "$OMPDIR" --uninstall 2>&1); rc=$?
ck "uninstall: removes every own symlink" '[ $rc -eq 0 ] && [ ! -e "$PREFIX/bin/ralph" ] && [ ! -e "$OMPDIR/commands/ralph.md" ] && [ ! -e "$OMPDIR/extensions/phase1-max-thinking.js" ] && [ ! -e "$OMPDIR/skills/brainstorming" ] && [ ! -e "$OMPDIR/skills/go-coding-standards" ]'
mkdir -p "$T/standards/go-coding-standards" "$T/standards/ginkgo-testing-standards"
printf '# Go\n' > "$T/standards/go-coding-standards/SKILL.md"
printf '# Ginkgo\n' > "$T/standards/ginkgo-testing-standards/SKILL.md"
out=$("$CLONE/install.sh" --prefix "$T/p4" --omp-agent-dir "$T/oa4" --standards-dir "$T/standards" 2>&1); rc=$?
ck "install: standards skills linked into omp skills dir" '[ $rc -eq 0 ] && [ -L "$T/oa4/skills/go-coding-standards" ] && [ -L "$T/oa4/skills/ginkgo-testing-standards" ]'
out=$("$CLONE/install.sh" --prefix "$T/p4" --omp-agent-dir "$T/oa4" --standards-dir "$T/standards" --uninstall 2>&1); rc=$?
ck "uninstall: standards skills removed" '[ $rc -eq 0 ] && [ ! -e "$T/oa4/skills/go-coding-standards" ] && [ ! -e "$T/oa4/skills/ginkgo-testing-standards" ]'
mkdir -p "$T/badstandards"
out=$("$CLONE/install.sh" --prefix "$T/p5" --omp-agent-dir "$T/oa5" --standards-dir "$T/badstandards" 2>&1); rc=$?
ck "install: incomplete standards dir fails" '[ $rc -eq 1 ] && grep -q "does not contain go-coding-standards" <<<"$out"'
mkdir -p "$T/nopy"
for b in bash dirname readlink just jq git qodo mkdir ln rm; do ln -sf "$(PATH="$T/stubs:$SYSPATH" command -v "$b")" "$T/nopy/$b"; done
ln -sf "$T/stubs/omp" "$T/nopy/omp"
out=$(PATH="$T/nopy" "$CLONE/install.sh" --prefix "$T/p8" --omp-agent-dir "$T/oa8" 2>&1); rc=$?
ck "install: missing python3 and gnome-terminal are optional" '[ $rc -eq 0 ] && grep -qF "MISSING (optional): python3 — needed for" <<<"$out" && grep -qF "https://www.python.org/downloads/" <<<"$out" && grep -qF "MISSING (optional): gnome-terminal — needed for" <<<"$out" && grep -qF "https://wiki.gnome.org/Apps/Terminal" <<<"$out" && ! grep -q "^MISSING: python3" <<<"$out" && ! grep -q "^MISSING: gnome-terminal" <<<"$out" && [ -L "$T/p8/bin/ralph-watch" ]'
out=$(PATH="$T/nopy" "$CLONE/install.sh" --prefix "$T/p8" --omp-agent-dir "$T/oa8" 2>&1); rc=$?
ck "install: rerun keeps the watch link and reports it" '[ $rc -eq 0 ] && grep -qF "Already installed: $T/p8/bin/ralph-watch" <<<"$out" && [ "$(readlink "$T/p8/bin/ralph-watch")" = "$CLONE/bin/ralph-watch" ]'
mkdir -p "$T/p7/bin"; echo foreign > "$T/p7/bin/ralph-watch"
out=$(PATH="$T/nopy" "$CLONE/install.sh" --prefix "$T/p7" --omp-agent-dir "$T/oa7" 2>&1); rc=$?
ck "install: a foreign watch file is refused" '[ $rc -eq 1 ] && [ "$(cat "$T/p7/bin/ralph-watch")" = foreign ] && [ ! -L "$T/p7/bin/ralph-watch" ] && grep -qF "is not a symlink into $CLONE" <<<"$out"'
out=$(PATH="$T/nopy" "$CLONE/install.sh" --prefix "$T/p8" --omp-agent-dir "$T/oa8" --uninstall 2>&1); rc=$?
ck "uninstall: removes the ralph-watch link" '[ $rc -eq 0 ] && [ ! -e "$T/p8/bin/ralph-watch" ] && [ ! -L "$T/p8/bin/ralph-watch" ]'
mkdir -p "$T/p9/bin"; echo foreign > "$T/p9/bin/ralph-watch"
out=$(PATH="$T/nopy" "$CLONE/install.sh" --prefix "$T/p9" --omp-agent-dir "$T/oa9" --uninstall 2>&1); rc=$?
ck "uninstall: a foreign watch file survives" '[ $rc -eq 1 ] && [ "$(cat "$T/p9/bin/ralph-watch")" = foreign ] && grep -qF "does not point into $CLONE" <<<"$out"'

echo "=== $pass passed, $fail failed"
[ "$fail" -eq 0 ]
