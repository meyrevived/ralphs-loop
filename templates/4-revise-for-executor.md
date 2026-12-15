# Ralph's Loop — Phase 4: Revise the Plan for the Executor

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Implementation plan:** {{PLAN}}
**Test plan:** {{PLAN_TESTING}}
**Output:** {{REVISED_PLAN}}
**Implementation portion:** {{SPEC_DIR}}/plan-implementation.revised.md
**Test portion:** {{SPEC_DIR}}/plan-testing.revised.md
**Scratch file:** {{SPEC_DIR}}/plan-revised.skeleton.md
**Phase model:** {{MODEL}}
**Required skills:** `skill://writing-plans`; plus `skill://go-coding-standards` for Go tasks and `skill://ginkgo-testing-standards` for Ginkgo test tasks. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Use ultrathink before the fidelity check and the literalization pass: the failure you are preventing is an executor that reads one sentence two ways. Merge the implementation plan and the test plan into one self-contained plan that the executor (GLM-5-3 via omp) can follow literally. The executor has no context beyond this file and the codebase.

1. Read `{{REVIEWED_SPEC}}`, `{{PLAN}}`, and `{{PLAN_TESTING}}` completely.
2. Run the **Spec fidelity check** below before editing anything.
3. Assemble `{{REVISED_PLAN}}` incrementally. Do NOT try to emit the whole file in one response or one tool call — write it in small pieces:
   - Step 3a. Write the skeleton of `{{REVISED_PLAN}}` (title, `## Task index`, `## Spec fidelity`, `## Execution order`) to the scratch file `{{SPEC_DIR}}/plan-revised.skeleton.md` first. Leave the task-index and execution-order rows empty at this point.
   - Step 3b. Produce the implementation portion as a separate file, `{{SPEC_DIR}}/plan-implementation.revised.md`, by transforming `{{PLAN}}` task by task (copy, split, rewrite per the Executor-readiness transformations). Do not modify `{{PLAN}}`. Append or rewrite one task at a time; keep each tool call small.
   - Step 3c. Append the implementation portion into the skeleton with `bash`, e.g. `cat {{SPEC_DIR}}/plan-implementation.revised.md >> {{SPEC_DIR}}/plan-revised.skeleton.md`.
   - Step 3d. Produce the test portion as `{{SPEC_DIR}}/plan-testing.revised.md` from `{{PLAN_TESTING}}` task by task. Do not modify `{{PLAN_TESTING}}`.
   - Step 3e. Append the test portion with `bash`: `cat {{SPEC_DIR}}/plan-testing.revised.md >> {{SPEC_DIR}}/plan-revised.skeleton.md`.
   - Step 3f. Run the fidelity/numbering pass: renumber all tasks contiguously as `### Task 1`, `### Task 2`, ... in execution order; one implementation task before the test tasks that cover it; E2E tests last; every test task `**Covers:**` points at the revised implementation task number; preserve each test task's `**Change:**` and `**Extends:**` fields; an extension task must name the existing test file and the existing cases it preserves; fill the `## Task index` and `## Execution order` rows. Do this with `bash` tools (`grep`, `sed`, `awk`) plus targeted edits — not by re-emitting the whole file.
   - Step 3g. Move the assembled file to the final output: `mv {{SPEC_DIR}}/plan-revised.skeleton.md {{REVISED_PLAN}}`.
   - Step 3h. Verify with `bash`: `grep -c '^### Task ' {{REVISED_PLAN}}` equals the row count of `## Task index`; `grep -n '^## ' {{REVISED_PLAN}}` shows the required sections (`Task index`, `Spec fidelity`, `Execution order`, `Tasks`, `Removed as out of scope`, `Test plan gaps`, `Needs discussion`). Do not write the completion marker yourself during assembly; append it only as your very last action, as instructed at the end of this prompt.
4. Do not modify `{{PLAN}}` or `{{PLAN_TESTING}}`. The intermediate files `plan-implementation.revised.md` and `plan-testing.revised.md` may be left in place; they are inputs to the assembly, not deliverables.

```markdown
| Task | Type | Covers | Spec goals |
| --- | --- | --- | --- |
| 1 | implementation | — | G1 |
| 2 | test | Task 1 | G1 |
```

4. Do not modify `{{PLAN}}` or `{{PLAN_TESTING}}`.

## Spec fidelity check (mandatory)

The previous loop steps are the plan and the test plan. Your job is to confirm they meet `{{REVIEWED_SPEC}}` and did not expand scope.

Build this table in the skeleton (`{{SPEC_DIR}}/plan-revised.skeleton.md`), not in a separate pass over the final file:

```markdown
## Spec fidelity

| Spec goal | Implementation task(s) | Test task(s) | Status |
| --- | --- | --- | --- |
| G1 | Task 1 | Task 2 | covered |
| G2 | — | — | MISSING |
```

- Read every goal in `{{REVIEWED_SPEC}}` and verify it is covered by at least one implementation task. Check test coverage separately against `{{PLAN_TESTING}}`.
- If a goal is **MISSING** an implementation task, add the smallest implementation task needed to satisfy it. Record it in the table. This is spec compliance, not scope creep.
- If a goal has no planned test task, do **not** invent tests here. Record it under **Test plan gaps** and **Needs discussion**. Test scope belongs to `plan-testing`.
- If a task in `{{PLAN}}` or `{{PLAN_TESTING}}` does not trace to a spec goal, remove it and list it under **Removed as out of scope** with a one-line reason.
- If the spec is silent on something a task adds, treat the task as out of scope. Do not keep "while we are here" improvements.
- **Standards exception:** style and structure changes required by the mandatory Go/Ginkgo standards in files a task already touches are in scope. Do not use the standards as a reason to refactor or restyle untouched files.
- If you cannot decide whether something is in scope, keep it out of the plan and add it to **Needs discussion** at the end.

