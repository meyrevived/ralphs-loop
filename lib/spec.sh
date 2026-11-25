#!/usr/bin/env bash
# Spec frontmatter parsing and target-repo resolution. Sourced; functions return 1 after printing one error line.

ralph_err() {
    echo "ERROR: $*" >&2
}

# Prints the value of <key> from the spec's YAML frontmatter, or nothing if the key is absent
ralph_spec_value() {
    local spec="$1" key="$2" line first=1 closed=0 value="" found=0
    while IFS= read -r line || [ -n "$line" ]; do
        if [ "$first" -eq 1 ]; then
            first=0
            if [ "$line" != "---" ]; then
                ralph_err "Spec $spec has no frontmatter: first line must be '---'."
                return 1
            fi
            continue
        fi
        if [ "$line" = "---" ]; then
            closed=1
            break
        fi
        if [ "$found" -eq 0 ] && [[ "$line" == "$key:"* ]]; then
            value="${line#"$key:"}"
            found=1
        fi
    done < "$spec"
    if [ "$first" -eq 1 ]; then
        ralph_err "Spec $spec has no frontmatter: file is empty."
        return 1
    fi
    if [ "$closed" -eq 0 ]; then
        ralph_err "Spec $spec has no closing '---' for its frontmatter."
        return 1
    fi
    # Trim whitespace, then strip one pair of matching surrounding quotes
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    if [ "${#value}" -ge 2 ]; then
        case "$value" in
            \"*\"|\'*\') value="${value:1:${#value}-2}" ;;
        esac
    fi
    printf '%s\n' "$value"
}

# Sets RALPH_REPO_DIR, RALPH_SPEC_NAME, RALPH_WORK_DIR, RALPH_SPEC_DIR, RALPH_TEST_CMD for an absolute spec path
ralph_resolve_spec() {
    local spec="$1" value repo top test_cmd
    value=$(ralph_spec_value "$spec" repo) || return 1
    if [ -z "$value" ]; then
        ralph_err "Spec $spec has no 'repo:' key in its frontmatter. Add 'repo: <path to target repo>'."
        return 1
    fi
    # test_cmd becomes an omp bash.patterns rule ("<test_cmd> *"): parentheses and wildcards would corrupt it
    test_cmd=$(ralph_spec_value "$spec" test_cmd) || return 1
    # No default: a language guess would lock verify sessions out of the repo's real test runner
    if [ -z "$test_cmd" ]; then
        ralph_err "Spec $spec has no 'test_cmd:' key in its frontmatter. Add the prefix of the repo's test command, e.g. 'test_cmd: go test' or 'test_cmd: python3 -m unittest'."
        return 1
    fi
    if [[ "$test_cmd" == *[\(\)\*]* ]]; then
        ralph_err "Spec $spec has an invalid 'test_cmd:' value: $test_cmd. Parentheses and '*' are not allowed."
        return 1
    fi
    if [[ "$value" != /* ]]; then
        value="$(dirname "$spec")/$value"
    fi
    repo=$(realpath -m -- "$value")
    if [ ! -d "$repo" ]; then
        ralph_err "Repo path does not exist: $repo (from 'repo:' in $spec)."
        return 1
    fi
    top=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null || true)
    if [ "$top" != "$repo" ]; then
        ralph_err "Repo path is not a git repository top level: $repo. Point 'repo:' at the repo root."
        return 1
    fi
    RALPH_SPEC_NAME=$(basename -- "$spec")
    RALPH_SPEC_NAME="${RALPH_SPEC_NAME%.md}"
    if ! git check-ref-format --branch "ralph/$RALPH_SPEC_NAME" >/dev/null 2>&1; then
        ralph_err "Spec name '$RALPH_SPEC_NAME' (from the spec file name) is not valid in a git branch name. Rename the spec file."
        return 1
    fi
    RALPH_REPO_DIR="$repo"
    RALPH_TEST_CMD="$test_cmd"
    RALPH_WORK_DIR="$(dirname "$repo")/$(basename "$repo")-ralph-work"
    RALPH_SPEC_DIR="$RALPH_WORK_DIR/$RALPH_SPEC_NAME"
}
