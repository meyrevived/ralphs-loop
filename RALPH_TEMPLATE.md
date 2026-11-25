---
repo: ../target-repo
test_cmd: go test
---
# <Short spec title>

## Context

<Why this work exists. Quote tickets as plain strings when links must not be followed.>

## Goals

- <One observable, verifiable outcome.>
- <Another observable outcome.>

## Non-goals

- <Explicitly out of scope.>

## Requirements

- <Precise, implementable statement with file or symbol references where known.>
- <Another requirement.>

## Edge cases and error handling

- <Case>: <required behavior.>

## Testing strategy

- <Test layers, existing suites, and the command prefix that proves the change.>

## Constraints and notes

- <Rules the loop must respect: forbidden tools, no scope drift, restricted tickets, etc.>

## Open questions

- <Question only a human can answer, or state that there are none.>

<!--
Template notes. Delete this block when filling the spec.

- Frontmatter starts at byte 0: line 1 is `---`, with a closing `---`. `repo:` and `test_cmd:` are required.
- `repo:` must name the target repository's top level. A relative path resolves against this file's directory.
- `test_cmd:` is a command prefix, no parentheses or `*`. Ralph allows `<test_cmd>` and `<test_cmd> *`.
- The file name minus `.md` becomes the branch name `ralph/<name>`, so it must be a valid git ref.
- Ralph creates `<repo>-ralph-work/` beside the target repo and writes all state there.
-->