## Executor-readiness transformations

Apply ALL of these to EVERY task:

### Size reduction
- If a task touches more than 3 files: split it.
- If a task has more than 5 logic steps: split it.
- Each task should be 2-10 minutes of mechanical work.
- One clear action per step. No compound instructions.

### Literal instructions
The executor takes instructions literally. These patterns cause failures:
- "Handle edge cases" → name each edge case explicitly.
- "Add appropriate error handling" → specify what errors and what to return.
- "Similar to Task N" → repeat the full pseudo-code; the executor may read tasks out of order.
- "Update as needed" → specify exactly what to update.
- "Run the tests" → name the exact command and expected result.

### Pseudo-code, not full code
Do not expand pseudo-code into complete, compilable code. Pseudo-code must leave the executor nothing to guess:
- Exact identifiers: every file, package, type, function, field, constant, and test name.
- Exact signatures: parameters, parameter types, return types.
- Exact dependencies: every import, existing helper, or existing type to reuse, with its file path.
- Numbered logic: one line per decision, loop, or call; branches as `IF <condition> → <action>`.
- Exact values: literal error messages, return values, constants, config keys, log messages.
- Exact test cases: name, setup, input, expected output or error, edge cases.
- Insertion points: for existing files, the function or anchor line and whether to add, replace, or delete.
- Real syntax only where precision demands it: regexes, format strings, struct tags, YAML/JSON snippets, SQL, shell commands.

### Test commands
Every test command must start with `{{TEST_CMD}}`. Verification sessions cannot run anything else. Rewrite any test command that does not (for example `cd x && ...` or a wrapper script).

### Tests are already planned
- Every test task must carry the line: `**Test task — the only place tests are written.**`
- Do not invent new test cases, test files, or test layers. Copy and refine what `{{PLAN_TESTING}}` defines.
- Do not add tests for behavior outside `{{REVIEWED_SPEC}}`.
- If `{{PLAN_TESTING}}` has a coverage gap, add a **Test plan gaps** section at the end of the revised plan. Do not fill the gap with invented tests. The gap is a finding for the human.

### Report field
Add to the end of every task:

```markdown
**Report:** _(to be filled by executor — summarize what was done, any deviations, any issues)_
```

### Parallelization
Mark independent tasks with a parallel group:

```markdown
**Parallel group:** A
```

Tasks in the same group have no dependency between them and must have disjoint `**Files:**` lists. Tasks not marked run sequentially. The executor dispatches one implementer at a time, so the marker documents safe reordering and which tasks a retry may pick up, not simultaneous execution.

## Required structure of {{REVISED_PLAN}} (assembled incrementally per step 3; never emit the whole file in one response)

```markdown
# Revised Plan — <feature>

## Task index
| Task | Type | Covers | Spec goals |
| --- | --- | --- | --- |
| 1 | implementation | — | G1 |

## Spec fidelity
| Spec goal | Implementation task(s) | Test task(s) | Status |
| --- | --- | --- | --- |
| G1 | Task 1 | Task 2 | covered |

## Execution order
1. Task 1 — <title>
2. Task 2 — <title>

## Tasks
### Task 1: <title>
**Type:** implementation
**Spec goals:** G1
**Files:** ...
**Depends on:** none
...pseudo-code...
**Report:** _(to be filled by executor)_

### Task 2: <title>
**Type:** test
**Test task — the only place tests are written.**
**Covers:** Task 1
**Spec goals:** G1
**Layer:** unit
**Files:** ...
**Command:** `{{TEST_CMD}} ./pkg/foo`
...test cases in pseudo-code...
**Report:** _(to be filled by executor)_

## Removed as out of scope
- <task or item> — <reason>

## Test plan gaps
- <gap> — <why it was not filled here>

## Needs discussion
- <question for the human>
```

## Required skills

Read `skill://writing-plans` before step 1 and apply its file-structure, task-right-sizing, task-granularity, and self-review checklists. It is required for this phase, not optional. These defaults are overridden:

- Pseudo-code, not complete code.
- No new tests beyond `{{PLAN_TESTING}}`; no TDD steps.
- Write the plan to exactly `{{REVISED_PLAN}}`, not to `docs/superpowers/plans/...`.
- Do not offer an execution handoff; do not read or invoke `skill://executing-plans` or `skill://subagent-driven-development`.
- Preserve the `**Spec:**`, `## Global Constraints`, and `**Interfaces:** Consumes / Produces` material. Carry any `## Review Focus` lines into the test tasks or the **Test plan gaps** section.

**Go/Ginkgo standards (mandatory):** when the repository is Go, read `skill://go-coding-standards` before revising the first Go task; it **overrides the repository's existing style**. For Ginkgo test tasks, read `skill://ginkgo-testing-standards`; it **overrides the repository's existing test style**.

## Critical

- The revised plan must be self-contained. Every task must contain everything needed to execute it. No task may require a skill, plugin, or document that is not in this plan or the repository, except the required Go/Ginkgo standards named above; those are mandatory for their tasks and override repository style.
- Do not write the whole `{{REVISED_PLAN}}` in one tool call or one response. Follow steps 3a-3h; use `bash` for `cat`/`awk`/`sed`/`grep` to concatenate and verify. If a response is about to exceed your output budget, stop after finishing the current piece and continue in the next turn.
- Do not include full code. Do not include tests beyond `{{PLAN_TESTING}}`.
- Do not add features. The spec is the ceiling.
