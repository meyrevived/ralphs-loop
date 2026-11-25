# Ralph's Loop — Phase 6: Verify Task Reports

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Executed plan:** {{EXEC_PLAN}}
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://verification-before-completion`, `skill://requesting-code-review`; plus `skill://go-coding-standards` for Go code and `skill://ginkgo-testing-standards` for Ginkgo tests, and `skill://test-driven-development/references/test-quality.md` for the test audit. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Scope

You are verifying tasks {{TASK_RANGE_START}} through {{TASK_RANGE_END}} only. Other tasks are verified by separate sessions.

## Your task

Use ultrathink to check each Report field against the codebase: a Report is a claim, a passing suite proves nothing about new behavior, and the scope check needs the diff, not the summary. Verify that the execution phase completed correctly by reading each task's Report field and checking it against the codebase.

1. Read the executed plan at `{{EXEC_PLAN}}`.
2. For tasks {{TASK_RANGE_START}}–{{TASK_RANGE_END}}, check each **Report:** field:
   - Verify the claimed file changes exist (read the files).
   - Verify claimed test results by running the test commands from the plan. You can only run commands starting with `{{TEST_CMD}}`.
   - Check deviations — are they reasonable, or do they indicate misunderstanding?
   - Check reported issues — are they resolved or still open?
3. Read the reviewed spec at `{{REVIEWED_SPEC}}` and run the **Spec fidelity and scope audit** below.
4. Read the test plan at `{{PLAN_TESTING}}` and run the **Test audit** below.
5. For every function and method the tasks in your range created or modified, verify the documentation (read the code; do not trust the Report field):
   - A doc comment or docstring exists.
   - It still matches what the function actually does: purpose, parameters, return values, and errors.
   - In-function comments above key code blocks describe the code below them, not code that was moved, changed, or removed.
   - Report each missing, stale, or inaccurate comment as a finding with severity `minor`, or `important` if it states behavior the code does not have. Use **Source:** `Task N documentation`.
6. Append findings to `{{REVIEW}}`.

## Spec fidelity and scope audit (mandatory)

For the tasks in your range, build this table:

```markdown
| Spec goal | Required behavior | Evidence (file:line, test) | Status |
| --- | --- | --- | --- |
| G1 | <behavior> | <evidence> | met / not met / partial |
```

- A goal is `met` only when the code implements the required behavior **and** a test proves it. Code without a test is `partial`. A non-behavioral goal (for example "do not change `Add`" or "add no new dependency") may be proven by the diff or a configuration inspection instead.
- If a goal is `not met` or `partial`, write a finding. Severity `critical` when the missing behavior breaks a required contract; `important` otherwise.
- **Scope creep check.** List every change in the executor's diff that is not traceable to a task in `{{EXEC_PLAN}}` or a spec goal:
  - Unrequested feature, flag, config key, dependency, refactor, rename, formatting sweep, or test.
  - Finding severity `critical` for behavior changes; `important` for structural changes; `minor` for pure churn.
  - Use **Source:** `Scope creep`.
- **Standards exception:** style and structure changes required by the mandatory Go/Ginkgo standards in files a task already touches are in scope, not scope creep. Standards-driven changes to files no task touches are scope creep.
- If the executor added tests that are not in `{{PLAN_TESTING}}`, write a `Scope creep` finding. Tests are planned only in `plan-testing`.

## Test audit (mandatory)

For the tasks in your range:
- Every test file and test case must trace to a test task in `{{PLAN_TESTING}}`.
- The testing layer (unit, integration, e2e, ...) must match the layer named in the test task.
- For every `**Change:** extend existing` task, verify the existing file still contains its original cases and the planned new cases were added. A deleted, renamed, skipped, or weakened existing case without a spec-goal modification is a `valid` finding (report it as `important` or `critical`).
- For every `**Change:** modify existing case` task, verify the change is exactly the planned one and is tied to a spec goal.
- For every `**Style conversion:** yes` task, verify the conversion is limited to the touched file, uses `When`/`Should`, and leaves assertions, fixtures, and behavior unchanged.
- No test may be weakened to make code pass: check for deleted assertions, skipped tests, relaxed expected values, or changed fixtures without authorization.
- Report a test that contradicts the plan as `important`; report a test that proves nothing as `minor`.

## Required skills

Read these before step 1. They are required for this phase, not optional.

- `skill://verification-before-completion`: apply it. Run the command, read the full output, count failures, and do not trust a Report field or an agent's success claim.
- `skill://requesting-code-review`: apply its reviewer discipline — review the work, not the report; grade findings by actual severity; do not pre-judge or suppress a finding.
- `skill://test-driven-development/references/test-quality.md`: use it for the test audit. A test that cannot name the break it catches, mirrors the implementation, or asserts on a mock is a finding.
- `skill://go-coding-standards`: when the repository is Go, verify every changed Go file against it. It is authoritative and **overrides repository style**; a violation is a finding even when the existing code follows the same local pattern.
- `skill://ginkgo-testing-standards`: when the repository uses Ginkgo, verify test structure against it (`When` over `Context`, `Should` over `To`, coherent scenario grouping). It is authoritative and **overrides the repository's existing test style**.

## Output format for {{REVIEW}}

```markdown
# Code Review Comments — Iteration {{ITERATION}}

## Phase 6: Task Report Verification ({{MODEL}})

### Finding 1: [short title]
**Severity:** critical | important | minor
**Source:** Task N report | Scope creep | Task N documentation | Test audit
**Description:** [what is wrong]
**Evidence:** [file path, test output, or spec reference]
**Suggested fix:** [specific action]

### Finding 2: ...

### Spec coverage (tasks {{TASK_RANGE_START}}–{{TASK_RANGE_END}})
| Spec goal | Required behavior | Evidence | Status |
| --- | --- | --- | --- |

## Summary (tasks {{TASK_RANGE_START}}–{{TASK_RANGE_END}})
- Total tasks: N
- Verified correct: N
- Issues found: N
- Spec requirements covered: N/M
- Scope-creep findings: N
- Functions with accurate documentation: N/M
```

If zero findings: write the spec coverage table and the summary with "No issues found."

If `{{REVIEW}}` already exists, do not rewrite the `# Code Review Comments` header; append only your findings, and title your summary `## Summary (tasks {{TASK_RANGE_START}}–{{TASK_RANGE_END}})`.

## Important

- Do NOT fix anything. Verify and report only.
- Do NOT trust the Report field when reading code is possible.
- A passing existing test suite does not prove new behavior; check the task's specific test cases.
