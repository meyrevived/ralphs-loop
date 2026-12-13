#!/usr/bin/env bash
# Full review (phase 7) helpers. Sourced by the fullreview recipe after lib/agent.sh.
# Requires RALPH_STATE_FILE. The shell, not the model, owns file naming and the completeness check.

# Prints the directory holding the vendored personas and slots.sh.
ralph_fullreview_root() {
    printf '%s\n' "${RALPH_INSTALL_DIR:-$(dirname "$RALPH_LIB_DIR")}/fullreview"
}

# Review file names are "<skill>__<repo>__<spec>__r<N>.md", and "__" separates the fields.
# Maps any other character to "-" so a repo or spec name can never break the scheme.
ralph_fullreview_token() {
    printf '%s' "$1" | tr -c 'A-Za-z0-9.-' '-' | sed 's/^[^A-Za-z0-9]*//'
}

# ralph_fullreview_allocate <slots file>
# Writes "<skill><TAB><path>" for every persona, with the next round number for this
# (skill, repo, spec). Rounds count across iterations: iteration 0 is r1, iteration 1 is r2,
# and a rerun after a failure takes the next number.
ralph_fullreview_allocate() {
    local slots="$1" repo spec
    repo=$(ralph_fullreview_token "$(basename "$(ralph_get repo_dir)")")
    spec=$(ralph_fullreview_token "$(basename "$(ralph_get spec_path)" .md)")
    mkdir -p "$(dirname "$slots")"
    FULLREVIEW_TMP="$(ralph_path fullreview_dir)" bash "$(ralph_fullreview_root)/slots.sh" "$repo" "$spec" > "$slots"
}

# ralph_fullreview_drop_section <review>
# Removes a previous attempt's "## Phase 7: Full Review" section, through the next "## " heading,
# so a rerun never leaves two competing sets of findings for phase 9 to validate.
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
# A persona is complete when its review file is non-empty and has a Verdict and a Coverage section.
# Incomplete personas are recorded in the review and the phase carries on; when none completed,
# the phase fails. A review that is silent about a persona is never a clean review.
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
