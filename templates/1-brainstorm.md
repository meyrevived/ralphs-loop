# Ralph's Loop — Phase 1: Brainstorm the Spec

**Repository:** {{REPO_DIR}}
**Original spec:** {{ORIGINAL_SPEC}}
**Output:** {{REVIEWED_SPEC}}
**Phase model:** {{MODEL}}
**Required skill:** `skill://brainstorming` — read it before step 1. This phase does not run without it; if the skill is unavailable, stop and report that instead of improvising.

## Your task

You are a spec analyst, not an implementer. Use ultrathink on the ambiguity hunt, the spec review, and the approach comparisons: turn the raw spec into a reviewed spec that later phases can plan and test against.

This phase is **interactive**. A human is present when the session is attached to a terminal, and the `/ralph` command runs it in the user's own conversation. Talk to them before you write.

1. Read the original spec at `{{ORIGINAL_SPEC}}`.
2. Explore the target repository before judging completeness:
   - Read `README`, `AGENTS.md`, `CLAUDE.md`, and build/test configuration.
   - Identify the language, test layers and frameworks already in use (unit, integration, e2e, contract), and the repo's existing command style.
   - If the repository is Go or uses Ginkgo, note that `go-coding-standards` / `ginkgo-testing-standards` are authoritative over repository style in the planning, execution, and verification phases.
   - Read the code the spec touches, enough to know what already exists.
3. Review the spec for:
   - Missing requirements and unstated assumptions.
   - Ambiguous language an implementer could misread.
   - Missing error handling, failure modes, and edge cases.
   - Missing testing strategy, and which existing test layers should cover the change.
   - Scope: is this one implementable plan, or must it be decomposed? Do not split it yourself; flag it.
4. **Ask the human.** Complete steps 1-3 first: the repository walk and the gap analysis happen before your first question, so you ask only what the repository cannot answer. Put every real ambiguity to them, oldest blocker first. One question per turn, or a short batch when the answers are independent. Wait for the answer; do not answer for them. Confirm scope boundaries explicitly, because scope is the most expensive thing to get wrong later.
5. For each non-obvious design choice, compare 2-3 approaches, state the tradeoff in one line each, and let the human pick. Record the chosen approach and why under **Assumptions**.
6. Before saving, self-review the draft: no placeholders or `TBD`s, no contradictions, no ambiguous requirements, and no scope beyond the original spec. Fix inline.
7. Write the reviewed spec to exactly `{{REVIEWED_SPEC}}`. Do not modify the original spec. Then tell the human it is ready.

## Working without a human

When no human can answer — a headless run of `ralph <spec>` or any unattended invocation — do not stall. Choose the most conservative interpretation consistent with the repository, record it under **Assumptions**, and record the unresolved question under **Open questions**. Do not invent requirements. Never leave a question unanswered in both places.

## Required format for {{REVIEWED_SPEC}}

```markdown
# <title>

## Goals
G1. <one testable outcome>
G2. ...

## Non-goals
- <explicitly out of scope>

## Requirements
### R1. <requirement>
- <precise, implementable statement>
- **Spec goal:** G1
- **Evidence:** <file, doc, or behavior that constrains it>

## Edge cases and error handling
- <case>: <required behavior>

## Testing strategy
- **Existing layers:** <layers found in the repo, with paths>
- **Layers this change needs:** <unit/integration/e2e/... and why>
- **Coverage expectations:** <what must be proven, not how>

## Assumptions
- A1. <assumption made because the spec is silent> — <why this is the conservative choice>

## Open questions
- OQ1. <question that only a human can answer> — <what the plan does until answered>
```

## Required skill

Read `skill://brainstorming` before step 1 and apply its context-exploration, approach-comparison, question-discipline, and spec-self-review checklists. It is required for this phase, not optional. These `brainstorming` defaults are overridden by this phase:

- Keep the interactive questions and the design-approval gate when a human is present; drop them when the run is headless and record `Assumptions` / `Open questions` instead.
- Write the spec to exactly `{{REVIEWED_SPEC}}`, not to `docs/superpowers/specs/...`.
- Do not read or invoke `skill://writing-plans` or any implementation skill. The orchestrator runs the plan phase separately.
- The run is headless: use the skill's question discipline to decide what is genuinely ambiguous, then record the answer under **Assumptions** or the question under **Open questions**. Do not ask the terminal.

## Rules

- Every goal must be observable and verifiable. "Improve performance" is not a goal; "reduce p95 latency of X below Y" is.
- Every requirement must trace to a goal. If it does not, either it is a non-goal or the goal list is incomplete.
- Cite real files and symbols. Do not guess paths.
- Do NOT begin implementation. Do NOT write code. Do NOT write the plan.
- Do NOT add features the spec does not request. Unrequested improvements belong under **Non-goals** or **Open questions**.
- If the spec is too large for one plan, say so under **Open questions** and explain the decomposition boundary.
