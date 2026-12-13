#!/usr/bin/env bash
# Agent launch, bash-policy overlay, and Qodo preflight helpers. Sourced by phase recipes in
# justfile (transitively loads render.sh, state.sh, and models.sh).
#
# Key environment variables:
#   RALPH_STATE_FILE      (required) path to the spec's state.json
#   RALPH_INSTALL_DIR     install root for bin/qodo-capture (defaults to parent of lib/)
#   RALPH_PHASE_TIMEOUT   default wall-clock limit for ralph_omp (default: 60m)
#   RALPH_EXECUTE_TIMEOUT execute-phase wall-clock limit, passed by caller (default: 4h)
#   RALPH_MAX_COST_USD    optional per-session --max-cost cap passed to omp
#   RALPH_THINKING        optional --thinking level passed to omp (e.g. auto, max)
#   RALPH_INTERACTIVE     phase-1 mode: 1|yes|true, 0|no|false, or auto (default: TTY check)
# Exports RALPH_PHASE_NAME and RALPH_PHASE_OUTPUT to omp (consumed by extensions and test stubs).

RALPH_LIB_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$RALPH_LIB_DIR/render.sh"
source "$RALPH_LIB_DIR/models.sh"

# ralph_agent_failed <exit code> <wall-clock limit>
# Translates a non-zero timeout/omp exit status (124|137 timeout, 3 cost cap, * other)
# into a diagnostic message on stderr and returns 1.
ralph_agent_failed() {
    local rc="$1" limit="$2"
    case "$rc" in
        124|137)
            echo "ERROR: Phase $(ralph_get current_phase): omp timed out after $limit. Raise RALPH_PHASE_TIMEOUT (execute: RALPH_EXECUTE_TIMEOUT) to allow longer sessions." >&2 ;;
        3)
            echo "ERROR: Phase $(ralph_get current_phase): omp stopped at RALPH_MAX_COST_USD=${RALPH_MAX_COST_USD:-unset}. Raise the cap and rerun." >&2 ;;
        *)
            echo "ERROR: Phase $(ralph_get current_phase): omp exited with status $rc" >&2 ;;
    esac
    return 1
}

# ralph_wants_interactive
# Returns 0 when phase 1 (brainstorm) should run interactively, 1 for headless.
# RALPH_INTERACTIVE=1|yes|true forces interactive, 0|no|false forces headless; any other
# value (default: auto) enables interactive mode only when stdin and stdout are terminals.
ralph_wants_interactive() {
    case "${RALPH_INTERACTIVE:-auto}" in
        1|yes|true) return 0 ;;
        0|no|false) return 1 ;;
        *) [ -t 0 ] && [ -t 1 ] ;;
    esac
}

