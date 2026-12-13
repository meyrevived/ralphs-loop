#!/usr/bin/env bash
# Allocate this round's review file path for every vendored phase-7 persona.
#
# Usage:
#   FULLREVIEW_TMP=<dir> slots.sh <repo> <spec>
#
# Inputs / env:
#   FULLREVIEW_TMP  (required) directory holding persona review files; ralph passes
#                   <spec_dir>/fullreview (from lib/state.sh:ralph_path fullreview_dir)
#   <repo>, <spec>  sanitized filename tokens (see name_re below)
#   personas/*.md   adjacent persona definitions discovered at runtime
#
# Output:
#   One "<skill><TAB><absolute path>" line per personas/*.md, where <path> is:
#     <dir>/<skill>__<repo>__<spec>__r<N>.md
#   N is 1 + the highest existing round in <dir> for that exact (skill, repo, spec).
#   Nothing is created except <dir>.
#
# Exit codes:
#   0  success
#   2  invalid argument count or disallowed characters in <repo>/<spec>
#   non-zero (parameter expansion error) if FULLREVIEW_TMP is unset or empty
#
# Wiring: invoked by lib/fullreview.sh:ralph_fullreview_allocate (never by the model). Its TSV
# output is rendered as {{FULLREVIEW_SLOTS}} in templates/7-fullreview.md (all personas inherit
# the phase-7 session model, ignoring upstream persona frontmatter) and verified by
# ralph_fullreview_conclude. Adapted from the standalone fullreview tool: FULLREVIEW_TMP is
# required and <spec> replaces the standalone session id.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: FULLREVIEW_TMP=<dir> slots.sh <repo> <spec>" >&2
  exit 2
fi
repo=$1
spec=$2
out=${FULLREVIEW_TMP:?slots.sh: FULLREVIEW_TMP must name the review directory}

# "__" separates filename fields, so neither field may contain "__", start non-alphanumeric,
# or end with "_" (which would merge into the following "__" delimiter).
name_re='^[A-Za-z0-9][A-Za-z0-9.-]*(_[A-Za-z0-9.-]+)*$'
for field in repo spec; do
  if [[ ! ${!field} =~ $name_re ]]; then
    echo "slots.sh: $field '${!field}' must be [A-Za-z0-9._-], start alphanumeric, and not contain '__'" >&2
    exit 2
  fi
done

# Resolve adjacent personas/ and canonicalize <dir> so emitted paths are always absolute.
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$out"
out=$(cd "$out" && pwd)

# nullglob avoids literal "*.md" iterations when personas/ or prior rounds are empty.
shopt -s nullglob
for persona in "$here"/personas/*.md; do
  skill=$(basename "$persona" .md)
  max=0
  for existing in "$out/${skill}__${repo}__${spec}__r"*.md; do
    n=${existing##*__r}
    n=${n%.md}
    # Force base-10 (10#) so zero-padded round numbers (e.g. r08) are not parsed as octal.
    if [[ $n =~ ^[0-9]+$ ]] && ((10#$n > max)); then
      max=$((10#$n))
    fi
  done
  printf '%s\t%s\n' "$skill" "$out/${skill}__${repo}__${spec}__r$((max + 1)).md"
done
