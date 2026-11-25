# Ralph's Loop — Phase 3: Plan the Tests

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Implementation plan:** {{PLAN}}
**Output:** {{PLAN_TESTING}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://test-driven-development`; plus `skill://ginkgo-testing-standards` when the repository uses Ginkgo and `skill://go-coding-standards` for Go test code. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Use ultrathink to derive the test cases: name the break each case catches, the edge conditions it covers, and the existing suite it belongs to. Add the test-writing tasks that give proper coverage to the code the implementation plan adds or changes. Cover both **new tests** and **extensions to existing tests**. This document is the **only place test cases and test scope are defined**. Execution must not invent tests, and later phases must not add coverage beyond it.

1. Read `{{REVIEWED_SPEC}}` and `{{PLAN}}`.
2. Inspect the repository's existing testing layers before writing anything. Find:
   - Test directories and file naming conventions.
   - Frameworks and assertion styles (for example Go `testing`/Ginkgo, Python `pytest`/`unittest`, JS `vitest`/`jest`, e2e harnesses).
   - How tests are run in CI and locally (exact commands, build tags, environment, fixtures).
   - Existing helpers, factories, golden files, and test data conventions.
3. Audit the existing tests that touch the code the plan changes. For every implementation task:
   - Find the existing test files and cases that already exercise the changed file, function, branch, error path, or e2e flow.
   - Decide whether the new code requires **extending** those tests with new cases: a new table row, a new `When`/`It` or subtest, a new parameterized case, a new fixture variant, a new e2e scenario, or a new assertion for a new branch or error.
   - If yes, plan an **extension task** that edits the existing test file. Do not create a duplicate test file beside an existing suite.
   - If no existing test covers the changed path, plan a **new-file task**.
   - If an existing case's expected behavior changes because the spec intentionally changes it, plan an explicit **modification** tied to a spec goal. Never silently rewrite an existing case.
4. Map every implementation task's behavior to the layer that should prove it. Match the repository's existing layers exactly: unit, integration, e2e, contract, or whatever the repo actually uses. Do not invent a new layer or framework.
5. Write `{{PLAN_TESTING}}`.

## Delegation

workflowz the audit in steps 2-4: dispatch one worker per implementation task in `{{PLAN}}`, plus one per testing layer found in step 2. Workers gather evidence only — the test files that already exercise the changed code, the cases to add or extend, the exact command, the framework and assertion style. Workers do not write to the repository, and they have no context beyond their own prompt, so hand each one the phase's test-quality constraints.

You alone write `{{PLAN_TESTING}}` and make every extend-versus-new-file decision. Resolve overlaps before writing: one test file claimed by two workers becomes one extension task, and a worker's suggestion that adds coverage outside `{{PLAN}}` is dropped.

## Required format for {{PLAN_TESTING}}

```markdown
# Test Plan — <feature>

## Repository testing layers

| Layer | Location | Framework | Command | Evidence |
| --- | --- | --- | --- | --- |
| unit | pkg/foo/foo_test.go | Go testing | `go test ./pkg/foo` | existing tests |
| e2e | test/e2e/ | <framework> | `go test ./test/e2e` | CI config |

## Existing test extensions

| Existing test file | Covers today | New code requiring extension | New cases | Test task |
| --- | --- | --- | --- | --- |
| pkg/foo/foo_test.go | `Add` happy path | `Double` arithmetic | zero, positive, negative | Test Task 1 |
| test/e2e/e2e_test.go | service smoke | exported `Double` | one exported-call case | Test Task 2 |

If no existing test file requires extension, say so explicitly and give the evidence:
"No existing test file requires extension: <files checked, why each is unaffected>."

## Coverage map

| Implementation task | Behavior to prove | New or extended | Test task(s) | Layer |
| --- | --- | --- | --- | --- |
| Task 1 | <behavior> | new file | Test Task 1 | unit |
| Task 1 | <behavior> | extend `pkg/foo/foo_test.go` | Test Task 2 | unit |

## Test Task 1: <title>
**Test task — the only place tests are written.**
**Covers:** Implementation Task 1
**Layer:** unit
**Change:** new file | extend existing | modify existing case
**Files:** `pkg/foo/foo_test.go` (extend; keep every existing case), `pkg/foo/testdata/case.json` (new)
**Extends:** `pkg/foo/foo_test.go` — preserve `TestAdd`, add the cases below (omit for a new file)
**Style conversion:** yes | no (Ginkgo `Context`→`When` / `To`→`Should` only; no behavior change)
**Fixtures/setup:** <exact setup; existing helper to reuse, with path>
**Command:** `{{TEST_CMD}} ./pkg/foo`
**Cases:**
1. `<test name>` — setup: <state>; input: <value>; expect: <value/error>; edge: <condition>
2. `<test name>` — setup: ...; input: ...; expect: ...
**Why this layer:** <one sentence>
```

## Test-case rules

Each case must be executable without guessing:

- **Exact test names.** Use the repo's naming convention.
- **Exact setup.** Name fixtures, factories, database state, environment variables, and files. Reuse existing helpers by path.
- **Exact inputs and expected outputs.** Spell out values, error strings or error types, status codes, and side effects.
- **Edge cases explicitly.** Empty input, nil/null, duplicates, boundaries, timeouts, permission failures, retries — whichever the code can actually hit.
- **One behavior per case.** Do not combine independent assertions into a broad smoke test.
- **Pseudo-code, not full code.** Exact identifiers, signatures, setup, and assertions; no complete test bodies.
- **No production-code changes.** Test tasks may add test helpers only. This phase is **read-only for the repository**: do not edit files, install dependencies, or run dependency-changing commands (`go mod tidy`, `npm install`, `pip install`, etc.). If the repo's test command cannot run because of a missing dependency or module file, record the blocker under **Assumptions** and plan the tests from source.
- **Additive extensions.** When extending a test file, keep every existing case intact unless a spec goal explicitly changes its expected behavior. Mark such a modification, name the old and new expectation, and link the goal.
- **Ginkgo style conversions.** When `ginkgo-testing-standards` conflicts with an existing test file's style (`Context`→`When`, `To`→`Should`), the extension task may include a **style-only conversion** of the cases it touches. Mark it `**Style conversion:** yes`; it must not change assertions, fixtures, or behavior. Do not convert untouched files.
- **No weakened assertions.** Do not loosen an existing assertion, delete a case, or skip a test to accommodate the new code.

## Scope rules

- Cover behavior added or changed by `{{PLAN}}`. Existing-test extensions are in scope only when the new code adds a case to an existing suite. Do not add tests for untouched code, unrelated gaps, or "nice to have" coverage.
- Do not create a parallel test file that duplicates an existing suite; extend the existing file.
- Every test task must trace to an implementation task and a spec goal. If it does not, remove it.
- Do not duplicate the same behavior at multiple layers unless the repository genuinely tests it at both levels (for example a unit test and an e2e happy path). Say why when you do.
- If the repository has no test infrastructure, state that in **Repository testing layers**, use the language's standard test runner, and mark the choice as an assumption. Do not install a new framework.
- If the plan contains no testable behavior, write a **No test tasks** section explaining why, with evidence. Do not invent tests to fill the file.

## Required skills

Read these before step 1. They are required for this phase, not optional.

| Skill | What to apply | Precedence |
|---|---|---|
| `skill://go-coding-standards` | Go test helpers and any Go test code | **Authoritative; overrides repository style.** Read it before specifying Go test helpers. |
| `skill://ginkgo-testing-standards` | Ginkgo structure (`When` over `Context`, `Should` over `To`), sentence coherence, scenario grouping | **Authoritative; overrides the repository's existing test style.** Read it before planning Ginkgo test tasks. Existing `Context`/`To` usage must be brought into line with the standard. |
| `skill://test-driven-development` | Its "fix code, not tests" rule and its test-quality reference | Read `skill://test-driven-development/references/test-quality.md` before writing cases: name the break, derive expectations by hand, no mock assertions, behavior not text, mutation check. Do **not** apply its RED-GREEN order here. |
| `skill://writing-plans` | Do **not** read or invoke it. | This document is the test plan, not an implementation plan; no execution handoff. |

## Important

- This phase is the only phase that defines new test cases and test scope, including extensions to existing tests. Execution writes the tests from these tasks. Revise copies them; it does not invent them. Later fix iterations may correct a test that is provably wrong, but they may not add coverage. A finding that needs new coverage is a human decision, not a fix-plan task.
- Do not modify `{{PLAN}}` or `{{REVIEWED_SPEC}}`.
- Do not write implementation code.
