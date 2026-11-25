#!/usr/bin/env bash
# Regression suite. Stubs omp/qodo, throwaway git repos under mktemp -d. No network, no model calls.
set -u

CLONE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
SYSPATH="$PATH"
pass=0
fail=0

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
mkdir -p "$T/stubs"
cat > "$T/stubs/omp" <<'EOF'
#!/usr/bin/env bash
# Phase comes from RALPH_PHASE_NAME (set by lib/agent.sh). Outputs go to RALPH_PHASE_OUTPUT.
# Interactive phase 1 passes no phase env and takes the prompt as its last positional argument.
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
        qodo)
            write_out
            printf '## Phase 7: Qodo Review\n\nNo findings.\n' >> "$out" ;;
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
ck "install: bin and /ralph symlinks created" '[ $rc -eq 0 ] && [ -L "$PREFIX/bin/ralph" ] && [ -L "$OMPDIR/commands/ralph.md" ] && [ -L "$OMPDIR/extensions/phase1-max-thinking.js" ]'
export PATH="$T/stubs:$PREFIX/bin:$SYSPATH"
export STUB_LOG="$T/calls.log"
unset STUB_FAIL_PHASE STUB_SKIP_OUTPUT STUB_STOP_AT STUB_NO_DECISION STUB_SLEEP_PHASE
unset STUB_NO_TASKS STUB_NO_MARKER STUB_QODO_AUTH_FAIL STUB_QODO_UNSUPPORTED STUB_PHASE_LOG
unset RALPH_PHASE_TIMEOUT RALPH_EXECUTE_TIMEOUT RALPH_MAX_COST_USD
unset RALPH_MODEL_DEFAULT RALPH_MODEL_PLAN RALPH_MODEL_EXECUTE

# --- helpers ---------------------------------------------------------------
n=0
mkrepo() {
    mkdir -p "$1"
    git -C "$1" init -q -b main
    echo base > "$1/README"
    git -C "$1" add README
    git -C "$1" -c core.hooksPath=/dev/null -c user.name=t -c user.email=t@t commit -qm init
    git -C "$1" remote add origin "https://github.com/example/$(basename "$1").git"
    git -C "$1" update-ref refs/remotes/origin/main HEAD
}
mkspec() {
    mkdir -p "$(dirname "$1")"
    printf -- '---\ntitle: x\nrepo: %s\ntest_cmd: go test\n---\n# Spec\n' "$2" > "$1"
}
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
ralph_run() {
    out=$(ralph "$SPEC" 2>&1 </dev/null)
    rc=$?
}
js() { jq -r "$1" "$ST"; }
calls() { cut -d' ' -f1-3 "$STUB_LOG" | tr '\n' ';'; }

# --- wrapper ---------------------------------------------------------------
out=$(ralph 2>&1 </dev/null); rc=$?
ck "wrapper: no args -> usage, exit 2" '[ $rc -eq 2 ] && grep -q "Usage: ralph" <<<"$out"'
out=$(ralph --help 2>&1 </dev/null); rc=$?
ck "wrapper: --help exit 0" '[ $rc -eq 0 ] && grep -q "Usage: ralph" <<<"$out"'
out=$(ralph "$T/nope.md" --from bogus 2>&1 </dev/null); rc=$?
ck "wrapper: unknown --from rejected before any work" '[ $rc -eq 2 ] && grep -q "unknown start phase" <<<"$out"'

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
ck "--from plan: starts at plan and keeps the reviewed spec" '[ $rc -eq 0 ] && [ "$(calls)" = "omp plan 0;omp plan-testing 0;omp revise 0;omp execute 0;omp verify 0;omp verify 0;omp qodo 0;omp receive-review 0;" ]'
ck "--from plan: brainstorm marked complete, spec untouched" '[ "$(js ".phases.brainstorm.status")" = complete ] && grep -qx "G1. agreed with the user" "$S/spec-reviewed.md" && grep -q "Starting at phase 2" <<<"$out"'
fresh; STUB_FAIL_PHASE=brainstorm ralph_run
printf '# Reviewed\n\n## Goals\nG1. recovered by hand\n' > "$S/spec-reviewed.md"
out=$(ralph "$SPEC" --from plan 2>&1 </dev/null); rc=$?
ck "--from plan: recovers a run whose brainstorm never completed" '[ $rc -eq 0 ] && [ "$(js ".phases.brainstorm.status")" = complete ] && [ "$(js .run_status)" = complete ]'

