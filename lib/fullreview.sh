#!/usr/bin/env bash
# Full review (phase 7) helpers. Sourced by the fullreview recipe in justfile after lib/agent.sh
# (relies on RALPH_LIB_DIR, ralph_get, and ralph_path from lib/agent.sh -> lib/render.sh -> state.sh).
#
# Ownership and wiring:
#   - The shell, not the model, owns review file allocation (via fullreview/slots.sh) and
#     post-run completeness checks (ralph_fullreview_conclude).
#   - Personas live in fullreview/personas/*.md; their upstream frontmatter (model/tools) is
#     ignored at runtime because templates/7-fullreview.md spawns all subagents on the phase-7
#     session model (ralph_model fullreview) under the read-only fullreview config overlay.
#
# Key environment variables:
#   RALPH_STATE_FILE    (required) path to the spec's state.json
#   RALPH_INSTALL_DIR   install root locating fullreview/ (defaults to parent of RALPH_LIB_DIR)

# Prints the directory holding the vendored personas and slots.sh.
ralph_fullreview_root() {
    printf '%s\n' "${RALPH_INSTALL_DIR:-$(dirname "$RALPH_LIB_DIR")}/fullreview"
}

# ralph_fullreview_token <raw name>
# Sanitizes a repo or spec name for fullreview/slots.sh's "<skill>__<repo>__<spec>__r<N>.md"
# scheme: maps every character outside [A-Za-z0-9.-] (including `_` and spaces) to `-` and strips
# leading non-alphanumerics so the result satisfies slots.sh's name_re (alphanumeric start, no `__`).
ralph_fullreview_token() {
    printf '%s' "$1" | tr -c 'A-Za-z0-9.-' '-' | sed 's/^[^A-Za-z0-9]*//'
}

# ralph_fullreview_allocate <slots file>
# Invokes fullreview/slots.sh against <spec_dir>/fullreview and writes "<skill><TAB><path>" for
# every vendored persona to <slots file>. Rounds are computed per (skill, repo, spec) from files
# already on disk: normal iterations advance r1 -> r2 -> ..., and a rerun after a partial failure
# advances only personas that wrote a file while uncreated personas reuse their round number.
ralph_fullreview_allocate() {
    local slots="$1" repo spec
    repo=$(ralph_fullreview_token "$(basename "$(ralph_get repo_dir)")")
    spec=$(ralph_fullreview_token "$(basename "$(ralph_get spec_path)" .md)")
    mkdir -p "$(dirname "$slots")"
    FULLREVIEW_TMP="$(ralph_path fullreview_dir)" bash "$(ralph_fullreview_root)/slots.sh" "$repo" "$spec" > "$slots"
}

# ralph_fullreview_drop_section <review>
# Atomically removes any previous attempt's "## Phase 7: Full Review" section (up to the next
# "## " heading or EOF) via mktemp + mv so a phase-7 rerun never leaves competing findings for
# phase 9 (receive-review) to validate. No-op if <review> does not exist.
ralph_fullreview_drop_section() {
    local review="$1" tmp
    [ -f "$review" ] || return 0
    tmp=$(mktemp "$review.XXXXXX")
    awk '
        /^## Phase 7: Full Review/ { skip = 1; next }
        /^## / { skip = 0 }
        !skip { print }
    ' "$review" > "$tmp" && mv "$tmp" "$review"
}

# ralph_fullreview_conclude <slots file> <review>
# Validates every allocated persona file (exists, non-empty, contains "## Verdict" and "## Coverage")
# and checks that <review> contains "## Phase 7: Full Review". Returns 1 if zero personas produced
# a usable review (recording all gaps in <review>) or if the Phase 7 section is missing. Otherwise
# appends any incomplete personas under "### Incomplete personas", warns on stderr, and returns 0.
# A review that is silent about a persona is never a clean review.
ralph_fullreview_conclude() {
    local slots="$1" review="$2" skill path reason total=0 usable=0 gaps="" has_section=0
    while IFS=$'\t' read -r skill path; do
        total=$((total + 1))
        if [ ! -e "$path" ]; then
            reason="no review file written"
        elif [ ! -s "$path" ]; then
            reason="review file is empty"
        elif ! grep -q '^## Verdict' "$path"; then
            reason="review file has no '## Verdict' section"
        elif ! grep -q '^## Coverage' "$path"; then
            reason="review file has no '## Coverage' section"
        else
            usable=$((usable + 1))
            continue
        fi
        gaps+="- \`$skill\`: $reason (\`$path\`)"$'\n'
    done < "$slots"
    grep -q '^## Phase 7: Full Review' "$review" 2>/dev/null && has_section=1

    # A crashed reviewer that wrote gornisht is not an enthusiastic LGTM. Even Uncle Motl knows
    # silence at a code review means someone fell asleep, not that the diff is spotless.
    if [ "$usable" -eq 0 ]; then
        [ "$has_section" -eq 1 ] || printf '\n## Phase 7: Full Review\n\nNo persona produced a usable review.\n' >> "$review"
        printf '\n### Incomplete personas\n\n%s\nThese personas wrote no usable review. Their silence is not a clean review.\n' "$gaps" >> "$review"
        echo "ERROR: Full review: none of the $total personas produced a usable review. Rerun to retry the phase." >&2
        return 1
    fi
    if [ "$has_section" -eq 0 ]; then
        echo "ERROR: Full review: $review has no '## Phase 7: Full Review' section. Rerun to retry the phase." >&2
        return 1
    fi
    if [ -n "$gaps" ]; then
        printf '\n### Incomplete personas\n\n%s\nThese personas wrote no usable review. Their silence is not a clean review.\n' "$gaps" >> "$review"
        echo "WARNING: Full review: $usable/$total personas completed; the rest are recorded in $review." >&2
    fi
    echo "Full review: $usable/$total personas completed."
}
