#!/usr/bin/env bash
# Allocate this round's review file for every persona.
#
#   FULLREVIEW_TMP=<dir> slots.sh <repo> <spec>
#
# Prints one "<skill><TAB><absolute path>" line per personas/*.md. The path is
#   <dir>/<skill>__<repo>__<spec>__r<N>.md
# where N is 1 + the highest round already in <dir> for that exact
# (skill, repo, spec). Nothing is created except <dir>.
#
# Copied from the standalone fullreview tool and adapted: the output directory
# is required (ralph passes the spec's work dir), and the spec name takes the
# place of the session id.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: FULLREVIEW_TMP=<dir> slots.sh <repo> <spec>" >&2
  exit 2
fi
repo=$1
spec=$2
out=${FULLREVIEW_TMP:?slots.sh: FULLREVIEW_TMP must name the review directory}

# "__" separates the name fields, so neither field may contain it.
name_re='^[A-Za-z0-9][A-Za-z0-9.-]*(_[A-Za-z0-9.-]+)*$'
for field in repo spec; do
  if [[ ! ${!field} =~ $name_re ]]; then
    echo "slots.sh: $field '${!field}' must be [A-Za-z0-9._-], start alphanumeric, and not contain '__'" >&2
    exit 2
  fi
done

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mkdir -p "$out"
out=$(cd "$out" && pwd)

shopt -s nullglob
for persona in "$here"/personas/*.md; do
  skill=$(basename "$persona" .md)
  max=0
  for existing in "$out/${skill}__${repo}__${spec}__r"*.md; do
    n=${existing##*__r}
    n=${n%.md}
    if [[ $n =~ ^[0-9]+$ ]] && ((10#$n > max)); then
      max=$((10#$n))
    fi
  done
  printf '%s\t%s\n' "$skill" "$out/${skill}__${repo}__${spec}__r$((max + 1)).md"
done
