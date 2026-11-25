#!/usr/bin/env bash
# Git guards. Sourced after lib/spec.sh. Ralph never commits.

# Creates and checks out the ralph branch; prints the base commit
ralph_git_first_run() {
    local repo="$1" branch="$2"
    if ! git -C "$repo" rev-parse --verify --quiet HEAD >/dev/null; then
        ralph_err "Repo $repo has no commits. Make an initial commit first."
        return 1
    fi
    if [ -n "$(git -C "$repo" status --porcelain)" ]; then
        ralph_err "Repo $repo has uncommitted changes. Commit or stash first."
        return 1
    fi
    if git -C "$repo" show-ref --verify --quiet "refs/heads/$branch"; then
        ralph_err "Branch $branch already exists in $repo without matching ralph state. Delete it or rename the spec."
        return 1
    fi
    git -C "$repo" switch --quiet -c "$branch" || return 1
    git -C "$repo" rev-parse HEAD
}

ralph_git_resume_check() {
    local repo="$1" branch="$2" current
    current=$(git -C "$repo" branch --show-current)
    if [ "$current" != "$branch" ]; then
        ralph_err "Repo $repo is on branch '$current', expected '$branch'. Run: git -C '$repo' switch '$branch'"
        return 1
    fi
}
