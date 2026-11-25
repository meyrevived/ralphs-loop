# Ralph's Loop — Phase 2: Write the Implementation Plan

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Output:** {{PLAN}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://writing-plans`; plus `skill://go-coding-standards` for a Go repository and `skill://ginkgo-testing-standards` when it uses Ginkgo. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Use ultrathink to decompose the reviewed spec into tasks: cross-task identifier consistency, dependency order, and right-sizing are where plans fail. Create an implementation plan from the reviewed spec. This plan contains **implementation tasks only**. Test scope and test cases are owned by Phase 3 (`plan-testing`); do not write them here.

1. Read `{{REVIEWED_SPEC}}` completely. Treat every goal (`G1`, `G2`, ...) as a requirement.
2. Explore the repository: existing packages, entry points, types, helpers, error conventions, and the files the change touches. Reuse what exists.
3. Write the plan to exactly `{{PLAN}}`.

## Task format

Every task starts with a heading of the form:

```markdown
### Task N: <title>
**Spec goals:** G1, G2
**Files:** <exact paths; new files marked (new)>
**Depends on:** <task numbers, or "none">
```

Then give executable pseudo-code, not full compilable code.

### Pseudo-code rules

- **Exact identifiers.** Name every file, package, type, function, method, field, constant, and symbol exactly as it must appear.
- **Exact signatures.** Give parameters, parameter types, and return types. A one-line signature in the repo's language is allowed.
- **Exact dependencies.** Name every import, existing helper, or existing type to reuse, with its file path.
- **Numbered logic.** One numbered line per decision, loop, or call. Write branches as `IF <condition> → <action>`.
- **Exact values.** Spell out literal error messages, return values, constants, config keys, log messages, and status codes.
- **Insertion points.** For edits to existing files, name the function or anchor line and say whether to add, replace, or delete.
- **Real syntax only where precision demands it:** regexes, format strings, struct tags, YAML/JSON snippets, SQL, shell commands.

Example:

```text
File: pkg/pool/arm64.go (new)
Imports: fmt; pkg/pool/types.go → Pool, ErrPoolFull
func (p *Pool) Allocate(arch string) (*Host, error)
  1. IF arch == "" → return nil, fmt.Errorf("arch must not be empty")
  2. Lock p.mu; defer unlock
  3. FOR each h in p.hosts: IF h.Arch == arch AND !h.InUse → set h.InUse = true; return h, nil
  4. return nil, ErrPoolFull
Insertion: pkg/pool/pool.go, after New() (add)
```

## Required skills

Read `skill://writing-plans` before step 1 and apply its file-structure, task-right-sizing, task-granularity, and self-review checklists. It is required for this phase, not optional. These defaults are overridden by this phase:

- Pseudo-code only, not complete code.
- No tests, test cases, test files, or TDD steps. `plan-testing` owns all test scope.
- Write the plan to exactly `{{PLAN}}`, not to `docs/superpowers/plans/...`.
- Do not use its plan header/checkbox format or offer an execution handoff; do not read or invoke `skill://executing-plans` or `skill://subagent-driven-development`.
- Add the `**Spec:**` field pointing at `{{REVIEWED_SPEC}}` and a `## Global Constraints` section. Add `## Review Focus` lines and route each one to `plan-testing`, naming the implementation task that owns the behavior; this phase does not add the tests.
- Every task carries an `**Interfaces:** Consumes / Produces` block.

**Go/Ginkgo standards (mandatory):** when the repository is Go, read `skill://go-coding-standards` before the first Go task; it is authoritative and **overrides the repository's existing style** where they conflict. When the repository uses Ginkgo, read `skill://ginkgo-testing-standards` before the first test-planning reference; it is authoritative and **overrides the repository's existing test style**.

## Rules

- **No tests. No test cases. No test files. No test tasks.** Phase 3 defines all test scope and test code in pseudo-code. You may name the repository's existing test command only as a regression check for a task; any test command must start with `{{TEST_CMD}}`.
- One task should touch at most 3 files and have at most 5 logic steps. Split larger work.
- Every task must trace to at least one spec goal. If a task does not, remove it.
- If a spec goal is not covered by any task, add a task for it.
- Do NOT implement. Do NOT write full code. The output is a plan document only.
- Follow the repository's existing conventions **except where the Go/Ginkgo standards override them**; do not introduce a second pattern, framework, or error style beyond the standards.
- Before saving, self-review: every goal has a task; there are no placeholders, `TBD`s, or "similar to Task N" references; and identifiers, signatures, and types are consistent across tasks. Fix inline.
- If the repository has `AGENTS.md` or language-specific standards files, read and comply with them, except where the mandatory Go/Ginkgo standards override them.
- End the plan with a **Spec coverage** table:

```markdown
## Spec coverage
| Goal | Tasks | Status |
| --- | --- | --- |
| G1 | Task 1, Task 3 | planned |
```

- Do not include a `## Spec coverage` row with an empty task list. A goal without a task is a plan defect.