# ralph_omp <rendered prompt> <output file> <model> <tools> [config overlay] [wall-clock limit] [require marker]
# Runs one headless omp session in the target repo, streaming condensed progress via omp-progress.jq.
# Requires `set -o pipefail` in the caller so `rc` captures timeout/omp failures across the jq pipe.
# With require_marker=1 (default), appends a unique completion-marker instruction to <rendered prompt>
# and fails unless <output file> ends up containing that marker (catching sessions that narrate
# their next step and exit without executing it). require_marker=0 is for phase 5 (execute), which
# may stop early and report; phase 6 (verify) catches unfinished tasks.
ralph_omp() {
    local rendered="$1" out="$2" model="$3" tools="$4" config="${5:-}" \
        limit="${6:-${RALPH_PHASE_TIMEOUT:-60m}}" require_marker="${7:-1}" token marker rc=0 args=()
    token=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
    marker="<!-- ralph:done $token -->"
    if [ "$require_marker" = 1 ]; then
        # Appended to the kept rendered file so it shows exactly what the agent received
        printf '\n## Completion marker\n\nAs your very last action, after every other step is finished, append this exact line to `%s`:\n\n%s\n\nDo not write it earlier. Without it, Ralph treats this phase as unfinished.\n' \
            "$out" "$marker" >> "$rendered"
    fi
    if [ -n "$config" ]; then
        args+=(--config "$config")
    fi
    if [ -n "${RALPH_MAX_COST_USD:-}" ]; then
        args+=(--max-cost "$RALPH_MAX_COST_USD")
    fi
    # RALPH_THINKING sets the session level: `max` pins the model's top effort, while `auto` lets a
    # standalone ultrathink in the phase prompt resolve to it. When unset, --thinking is omitted and
    # omp's own configured level applies.
    if [ -n "${RALPH_THINKING:-}" ]; then
        args+=(--thinking "$RALPH_THINKING")
    fi
    args+=(--max-time "$limit")
    echo "--- omp model $model, limit $limit"
    # --approval-mode yolo is required: print mode has no approval UI. Yes, the flag looks like
    # sheer chutzpah, but the per-phase --tools list and omp/*.yml bash overlays lock the session
    # down like my nephew Doron from Israel — fast on its feet and completely unbothered by drama.
    # timeout --foreground -k 30s backs up omp's --max-time with a hard SIGTERM -> SIGKILL ceiling
    # while keeping omp in the terminal's process group so Ctrl-C reaches it.
    # RALPH_PHASE_NAME and RALPH_PHASE_OUTPUT identify the active phase to hooks and test stubs.
    RALPH_PHASE_NAME="$(ralph_get current_phase)" RALPH_PHASE_OUTPUT="$out" \
    timeout --foreground -k 30s "$limit" \
        omp -p --mode json --print-thoughts --no-session --no-lsp \
            --cwd "$(ralph_get repo_dir)" \
            --add-dir "$(ralph_get work_dir)" \
            --add-dir "$(ralph_get spec_dir)" \
            --add-dir "$(dirname "$(ralph_get spec_path)")" \
            --model "$model" \
            --tools "$tools" \
            --approval-mode yolo \
            "${args[@]}" \
            < "$rendered" \
        | jq -nRr --unbuffered -f "$RALPH_LIB_DIR/omp-progress.jq" || rc=$?
    if [ "$rc" -ne 0 ]; then
        ralph_agent_failed "$rc" "$limit"
        return 1
    fi
    ralph_require_output "$out" || return 1
    if [ "$require_marker" = 1 ] && ! grep -qF "$marker" "$out"; then
        echo "ERROR: Phase $(ralph_get current_phase) ended unfinished: $out has no completion marker ($marker). Rerun to retry the phase." >&2
        return 1
    fi
}

# ralph_write_test_config <file> <test_cmd>
# Writes an omp config overlay (JSON, which is valid YAML) used by phases 6 (verify) and 9
# (receive-review): allows only exact <test_cmd> or `<test_cmd> *` in bash and denies everything else.
ralph_write_test_config() {
    local file="$1" cmd="$2"
    mkdir -p "$(dirname "$file")"
    jq -n --arg cmd "$cmd" '{bash:{patterns:[
        {match:$cmd, approval:"allow"},
        {match:($cmd + " *"), approval:"allow"},
        {match:"*", approval:"deny"}
    ]}}' > "$file"
}

# ralph_write_qodo_config <file>
# Writes the phase 8 (qodo) omp config overlay: allows only bin/qodo-capture, qodo, git, jq, and
# sleep in bash, denying all other commands. Disables bash auto-backgrounding so the synchronous
# review stays in the foreground and cannot be abandoned when a headless session ends its turn.
# Sets outputMaxColumns: 0 and artifactSpillThreshold: 1000 so Qodo JSON reads stay untruncated.
ralph_write_qodo_config() {
    local file="$1" capture
    capture="${RALPH_INSTALL_DIR:-$(dirname "$RALPH_LIB_DIR")}/bin/qodo-capture"
    mkdir -p "$(dirname "$file")"
    jq -n --arg capture "$capture" '{bash:{autoBackground:{enabled:false},patterns:[
        {match:($capture + " *"), approval:"allow"},
        {match:"qodo *", approval:"allow"},
        {match:"git *", approval:"allow"},
        {match:"jq *", approval:"allow"},
        {match:"sleep *", approval:"allow"},
        {match:"*", approval:"deny"}
    ]}, tools:{outputMaxColumns:0, artifactSpillThreshold:1000}}' > "$file"
}

