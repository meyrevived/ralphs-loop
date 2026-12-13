#!/usr/bin/env bash
# Install or remove Ralph's Loop symlinks pointing into this clone.
#
# Usage: install.sh [--prefix DIR] [--omp-agent-dir DIR] [--standards-dir DIR] [--uninstall]
#
# Managed symlinks:
#   <prefix>/bin/ralph                               -> bin/ralph
#   <prefix>/bin/ralph-watch                         -> bin/ralph-watch
#   <omp-agent-dir>/commands/ralph.md                -> commands/ralph.md
#   <omp-agent-dir>/extensions/phase1-max-thinking.js -> extensions/phase1-max-thinking.js
#   <omp-agent-dir>/skills/<skill>                   -> skills/<skill> (9 bundled skills)
#   <omp-agent-dir>/skills/{go-coding,ginkgo-testing}-standards (optional override, --standards-dir)
#
# Environment:
#   OMP_AGENT_DIR        Default for --omp-agent-dir (fallback: PI_CODING_AGENT_DIR,
#                        then ~/.omp/agent).
#   PI_CODING_AGENT_DIR  Legacy fallback for OMP_AGENT_DIR.
#
# Prerequisites checked on install: omp, just, jq, git, qodo (required);
# python3, gnome-terminal (optional, used by `ralph watch`). Existing non-matching
# files or symlinks are never overwritten or deleted.
set -euo pipefail

clone="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
prefix="$HOME/.local"
omp_agent_dir="${OMP_AGENT_DIR:-${PI_CODING_AGENT_DIR:-$HOME/.omp/agent}}"
standards_dir=""
uninstall=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix) prefix="${2:?--prefix needs a directory}"; shift 2 ;;
        --omp-agent-dir) omp_agent_dir="${2:?--omp-agent-dir needs a directory}"; shift 2 ;;
        --standards-dir) standards_dir="$(realpath -m -- "${2:?--standards-dir needs a directory}")"; shift 2 ;;
        --uninstall) uninstall=1; shift ;;
        -h|--help)
            echo "Usage: install.sh [--prefix DIR] [--omp-agent-dir DIR] [--standards-dir DIR] [--uninstall]"
            echo "  --prefix DIR         install bin/ralph and bin/ralph-watch into DIR/bin (default: ~/.local)"
            echo "  --omp-agent-dir DIR  install commands/ralph.md into DIR/commands and extensions/phase1-max-thinking.js into DIR/extensions (default: \$OMP_AGENT_DIR, \$PI_CODING_AGENT_DIR, or ~/.omp/agent)"
            echo "  --standards-dir DIR  fallback: symlink go-coding-standards and ginkgo-testing-standards from DIR into <omp-agent-dir>/skills (unnecessary when the infra-superpowers plugin is installed)"
            echo "  --uninstall          remove symlinks created by this clone (pass --standards-dir to also remove standards skill links)"
            exit 0 ;;
        *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
    esac
done

link="$prefix/bin/ralph"
target="$clone/bin/ralph"
watch_link="$prefix/bin/ralph-watch"
watch_target="$clone/bin/ralph-watch"
command_link="$omp_agent_dir/commands/ralph.md"
command_target="$clone/commands/ralph.md"
extension_link="$omp_agent_dir/extensions/phase1-max-thinking.js"
extension_target="$clone/extensions/phase1-max-thinking.js"

# Return 0 when $1 is a symlink whose resolved path matches $2.
points_here() {
    [ -L "$1" ] && [ "$(readlink -f "$1")" = "$(readlink -f "$2")" ]
}

# Remove symlink $1 only if it resolves to clone target $2; refuse to touch foreign entries.
remove_link() {
    local l="$1" t="$2"
    if points_here "$l" "$t"; then
        rm "$l"
        echo "Removed $l"
    elif [ -e "$l" ] || [ -L "$l" ]; then
        echo "ERROR: $l does not point into $clone; leaving it alone." >&2
        return 1
    else
        echo "Nothing to remove at $l"
    fi
}

# Create symlink $1 -> $2 (inside $clone), refusing to overwrite a foreign file or link.
install_link() {
    local l="$1" t="$2"
    if [ -e "$l" ] || [ -L "$l" ]; then
        if points_here "$l" "$t"; then
            echo "Already installed: $l -> $t"
            return 0
        fi
        echo "ERROR: $l exists and is not a symlink into $clone. Remove it or choose another location." >&2
        return 1
    fi
    mkdir -p "$(dirname "$l")"
    ln -s "$t" "$l"
    echo "Installed $l -> $t"
}

