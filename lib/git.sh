#!/usr/bin/env bash
# Git branch guards for first run and resume.
# Must be sourced after lib/spec.sh (uses ralph_err). Reads/exports no globals.
# Invariant: Ralph never commits; uncommitted changes on resume are expected.

# ralph_git_first_run <repo> <branch>
# Verifies <repo> has at least one commit (HEAD), a clean working tree (including
# untracked files), and no existing local refs/heads/<branch>. Creates and checks
# out <branch> at HEAD and prints the full base commit SHA. Returns 1 on failure.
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

# ralph_git_resume_check <repo> <branch>
# Verifies <repo> currently has <branch> checked out (detached HEAD fails;
# uncommitted changes are allowed). Prints a switch hint to stderr and returns 1
# if on a different branch.
ralph_git_resume_check() {
    local repo="$1" branch="$2" current
    current=$(git -C "$repo" branch --show-current)
    if [ "$current" != "$branch" ]; then
        ralph_err "Repo $repo is on branch '$current', expected '$branch'. Run: git -C '$repo' switch '$branch'"
        return 1
    fi
}
