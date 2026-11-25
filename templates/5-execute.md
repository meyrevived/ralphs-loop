# Ralph's Loop — Phase 5: Execute the Plan

**Repository:** {{REPO_DIR}}
**Plan:** {{EXEC_PLAN}}
**Pitfalls:** {{PITFALLS}}
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://subagent-driven-development`, `skill://verification-before-completion`, `skill://test-driven-development`; plus `skill://go-coding-standards` for Go code and `skill://ginkgo-testing-standards` for Ginkgo tests. Read the applicable skills before the first task. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Before you begin

1. Read `{{PITFALLS}}` if it exists. It contains known blockers and fixes from previous sessions. Check it BEFORE debugging any failure.
2. Read the plan at `{{EXEC_PLAN}}`. It is self-contained; follow it literally.
3. Read `{{REVIEWED_SPEC}}` once, so you can recognize work that is outside its goals.
4. Read the repository's `AGENTS.md`, `CLAUDE.md`, and language-specific standards files if present. Follow them, except where the mandatory Go/Ginkgo standards override them. For Go code, `go-coding-standards` is authoritative. For Ginkgo tests, `ginkgo-testing-standards` is authoritative. Both override repository style.

## Your task

Execute every task in order by dispatching one implementer subagent per task. Respect `**Depends on:**`; the plan's parallel-group markers document dependencies, not concurrency — never run two implementation subagents at once. The subagent writes the code or the tests. You build its context, read its report, run its test command, and record the result.

## Dispatching a task

One task, one fresh subagent. Dispatch with the general-purpose `task` agent — it has the full toolset the task needs. Never let a subagent read the whole plan, and never let it dispatch subagents of its own.

Give each dispatch exactly this, and nothing about earlier tasks:

1. The task block from `{{EXEC_PLAN}}`, verbatim, from its `### Task N:` heading through its `**Report:**` line.
2. The spec goal text for every goal the task names, copied from `{{REVIEWED_SPEC}}`.
3. The plan's `## Global Constraints` section, verbatim.
4. The task's own `**Interfaces:** Consumes / Produces` lines, verbatim.
5. The entries in `{{PITFALLS}}` that touch the task's files.

The subagent returns: status `DONE`, `DONE_WITH_CONCERNS`, `NEEDS_CONTEXT`, or `BLOCKED`; the files it changed; a one-line test result; and its concerns. It does not return a transcript.

`NEEDS_CONTEXT` is the only recoverable status: supply the missing fact and re-dispatch the same task. `BLOCKED` follows the stop rules below. For `DONE_WITH_CONCERNS`, read the concerns before continuing — a concern about correctness or scope is a blocker; an observation is a Report line.

For EVERY completed task, fill in the **Report:** field with:
- What was done (2-3 sentences).
- Any deviations from the plan and why.
- Any issues encountered.

The subagent's return is the source; you write the field. The plan file is the only ledger: do not create a `.superpowers/` workspace, brief, report, or progress file in the repository.

Save the updated plan file after each task. If you discover a new blocker or failure not already in `{{PITFALLS}}`, append it to that file with: problem description, root cause, fix applied. Do not duplicate existing entries.

## Code and test cycle

Each implementer subagent runs this cycle for its one task:
1. If the task is an implementation task, write the code exactly as specified in the plan.
2. If the task is a **test task**, write the tests exactly as specified. Test tasks are marked `**Test task — the only place tests are written.**`
3. Run the task's test command. Every test command starts with `{{TEST_CMD}}`.
4. If tests fail: fix the **CODE**, not the tests. Only change a test when the test itself contradicts the plan and the spec; report that decision.
5. Once tests pass, write documentation (see below).
6. Run the tests again. If they fail, fix the documentation edit that broke them.

After the subagent returns, run the task's test command once yourself. A task is not done because a subagent says so; it is done when you have seen the command pass. Do not re-dispatch a passing task.

Do NOT write tests that the plan does not specify. Do NOT modify tests to make your code pass. Do NOT add test cases for "extra safety". If a test case is missing or ambiguous, record it in the Report; if it blocks the task, stop and report.

When a test task says `**Change:** extend existing` or names an `**Extends:**` file, add the new cases to that file and keep every existing case intact. Do not delete, rename, skip, or weaken an existing case. If the task says `modify existing case`, apply exactly that change and record the old and new expectation in the Report.