# Create symlink $1 -> $2 for targets outside $clone (used by --standards-dir).
install_external_link() {
    local l="$1" t="$2"
    if [ -e "$l" ] || [ -L "$l" ]; then
        if points_here "$l" "$t"; then
            echo "Already installed: $l -> $t"
            return 0
        fi
        echo "ERROR: $l exists and does not point to $t. Remove it or choose another location." >&2
        return 1
    fi
    mkdir -p "$(dirname "$l")"
    ln -s "$t" "$l"
    echo "Installed $l -> $t"
}

# Remove symlink $1 only if it resolves to external target $2.
remove_external_link() {
    local l="$1" t="$2"
    if points_here "$l" "$t"; then
        rm "$l"
        echo "Removed $l"
    elif [ -e "$l" ] || [ -L "$l" ]; then
        echo "ERROR: $l does not point to $t; leaving it alone." >&2
        return 1
    else
        echo "Nothing to remove at $l"
    fi
}

bundled_skills=(
    brainstorming
    writing-plans
    test-driven-development
    subagent-driven-development
    verification-before-completion
    requesting-code-review
    receiving-code-review
    go-coding-standards
    ginkgo-testing-standards
)
standards_skills=(go-coding-standards ginkgo-testing-standards)
standards_target_dir="$omp_agent_dir/skills"

is_standards_skill() {
    case "$1" in
        go-coding-standards|ginkgo-testing-standards) return 0 ;;
        *) return 1 ;;
    esac
}

# Symlink required standards skills from $standards_dir after verifying SKILL.md exists.
install_standards() {
    local skill
    for skill in "${standards_skills[@]}"; do
        if [ ! -f "$standards_dir/$skill/SKILL.md" ]; then
            echo "ERROR: --standards-dir does not contain $skill/SKILL.md: $standards_dir" >&2
            return 1
        fi
        install_external_link "$standards_target_dir/$skill" "$standards_dir/$skill"
    done
}

# Remove standards skill symlinks pointing into $standards_dir; return 1 if any fail.
remove_standards() {
    local skill status=0
    for skill in "${standards_skills[@]}"; do
        remove_external_link "$standards_target_dir/$skill" "$standards_dir/$skill" || status=1
    done
    return "$status"
}

if [ "$uninstall" -eq 1 ]; then
    status=0
    remove_link "$link" "$target" || status=1
    remove_link "$watch_link" "$watch_target" || status=1
    remove_link "$command_link" "$command_target" || status=1
    remove_link "$extension_link" "$extension_target" || status=1
    for skill in "${bundled_skills[@]}"; do
        if [ -n "$standards_dir" ] && is_standards_skill "$skill"; then
            continue
        fi
        remove_link "$standards_target_dir/$skill" "$clone/skills/$skill" || status=1
    done
    if [ -n "$standards_dir" ]; then
        remove_standards || status=1
    fi
    exit "$status"
fi

declare -A urls=(
    [omp]="https://github.com/can1357/oh-my-pi"
    [just]="https://github.com/casey/just#installation"
    [jq]="https://jqlang.org/download/"
    [git]="https://git-scm.com/downloads"
    [qodo]="https://docs.qodo.ai/agentic-toolbox/cli"
)
missing=0
for bin in omp just jq git qodo; do
    if ! command -v "$bin" >/dev/null 2>&1; then
        echo "MISSING: $bin — install from ${urls[$bin]}" >&2
        missing=1
    fi
done
if [ "$missing" -eq 1 ]; then
    echo "ERROR: install the missing prerequisites, then rerun ./install.sh" >&2
    exit 1
fi
declare -A optional_urls=(
    [python3]="https://www.python.org/downloads/"
    [gnome-terminal]="https://wiki.gnome.org/Apps/Terminal"
)
for bin in python3 gnome-terminal; do
    if ! command -v "$bin" >/dev/null 2>&1; then
        echo "MISSING (optional): $bin — needed for 'ralph watch' (${optional_urls[$bin]})" >&2
    fi
done

install_link "$link" "$target"
install_link "$watch_link" "$watch_target"
install_link "$command_link" "$command_target"
install_link "$extension_link" "$extension_target"

for skill in "${bundled_skills[@]}"; do
    if [ -n "$standards_dir" ] && is_standards_skill "$skill"; then
        continue
    fi
    install_link "$standards_target_dir/$skill" "$clone/skills/$skill"
done

if [ -n "$standards_dir" ]; then
    install_standards
fi

case ":$PATH:" in
    *":$prefix/bin:"*) ;;
    *) echo "WARNING: $prefix/bin is not on PATH. Add it in your shell rc file." >&2 ;;
esac
echo "Use /ralph <spec.md> in omp, or run: ralph <spec.md>"
