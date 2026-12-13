#!/usr/bin/env bash
# Headless omp launchers: live progress, wall-clock limit, completion marker. Sourced by phase recipes.
# Requires RALPH_STATE_FILE.

RALPH_LIB_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
source "$RALPH_LIB_DIR/render.sh"
source "$RALPH_LIB_DIR/models.sh"

# Prints why a timeout-wrapped agent exited non-zero and returns 1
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

# ralph_wants_interactive: brainstorm runs with a human when a terminal is attached.
# RALPH_INTERACTIVE=1 forces the interactive path, =0 forces headless (CI, tests, agents).
ralph_wants_interactive() {
    case "${RALPH_INTERACTIVE:-auto}" in
        1|yes|true) return 0 ;;
        0|no|false) return 1 ;;
        *) [ -t 0 ] && [ -t 1 ] ;;
    esac
}

# ralph_omp <rendered prompt> <output file> <model> <tools> [config overlay] [wall-clock limit] [require marker]
# Runs one headless omp session from the target repo. With require_marker=1 (default), fails unless
# <output file> ends up holding this session's completion marker: a session that narrates its next
# step and exits without doing it never writes it. require_marker=0 is for the executor, which may
# stop early and report; verify catches unfinished tasks.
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
    # standalone ultrathink in the phase prompt resolve to it. With neither, a pinned level wins.
    if [ -n "${RALPH_THINKING:-}" ]; then
        args+=(--thinking "$RALPH_THINKING")
    fi
    args+=(--max-time "$limit")
    echo "--- omp model $model, limit $limit"
    # --approval-mode yolo is required: print mode has no approval UI. Restrictive tools/config overlays
    # are what bound the session, not interactive confirmations.
    # timeout --foreground keeps omp in the terminal's process group so Ctrl-C reaches it.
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
# Restricts bash to the spec's test command. JSON is valid YAML, so no quoting rules to get wrong.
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
# Qodo review needs git plumbing, qodo itself, and the capture wrapper; everything else stays blocked.
# Auto-backgrounding is disabled so the synchronous review stays in the foreground and
# cannot be abandoned when a headless session ends its turn.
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
# The full review is read-only: git history and diff commands, jq, and the spec's test command.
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
# Prints the provider repository path (owner/repo or group/subgroup/repo) from origin.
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
# Exit 0 when Qodo can review this repository; 2 when the account does not expose it (the phase
# skips); 1 for every other failure (missing CLI, auth, lookup error, base not pushed).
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