# --- happy path ------------------------------------------------------------
fresh
base=$(git -C "$R" rev-parse HEAD)
ralph_run
default_model="enmaas-glm-5-3/rits/deepseek-ai/DeepSeek-V4.1-Flash-1017"
ck "happy: exit 0, complete at iteration 0" '[ $rc -eq 0 ] && [ "$(js .run_status)" = complete ] && [ "$(js .iteration)" = 0 ]'
ck "happy: phase order includes plan-testing" '[ "$(calls)" = "omp brainstorm 0;omp plan 0;omp plan-testing 0;omp revise 0;omp execute 0;omp verify 0;omp verify 0;omp qodo 0;omp receive-review 0;" ]'
ck "models: plan uses opus, execute uses glm, others use default" 'grep -qx "omp plan 0 anthropic-enmaas/claude-opus-5" "$STUB_LOG" && grep -qx "omp execute 0 enmaas-glm-5-3/rits/zai-org/glm-5-3" "$STUB_LOG" && [ "$(grep -c " $default_model$" "$STUB_LOG")" -eq 7 ]'
ck "git: base recorded, branch checked out, nothing committed" '[ "$(js .base_commit)" = "$base" ] && [ "$(git -C "$R" branch --show-current)" = ralph/feat ] && [ "$(git -C "$R" rev-parse HEAD)" = "$base" ]'
ck "artifacts: spec-reviewed, plan, plan-testing, revised, review" '[ -f "$S/spec-reviewed.md" ] && [ -f "$S/plan.md" ] && [ -f "$S/plan-testing.md" ] && [ -f "$S/plan-revised.md" ] && [ -f "$S/iter-0/review.md" ]'
ck "state: plan-testing complete" '[ "$(js ".phases[\"plan-testing\"].status")" = complete ]'
ck "rendered: all prompts substituted" '! grep -q "{{" "$S"/rendered/*.md'
ck "lock released" '[ ! -e "$S/.lock" ]'
ck "summary lists needs-discussion" 'grep -q "scope: (is X in scope?)" <<<"$out" && grep -q "Branch:      ralph/feat" <<<"$out"'
ck "progress: model, tool, and turn lines" 'grep -q "● stub/$default_model" <<<"$out" && grep -q "→ write /stub/brainstorm" <<<"$out" && grep -q "✓ turn: 10 in / 5 out tokens" <<<"$out"'
ck "verify: test-only config generated from test_cmd" 'jq -e ".bash.patterns[0].match == \"go test\" and .bash.patterns[1].match == \"go test *\" and .bash.patterns[2].approval == \"deny\"" "$S/omp/test-only.yml" >/dev/null'
ck "qodo: preflight artifact written" 'jq -e ".supported == true and .repository == \"example/repo\" and .base_commit == \"$base\"" "$S/iter-0/qodo-preflight.json" >/dev/null'
ck "execute: early stop allowed, change applied, no extra marker" '[ -f "$R/change-0.txt" ] && [ "$(grep -c "ralph:done" "$S/plan-revised.md")" -eq 1 ]'
ck "original spec untouched" '[ "$(sed -n 3p "$SPEC")" = "repo: ../repo" ]'
: > "$STUB_LOG"; ralph_run
ck "rerun of complete prints summary, no agent calls" '[ $rc -eq 0 ] && grep -q "Ralph.s Loop: complete" <<<"$out" && [ ! -s "$STUB_LOG" ]'

# --- model overrides -------------------------------------------------------
fresh; : > "$STUB_LOG"
RALPH_MODEL_DEFAULT="x/default" RALPH_MODEL_PLAN="x/plan" RALPH_MODEL_EXECUTE="x/exec" ralph_run
ck "models: environment overrides apply" 'grep -qx "omp plan 0 x/plan" "$STUB_LOG" && grep -qx "omp execute 0 x/exec" "$STUB_LOG" && [ "$(grep -c " x/default$" "$STUB_LOG")" -eq 7 ]'