# ralph_write_fullreview_config <file> <test_cmd>
# Writes the phase 7 (fullreview) omp config overlay: allows only read-only git subcommands
# (both `git <sub>` and `git -C <dir> <sub>`), jq, and the spec's test command; denies all else.
# Subagents inherit this policy, so no persona can switch branches, stash, reset, or restore the
# executor's uncommitted work, which is the only copy of it.
ralph_write_fullreview_config() {
    local file="$1" cmd="$2" sub
    local -a rules=() read_only=(diff log show status ls-files blame rev-parse merge-base)
    mkdir -p "$(dirname "$file")"
    for sub in "${read_only[@]}"; do
        rules+=("git $sub" "git $sub *" "git -C * $sub" "git -C * $sub *")
    done
    printf '%s\n' "${rules[@]}" | jq -Rn --arg cmd "$cmd" '{bash:{patterns:(
        [inputs | {match:., approval:"allow"}]
        + [{match:"jq *", approval:"allow"},
           {match:$cmd, approval:"allow"},
           {match:($cmd + " *"), approval:"allow"},
           {match:"*", approval:"deny"}])}}' > "$file"
}

# ralph_qodo_repo_locator <repo dir>
# Prints the provider repository path (owner/repo or group/subgroup/repo) parsed from git remote
# `origin` (supports scheme URLs with optional user@ and SCP-style host:path URLs; strips trailing
# `/` and `.git`). Returns 1 with an error on stderr if `origin` is absent or unparseable.
ralph_qodo_repo_locator() {
    local repo="$1" url rest path
    url=$(git -C "$repo" remote get-url origin 2>/dev/null) || {
        echo "ERROR: Qodo needs an 'origin' remote to identify the repository; none is configured in $repo." >&2
        return 1
    }
    url="${url%/}"
    url="${url%.git}"
    case "$url" in
        *://*)
            rest="${url#*://}"
            rest="${rest#*@}"
            path="${rest#*/}"
            ;;
        *:*)
            path="${url#*:}"
            ;;
        *)
            echo "ERROR: cannot derive a repository path from origin URL '$url'." >&2
            return 1
            ;;
    esac
    path="${path#/}"
    path="${path%/}"
    if [ -z "$path" ] || [[ "$path" != */* ]]; then
        echo "ERROR: cannot derive a provider repository path from origin URL '$url' (got '$path')." >&2
        return 1
    fi
    printf '%s\n' "$path"
}

# ralph_qodo_preflight <repo dir> <base commit> <output json>
# Verifies Qodo CLI availability, auth, repository access, and that <base commit> is present on a
# remote-tracking branch. Writes <output json> on exit 0 (supported: true) and exit 2 (supported:
# false, causing phase 8 to skip); leaves <output json> unwritten and exits 1 on any other error.
ralph_qodo_preflight() {
    local repo="$1" base="$2" out="$3" locator auth repos account
    if ! command -v qodo >/dev/null 2>&1; then
        echo "ERROR: qodo is not on PATH. Install the Qodo CLI and run 'qodo login'." >&2
        return 1
    fi
    if ! auth=$(qodo read whoami --json 2>/dev/null); then
        echo "ERROR: Qodo is not authenticated. Run 'qodo login', then rerun." >&2
        return 1
    fi
    account=$(jq -r '.email // ""' <<<"$auth" 2>/dev/null)
    locator=$(ralph_qodo_repo_locator "$repo") || return 1
    if ! repos=$(qodo codebase search-repos --query "$locator" --json 2>/dev/null); then
        echo "ERROR: Qodo repository lookup failed for '$locator'. Check 'qodo status' and connectivity." >&2
        return 1
    fi
    if ! jq -e --arg r "$locator" 'any(.repos[]?; ((.full_name // "") | ascii_downcase) == ($r | ascii_downcase))' \
        >/dev/null 2>&1 <<<"$repos"; then
        mkdir -p "$(dirname "$out")"
        jq -n --arg locator "$locator" --arg account "$account" \
            '{supported:false, reason:"repository not exposed to this Qodo account", repository:$locator, account:$account}' > "$out"
        echo "SKIP: Qodo does not expose repository '$locator' to this account; skipping the Qodo review." >&2
        return 2
    fi
    if ! git -C "$repo" branch -r --contains "$base" 2>/dev/null | grep -q .; then
        echo "ERROR: base commit $base is not on any remote-tracking branch. Qodo clones the base from the remote," >&2
        echo "       so push the base commit (or fetch the remote) before running the qodo phase." >&2
        return 1
    fi
    mkdir -p "$(dirname "$out")"
    jq -n --arg locator "$locator" --arg base "$base" --arg account "$account" \
        '{supported:true, repository:$locator, base_commit:$base, account:$account}' > "$out"
    echo "Qodo preflight: $locator is accessible; base $base is on a remote-tracking branch."
}
