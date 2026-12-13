---
repo: ../target-repo
test_cmd: go test
---
# <Short spec title>

## Context

<Why this work exists. Quote tickets as plain strings when links must not be followed.>

## Goals

- <One observable, verifiable outcome (e.g., "reduce p95 latency of X below Y", not "improve performance").>
- <Another observable outcome.>

## Non-goals

- <Explicitly out of scope.>

## Requirements

- <Precise, implementable statement tracing to a goal, with real file or symbol references where known.>
- <Another requirement.>

## Edge cases and error handling

- <Case>: <required behavior.>

## Testing strategy

- <Test layers needed (unit, integration, e2e), existing suites to extend, and what must be proven.>

## Constraints and notes

- <Rules the loop must respect: forbidden tools, no scope drift, restricted tickets, etc.>

## Open questions

- <Question only a human can answer, or state that there are none.>

<!--
Template notes — copy this file to <spec-name>.md, fill in the sections, delete this comment block,
then run `/ralph <spec-name>.md` (inside omp) or `ralph <spec-name>.md`.

- Frontmatter must start at byte 0 (`---` on line 1) with a closing `---`. Both `repo:` and `test_cmd:`
  are required at column 0 (no defaults). This is a hand-rolled bash/Python parser held together by
  `read -r`, not PyYAML: one pair of matching surrounding quotes (`"..."` or `'...'`) is stripped, inline
  `#` comments are NOT supported (put `# TODO` after `test_cmd:` and Ralph will happily feed `# TODO` to
  your test runner), and on duplicate keys the first occurrence wins even if empty. Other keys are ignored.
- `repo:` must point to an existing git repository's top-level directory (not a subdirectory). A relative
  path resolves against this spec file's directory, not the current working directory. On the first run,
  the target repo must have at least one commit and a clean working tree.
- `test_cmd:` is a test command prefix (e.g., `go test`, `python3 -m unittest`, `npm test`) with no
  parentheses `()` or `*`. Verify (phase 6) and receive-review (phase 9) allow only `<test_cmd>` and
  `<test_cmd> *`; fullreview (phase 7) allows those alongside read-only `git` subcommands and `jq`.
  Pick a narrow prefix (`npm test`, not `npm` — handing `npm *` to a verify session is like giving cousin
  Shlomo the company card for "office supplies"). Re-read on every run, so edits take effect on resume.
- The spec file name minus trailing `.md` becomes `<name>` and the git branch `ralph/<name>`. It must
  be valid in a git branch name (`git check-ref-format --branch`), unique per target repo, and not
  already exist as a branch without matching Ralph state.
- Ralph writes per-spec state, plans, and reviews to `<repo>-ralph-work/<name>/` beside the target repo
  (plus shared `<repo>-ralph-work/common-pitfalls.md`), never modifies this spec file, and never commits.
-->