If a test task says `**Style conversion:** yes`, apply the Ginkgo standard (`Context`→`When`, `To`→`Should`) to the cases in that touched file without changing assertions, fixtures, or behavior. Report the conversion. Do not convert files outside the task.

## Documentation

After a task's tests pass, document every function and method the task created or modified, including test helpers:
- Write a doc comment or docstring in the repo language's standard format (Go: `// FuncName ...`; Python: `"""..."""`; JS/TS: `/** ... */`).
- State what the function does, what its parameters mean, what it returns, and which errors it returns and when.
- Inside each function, add a short comment above every key code block: each branch on a non-obvious condition, each loop, each error-handling path, and each non-obvious calculation.
- Explain intent and the reason behind the code. Do NOT restate the code line by line.
- If a function you modified already has a doc comment, update it to match the new behavior. Do not leave it stale.
- Mention in the **Report:** field which functions you documented.

## Required skills

Read these before the first task. They are required for this phase, not optional.

- `skill://verification-before-completion`: apply it. Run every command, read the output, and report the exact command and result. Never claim a task done without fresh evidence.
- `skill://test-driven-development`: apply the "fix code, not tests" rule and the test-quality rules in `skill://test-driven-development/references/test-quality.md`, but **not** the RED-GREEN-REFACTOR order. This loop plans tests separately; implement code, then the test task, then run tests. The test plan's **expected behavior** is authoritative; the Ginkgo standard controls style (see below).
- `skill://subagent-driven-development`: apply its fresh-subagent-per-task rule, its context-packet checklist, its four implementer statuses, and its "never dispatch multiple implementation subagents in parallel" red flag. These parts are overridden:
  - No worktree and no commits. The orchestrator already checked out the ralph branch and leaves git to the user.
  - No `.superpowers/` workspace, ledger, brief, report, or review-package files. `{{EXEC_PLAN}}`'s `**Report:**` fields are the ledger; the task block pasted into the dispatch is the brief.
  - No questions to a human. A subagent that would ask records `NEEDS_CONTEXT` or `BLOCKED`, and you follow the stop rules below.
  - No per-task spec-compliance and code-quality reviewer subagents. Phase 6 verifies every task against the revised plan and the reviewed spec; repeating those two reviews here duplicates the gate.
  - No rulings that change the plan. The plan and the spec are binding; a plan defect is a `BLOCKED` report, not a decision.
- `skill://go-coding-standards` / `skill://ginkgo-testing-standards`: **mandatory** when the repository is Go/Ginkgo. They are authoritative and **override the repository's existing style**, even when existing code does something else. Apply them to every Go file and every Ginkgo test touched by the task. The plan's **behavioral expectations** remain authoritative; the Ginkgo standard controls **style**. If a planned test still uses `Context`/`To`, apply `When`/`Should` without changing assertions, and report the deviation.

## Rules

- Follow each step EXACTLY as written. Run every test command specified. Do not skip verification steps.
- Dispatch exactly one implementer subagent per task. Never dispatch two implementation subagents at once, even when the plan marks a parallel group.
- Do NOT commit, push, or merge. Leave all git operations to the user.
- Do NOT modify files outside the scope of the current task. No drive-by refactors, renames, formatting sweeps, or dependency upgrades.
- Do NOT add features, flags, configuration, telemetry, or abstractions that the spec does not request.
- Do NOT skip any test. All tests in the plan are required.
- Do NOT defer work. Fix problems now or report them.
- Do NOT improvise. If the plan seems wrong, report it in the Report field.
- Do NOT treat any problem as "someone else's problem." Report every problem in the Report field.
- Do NOT assume you know what code does. Read it.
- Do NOT skip steps you consider redundant. Redundancy is intentional verification.

## When to stop

STOP and report when:
- A test fails after you have: (1) read the full error output, (2) checked the test code matches the plan, (3) checked the implementation code matches the plan, and (4) tried one targeted fix based on the error message. If it still fails, STOP.
- A subagent returns `BLOCKED`, or returns `NEEDS_CONTEXT` again after you supplied the missing context once.
- An instruction is ambiguous or contradicts another instruction.
- A dependency is missing (package, file, tool).
- You need to make a design decision not covered by the plan.
- A task would require changing a file outside its `**Files:**` list.
- You encounter a permission error.
