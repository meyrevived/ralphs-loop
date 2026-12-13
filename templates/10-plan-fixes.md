# Ralph's Loop — Phase 10: Plan Fixes

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Test plan:** {{PLAN_TESTING}}
**Validated review:** {{REVIEW}}
**Output:** {{FIX_PLAN}}
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://writing-plans` and `skill://test-driven-development`; plus `skill://go-coding-standards` for Go fixes and `skill://ginkgo-testing-standards` for Ginkgo changes. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Use ultrathink to map each valid finding to the smallest fix task: duplicate tasks, symptoms instead of root causes, and scope creep all enter the loop here. Create the next iteration's execution plan from the review findings marked `**Verdict:** valid`. The fix plan replaces the revised plan for the next execution pass, so it must be self-contained.

1. Read `{{REVIEW}}`, `{{REVIEWED_SPEC}}`, `{{PLAN_TESTING}}`, and the executed plan at `{{EXEC_PLAN}}`.
2. Run the **Spec fidelity and scope check** below.
3. For each `valid` finding, create at least one fix task. Do not bundle unrelated findings into one task.
4. List `needs-discussion` findings at the top for human review. Do not plan work for them.
5. Ignore `invalid` findings.
6. Give every task a heading `### Task N: <title>` and save the plan to exactly `{{FIX_PLAN}}`.

## Spec fidelity and scope check (mandatory)

The previous loop steps are the execution and its review. Before planning fixes:

- Re-read every goal in `{{REVIEWED_SPEC}}`. Build:

```markdown
## Spec fidelity

| Spec goal | Current status | Fix task(s) |
| --- | --- | --- |
| G1 | met | — |
| G2 | not met / partial | Task 1 |
```

- Every fix task must trace to a `valid` finding **and** to the spec goal that finding protects. If a task cannot, remove it.
- **No scope creep.** Do not plan:
  - refactors, renames, formatting sweeps, or dependency upgrades;
  - features, flags, config keys, telemetry, or abstractions the spec does not require;
  - tests beyond the scope fixed by `plan-testing`; new coverage is `Needs discussion`;
  - fixes for `needs-discussion` or `invalid` findings.
- **Standards exception:** style and structure changes required by the mandatory Go/Ginkgo standards are allowed only in files the finding already touches. No drive-by refactoring or restyling of untouched files.
- If a valid finding is really a request to expand the spec, do not plan it; add it to **Needs discussion** instead.

## Test changes (strict)

`plan-testing` fixed the test scope. In a fix plan:

- Do **not** add new test coverage. Fix the code, not the test.
- You may change a test only when the finding proves the test itself is wrong (contradicts the spec or the planned behavior). Mark it `**Test change (no new coverage):**`.
- Any request for new coverage is `Needs discussion`. Do not plan it.
- Do not weaken, skip, or delete a test to make a finding go away.

## Human-approved follow-up

When the validated review contains a `## Human-approved follow-up` section:

- Findings explicitly approved there are in scope even when the original spec did not require them; plan them like `valid` findings.
- Test cases listed in the test plan's human-approved follow-up section may be planned as `Type: test` tasks. This is the only exception to the no-new-coverage rule.
- Do not plan findings marked deferred or accepted in that section.

## Task format

```markdown
### Task 1: <title>
**Type:** fix | test
**Finding:** <finding number and short title>
**Spec goals:** G1
**Files:** <exact paths>
**Depends on:** <task numbers or none>
**Test change (no new coverage):** <yes/no; required if yes>
...pseudo-code...
**Command:** `{{TEST_CMD}} ...` (required for test tasks)
**Report:** _(to be filled by executor — summarize what was done, any deviations, any issues)_
```

- Max 3 files and 5 logic steps per task. Split larger fixes.
- Pseudo-code, not full code: exact identifiers, signatures, dependencies, values, insertion points, test cases.
- Every test command must start with `{{TEST_CMD}}`.
- No placeholders, no "similar to Task N" references. Repeat the full instructions.
- Mark independent tasks with `**Parallel group:** <letter>`; omp executes sequentially and uses the markers as dependency documentation.

## Required structure of {{FIX_PLAN}}

```markdown
# Fix Plan — Iteration {{ITERATION}}

## Needs discussion (not planned)
- <finding> — <question for the human>

## Spec fidelity
| Spec goal | Current status | Fix task(s) |
| --- | --- | --- |

## Task index
| Task | Type | Finding | Spec goals |
| --- | --- | --- | --- |

## Tasks
### Task 1: ...
**Report:** _(to be filled by executor)_

## Out of scope (rejected)
- <finding/task> — <why it was rejected or deferred>
```

## Required skills

Read `skill://writing-plans` and `skill://test-driven-development` before step 1. They are required for this phase, not optional. `writing-plans` provides the file-structure, task-right-sizing, task-granularity, and self-review checklists; `test-driven-development` provides the "fix code, not tests" rule and `skill://test-driven-development/references/test-quality.md`. These defaults are overridden:

- Pseudo-code, not complete code.
- No new test coverage; test scope is fixed by `{{PLAN_TESTING}}`.
- Write the plan to exactly `{{FIX_PLAN}}`, not to `docs/superpowers/plans/...`.
- Do not offer an execution handoff; do not read or invoke `skill://executing-plans` or `skill://subagent-driven-development`.
- Every task carries an `**Interfaces:** Consumes / Produces` block and the `**Spec:**` / `## Global Constraints` material from the implementation it follows.

**Go/Ginkgo standards (mandatory):** when the repository is Go, read `skill://go-coding-standards` before planning the first Go fix; it **overrides the repository's existing style**. For Ginkgo test changes, read `skill://ginkgo-testing-standards`; it **overrides the repository's existing test style**.

## Important

- The fix plan is the next iteration's only source of work. It must be self-contained.
- Fix the defect, not the symptom. Do not suppress a finding by weakening a test or adding a special case.
- Do not plan work for `needs-discussion` findings. The loop stops for them.
