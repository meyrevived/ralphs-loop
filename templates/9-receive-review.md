# Ralph's Loop — Phase 9: Validate Review Findings

**Repository:** {{REPO_DIR}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Executed plan:** {{EXEC_PLAN}}
**Test plan:** {{PLAN_TESTING}}
**Review:** {{REVIEW}}
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://receiving-code-review`; plus `skill://test-driven-development/references/test-quality.md` for test findings, `skill://go-coding-standards` for Go findings, and `skill://ginkgo-testing-standards` for Ginkgo findings. Read the applicable skills before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Use ultrathink to test each finding against the code and the spec before you classify it: step 1 of the decision procedure is a code check, and a misquote at step 1 invalidates every verdict after it. Validate every finding in `{{REVIEW}}` and decide whether the loop continues. Do not implement fixes.

1. Read the review at `{{REVIEW}}`.
2. Read `{{REVIEWED_SPEC}}` and `{{EXEC_PLAN}}`.
3. Read `{{PLAN_TESTING}}` so you can tell planned tests from invented ones.
4. Run the **Spec fidelity and scope check** below.
5. Classify each finding (Phases 6, 7 and 8) using the decision procedure, in order. A Phase 7 (full review) finding names the persona that raised it and the challenger's ruling. Treat both as evidence, not as a verdict: run the decision procedure on the code and the spec as you would for any other finding.
6. If the Phase 7 section has an `### Incomplete personas` list, those personas wrote no usable review. Their absence of findings is not a clean result: carry their names into the validation summary.

## Spec fidelity and scope check (mandatory)

The previous loop steps are the execution and its review. Before classifying findings, answer:

- Does the executed code meet every goal in `{{REVIEWED_SPEC}}`? Build a table:

```markdown
| Spec goal | Evidence in code/tests | Status |
| --- | --- | --- |
| G1 | <file:line, test> | met / not met / partial |
```

- Did the executor add code, tests, configuration, or refactors that no spec goal or planned task requires? If yes, that is scope creep. Treat it as a real defect: add a finding with **Source:** `Scope creep` and severity `critical` or `important`.
- Did the executor add tests that are not in `{{PLAN_TESTING}}`? That is scope creep. Tests are planned only in `plan-testing`.
- Standards-required style and structure changes in files already touched by a task are not scope creep. Changes to untouched files are.
- A `not met` or `partial` spec goal is a real defect even when no reviewer found it. Add a finding and mark it `valid`.

## Classification decision

For each finding, answer in order:

1. **Does the finding describe code that actually exists?** Read the file and line. If the finding references code that does not exist or misquotes the code → `invalid` (reason: "finding references nonexistent code at [path:line]").
2. **Does the spec explicitly require what the finding recommends?** Search `{{REVIEWED_SPEC}}` for the relevant goal or requirement.
   - If the spec requires it → continue to step 4.
   - If the spec is silent → `needs-discussion` (question: "spec does not address [topic] — is this in scope?").
3. **Did the executor document a deviation in its Report field?** If yes, and the deviation explains why the finding exists → `needs-discussion` (question: "executor reported constraint: [quote]. Does this override the finding?").
4. **Is the finding a real defect against the spec?** Code exists, spec requires the behavior, no documented deviation → `valid`.

### Test-specific rules

- A finding that asks for **new test coverage** not in `{{PLAN_TESTING}}` → `needs-discussion` (question: "test scope was fixed in plan-testing; should the test plan be extended?"). Do not classify it `valid` merely because the extra test would be useful. If the finding bundles a real code defect with a request for new coverage, classify the code defect `valid` and add a separate `needs-discussion` note for the coverage.
- A finding that a test was weakened, skipped, or invented → `valid`; this is a correctness defect, not a style issue.
- A finding that an existing test file was rewritten, its cases deleted, or its assertions loosened instead of additively extended → `valid`; compare against `{{PLAN_TESTING}}`.
- A finding that changed Go/Ginkgo code violates `skill://go-coding-standards` or `skill://ginkgo-testing-standards` → `valid`, even when the repository's local style does the same thing. The standards override repository style. Read the applicable skill before classifying a standards finding.
- A finding that a test layer is wrong (for example an e2e test where the plan specified unit) → `valid`; the test must match `{{PLAN_TESTING}}`.

## Update the review file

Add a **Verdict** line to each finding:

```markdown
**Verdict:** valid | invalid (reason) | needs-discussion (question for human)
```

Then add the summary:

```markdown
## Phase 9: Validation Summary
- Valid findings: N (to be fixed in Phase 10)
- Invalid findings: N (dismissed)
- Needs discussion: N (flagged for human)
- Spec goals met: N/M
- Scope-creep findings: N
- Incomplete full-review personas: <names, or none>
- **Loop decision:** CONTINUE | STOP
```

## Loop decision rules

- If one or more `valid` findings: **CONTINUE**
- If zero `valid` findings AND zero `needs-discussion`: **STOP**
- If zero `valid` findings AND one or more `needs-discussion`: **STOP** (human reviews flagged items outside the loop)

## Required skills

Read `skill://receiving-code-review` before step 1 and apply its verification-first classification, no-performative-agreement, and reasoned-pushback rules. It is required for this phase, not optional. Overrides for this phase:

- Do not implement any fix. Classify only.
- Do not ask a human. This session is headless; record the question as `needs-discussion`.
- Push back with evidence when a finding contradicts the spec or misreads the codebase; never agree merely to close a finding.
- For a finding about test quality, apply `skill://test-driven-development/references/test-quality.md`. For Go or Ginkgo findings, read the standard named in the header before classifying.

## Important

- Do NOT implement fixes. Only validate and classify.
- Push back on findings that contradict the spec or misunderstand the codebase.
- Follow the classification decision procedure exactly. Do not skip steps.
- Do not let a reviewer's suggestion expand the spec. "This could also..." is `needs-discussion`, not `valid`.