# --- qodo preflight --------------------------------------------------------
fresh; STUB_QODO_UNSUPPORTED=1 ralph_run
ck "qodo: unsupported repo skips the phase and continues" '[ $rc -eq 0 ] && grep -q "Qodo review skipped" <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG" && [ "$(js ".phases.qodo.status")" = skipped ] && [ "$(js .run_status)" = complete ]'
ck "qodo: skip records preflight and review note" 'jq -e ".supported == false and .repository == \"example/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null && grep -q "Phase 7: Qodo review skipped" "$S/iter-0/review.md"'
fresh; STUB_QODO_AUTH_FAIL=1 ralph_run
ck "qodo: unauthenticated fails before the review session" '[ $rc -eq 1 ] && grep -q "not authenticated. Run .qodo login." <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG"'
fresh; git -C "$R" update-ref -d refs/remotes/origin/main; ralph_run
ck "qodo: unpushed base fails before the review session" '[ $rc -eq 1 ] && grep -q "not on any remote-tracking branch" <<<"$out" && ! grep -q "omp qodo" "$STUB_LOG"'
fresh; git -C "$R" remote set-url origin "git@github.com:owner/repo.git"; : > "$STUB_LOG"; ralph_run
ck "qodo: scp-style origin parsed" 'jq -e ".repository == \"owner/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null'
fresh; git -C "$R" remote set-url origin "ssh://git@gitlab.com/group/sub/repo.git"; : > "$STUB_LOG"; ralph_run
ck "qodo: ssh URL with subgroup parsed" 'jq -e ".repository == \"group/sub/repo\"" "$S/iter-0/qodo-preflight.json" >/dev/null'

# --- loop ------------------------------------------------------------------
fresh; STUB_STOP_AT=1 ralph_run
ck "CONTINUE then STOP: iteration 1, complete" '[ $rc -eq 0 ] && [ "$(js .iteration)" = 1 ] && [ "$(js .run_status)" = complete ]'
ck "fix plan used as next execution plan" 'grep -q "^omp execute 1 " "$STUB_LOG" && grep -q "^omp fix-plan 0 " "$STUB_LOG"'
fresh; STUB_STOP_AT=99 ralph_run
ck "iteration limit: 10 executes, halted, exit 1" '[ $rc -eq 1 ] && [ "$(grep -c "^omp execute" "$STUB_LOG")" -eq 10 ] && [ "$(js .run_status)" = halted ] && [ "$(js .iteration)" = 9 ]'

# --- failure and resume ----------------------------------------------------
fresh; STUB_FAIL_PHASE=execute ralph_run; : > "$STUB_LOG"; ralph_run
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

# --- slash command ---------------------------------------------------------
ck "command: /ralph installed and uses no bash deadline" 'grep -q "timeout: 0" "$OMPDIR/commands/ralph.md" && grep -q "^description:" "$OMPDIR/commands/ralph.md"'

# --- install guards --------------------------------------------------------
mkdir -p "$T/noomp"
for b in bash dirname readlink just jq git qodo; do ln -sf "$(PATH="$T/stubs:$SYSPATH" command -v "$b")" "$T/noomp/$b"; done
out=$(PATH="$T/noomp" "$CLONE/install.sh" --prefix "$T/p2" --omp-agent-dir "$T/oa2" 2>&1); rc=$?
ck "install: missing omp reported, nothing installed" '[ $rc -eq 1 ] && grep -q "MISSING: omp" <<<"$out" && [ ! -e "$T/p2/bin/ralph" ]'
mkdir -p "$T/p3/bin"; echo foreign > "$T/p3/bin/ralph"
out=$("$CLONE/install.sh" --prefix "$T/p3" --omp-agent-dir "$T/oa3" 2>&1); rc=$?
ck "install: refuses to overwrite foreign ralph" '[ $rc -eq 1 ] && [ "$(cat "$T/p3/bin/ralph")" = foreign ]'
out=$("$CLONE/install.sh" --prefix "$PREFIX" --omp-agent-dir "$OMPDIR" --uninstall 2>&1); rc=$?
ck "uninstall: removes every own symlink" '[ $rc -eq 0 ] && [ ! -e "$PREFIX/bin/ralph" ] && [ ! -e "$OMPDIR/commands/ralph.md" ] && [ ! -e "$OMPDIR/extensions/phase1-max-thinking.js" ]'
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

echo "=== $pass passed, $fail failed"
[ "$fail" -eq 0 ]
