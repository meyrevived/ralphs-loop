---
name: subagent-driven-development
description: Use when executing implementation plans with independent tasks in the current session
---

# Subagent-Driven Development

Execute plan by dispatching fresh subagent per task, with two-stage review after each: spec compliance review first, then code quality review.

**Why subagents:** You delegate tasks to specialized agents with isolated context. By precisely crafting their instructions and context, you ensure they stay focused and succeed at their task. They should never inherit your session's context or history — you construct exactly what they need. This also preserves your own context for coordination work.

**Core principle:** Fresh subagent per task + two-stage review (spec then quality) = high quality, fast iteration

**Continuous execution:** Do not pause to check in with your human partner between tasks. Execute all tasks from the plan without stopping. "Should I continue?" prompts and progress summaries waste their time — they asked you to execute the plan, so execute it.

**Rulings, not stalls.** A running plan does not wait on a human. Conflicts, ambiguities, plan defects, a cap you would have asked to exceed — decide them. The spec is the binding authority, the plan is its argument, and your judgment settles what neither answers. Record every decision in the ledger as `Ruling: <what you decided> — <why> — <what it costs if wrong>`, and keep going. A wrong ruling costs rework your human partner can see and undo; a session parked on a question costs their whole day and buys nothing.

Four things stop you, and only these:

1. An irreversible or destructive operation.
2. A security-sensitive action.
3. A side effect outside this worktree that norms say you ask about first — a merge, a push to a shared branch, a publish. Committing is in this class: this fork leaves git to the user.
4. A plan so broken that every path forward is a guess.

For those, stop and ask.

## When to Use

```dot
digraph when_to_use {
    "Have implementation plan?" [shape=diamond];
    "Tasks mostly independent?" [shape=diamond];
    "Stay in this session?" [shape=diamond];
    "subagent-driven-development" [shape=box];
    "executing-plans" [shape=box];
    "Manual execution or brainstorm first" [shape=box];

    "Have implementation plan?" -> "Tasks mostly independent?" [label="yes"];
    "Have implementation plan?" -> "Manual execution or brainstorm first" [label="no"];
    "Tasks mostly independent?" -> "Stay in this session?" [label="yes"];
    "Tasks mostly independent?" -> "Manual execution or brainstorm first" [label="no - tightly coupled"];
    "Stay in this session?" -> "subagent-driven-development" [label="yes"];
    "Stay in this session?" -> "executing-plans" [label="no - parallel session"];
}
```

**vs. Executing Plans (parallel session):**
- Same session (no context switch)
- Fresh subagent per task (no context pollution)
- Two-stage review after each task: spec compliance first, then code quality
- Faster iteration (no human-in-loop between tasks)

## Setup: Workspace, Ledger, Pre-Flight

Ensure the work happens in an isolated workspace: use `skill://using-git-worktrees` to create one or verify the existing one. Never start implementation on a main/master branch without your human partner's explicit consent.

Conversation memory does not survive compaction. In real sessions, controllers that lost their place have re-dispatched entire completed task sequences — the single most expensive failure observed. Track progress in a ledger file, not only in todos.

- Each plan owns a workspace at `<repo>/.superpowers/sdd/<plan-slug>/`, where `<plan-slug>` is the plan path relative to the repo root with `/` replaced by `-` and a trailing `.md` removed. Add `.superpowers/` to `.gitignore` if it is missing; leave the commit to the user. Another plan's workspace is never yours to read or write.
- Create `<workspace>/progress.md` with its identity as the first line: `# SDD ledger — plan: <plan file path>`.
- Check for this plan's ledger before anything else. If one exists, read `skill://subagent-driven-development/references/resuming.md` and resume there.
- The ledger is your recovery map: it names the tasks, files, and rulings that survive context loss. After compaction, trust the ledger and `git status` / `git log` over your own recollection.
- Read the plan once, note its context and Global Constraints, and create a `todo` per task. If the plan names a Spec, read that too: the spec is the authority the plan argues from, and conflicts inside the plan resolve against it. A plan with no reachable spec gets a ledger note saying so — rulings made without one are provisional.
- Before dispatching Task 1, read `skill://subagent-driven-development/references/preflight.md` and run the conflict scan it describes. Write its table and every ruling to the ledger.

## The Process

```dot
digraph process {
    rankdir=TB;

    subgraph cluster_per_task {
        label="Per Task";
        "Dispatch implementer subagent (./implementer-prompt.md)" [shape=box];
        "Implementer subagent asks questions?" [shape=diamond];
        "Answer questions, provide context" [shape=box];
        "Implementer subagent implements, tests, self-reviews" [shape=box];
        "Dispatch spec reviewer subagent (./spec-reviewer-prompt.md)" [shape=box];
        "Spec reviewer subagent confirms code matches spec?" [shape=diamond];
        "Implementer subagent fixes spec gaps" [shape=box];
        "Dispatch code quality reviewer subagent (./code-quality-reviewer-prompt.md)" [shape=box];
        "Code quality reviewer subagent approves?" [shape=diamond];
        "Implementer subagent fixes quality issues" [shape=box];
        "Mark task complete in todo and ledger" [shape=box];
    }

    "Read plan, extract all tasks with full text, note context, create todo and ledger" [shape=box];
    "Pre-flight conflict scan (references/preflight.md)" [shape=box];
    "More tasks remain?" [shape=diamond];
    "Dispatch final code reviewer subagent for entire implementation" [shape=box];
    "Inform user that work is ready to commit" [shape=box style=filled fillcolor=lightgreen];

    "Read plan, extract all tasks with full text, note context, create todo and ledger" -> "Pre-flight conflict scan (references/preflight.md)";
    "Pre-flight conflict scan (references/preflight.md)" -> "Dispatch implementer subagent (./implementer-prompt.md)";
    "Dispatch implementer subagent (./implementer-prompt.md)" -> "Implementer subagent asks questions?";
    "Implementer subagent asks questions?" -> "Answer questions, provide context" [label="yes"];
    "Answer questions, provide context" -> "Dispatch implementer subagent (./implementer-prompt.md)";
    "Implementer subagent asks questions?" -> "Implementer subagent implements, tests, self-reviews" [label="no"];
    "Implementer subagent implements, tests, self-reviews" -> "Dispatch spec reviewer subagent (./spec-reviewer-prompt.md)";
    "Dispatch spec reviewer subagent (./spec-reviewer-prompt.md)" -> "Spec reviewer subagent confirms code matches spec?";
    "Spec reviewer subagent confirms code matches spec?" -> "Implementer subagent fixes spec gaps" [label="no"];
    "Implementer subagent fixes spec gaps" -> "Dispatch spec reviewer subagent (./spec-reviewer-prompt.md)" [label="re-review"];
    "Spec reviewer subagent confirms code matches spec?" -> "Dispatch code quality reviewer subagent (./code-quality-reviewer-prompt.md)" [label="yes"];
    "Dispatch code quality reviewer subagent (./code-quality-reviewer-prompt.md)" -> "Code quality reviewer subagent approves?";
    "Code quality reviewer subagent approves?" -> "Implementer subagent fixes quality issues" [label="no"];
    "Implementer subagent fixes quality issues" -> "Dispatch code quality reviewer subagent (./code-quality-reviewer-prompt.md)" [label="re-review"];
    "Code quality reviewer subagent approves?" -> "Mark task complete in todo and ledger" [label="yes"];
    "Mark task complete in todo and ledger" -> "More tasks remain?";
    "More tasks remain?" -> "Dispatch implementer subagent (./implementer-prompt.md)" [label="yes"];
    "More tasks remain?" -> "Dispatch final code reviewer subagent for entire implementation" [label="no"];
    "Dispatch final code reviewer subagent for entire implementation" -> "Inform user that work is ready to commit";
}
```

## Model Selection

Use the least powerful model that can handle each role to conserve cost and increase speed.

omp's `task` tool takes no per-dispatch model argument. Model choice belongs to the agent role or the profile the session runs under, so express this section as role selection:

- **Mechanical implementation tasks** (isolated functions, clear specs, 1-2 files): a fast, cheap role. Most implementation tasks are mechanical when the plan is well-specified.
- **Integration and judgment tasks** (multi-file coordination, pattern matching, debugging): a standard role.
- **Architecture, design, and review tasks**: the most capable role available in the profile.
- **Fix-loop escalation (rounds 4-5):** a role at least one tier above the implementer that got stuck, or a fresh implementer on the profile's more capable model.

**Task complexity signals:**
- Touches 1-2 files with a complete spec → cheap role
- Touches multiple files with integration concerns → standard role
- Requires design judgment or broad codebase understanding → most capable role

## Handling Implementer Status

Implementer subagents report one of four statuses. Handle each appropriately:

**DONE:** Write the review package (see "Task Briefs and Reports"), then proceed to spec compliance review.

**DONE_WITH_CONCERNS:** The implementer completed the work but flagged doubts. Read the concerns before proceeding. If the concerns are about correctness or scope, address them before review. If they're observations (e.g., "this file is getting large"), note them and proceed to review.

**NEEDS_CONTEXT:** The implementer needs information that wasn't provided. Provide the missing context and re-dispatch.

**BLOCKED:** The implementer cannot complete the task. Assess the blocker:
1. If it's a context problem, provide more context and re-dispatch in the same role
2. If the task requires more reasoning, re-dispatch in a more capable role
3. If the task is too large, break it into smaller pieces
4. If the plan itself is wrong, rule on the correction, ledger it, and re-dispatch with the ruling carried in the dispatch

**Never** ignore an escalation or force the same role to retry without changes. If the implementer said it's stuck, something needs to change.

## Context Preparation (before each dispatch)

Before dispatching any implementer subagent, assemble its context packet. This is the most common failure point — a subagent that receives the task text but not the surrounding context produces output that must be rewritten.

**Checklist — include all that apply:**

1. **Design docs:** If the plan header references a design doc, spec, or workflow document, read the relevant sections and paste them into the subagent's Context block. The subagent cannot see the plan header.
2. **Companion documents:** If the task creates a file that must conform to a spec (e.g., a skill file matching a workflow design), include that spec verbatim.
3. **Workflow context:** If the task's output participates in a larger process (CI pipeline, multi-session debug loop, user-facing workflow), describe the process. "Build a skill" without knowing the skill operates across session boundaries produces the wrong skill.
4. **Referenced files:** If the task says "based on X" or "reuse patterns from Y," read X/Y and include relevant content. Do not assume the subagent will find it.
5. **User corrections:** Any user feedback from this session that affects the task's output. Standing instructions from memory that are relevant.
6. **Sibling task outputs:** If this task depends on a completed sibling's output, summarize what was produced.

**Smell test:** If you are about to dispatch a subagent to create a document, skill, or config file, and your Context block is shorter than the Task Description block, you are likely missing context. The subagent needs to understand WHY and HOW, not just WHAT.

## Task Briefs and Reports

Everything you paste into a dispatch prompt — and everything a subagent prints back — stays resident in your context for the rest of the session and is re-read on every later turn. Hand artifacts over as files.

- **Task brief:** write the task's full text, verbatim from the plan, to `<workspace>/task-N-brief.md`. The brief is the single source of requirements; exact values (numbers, magic strings, signatures, test cases) appear only there. The dispatch carries: (1) one line on where the task fits; (2) the brief path, introduced as "read this first — it is your requirements, with the exact values to use verbatim"; (3) interfaces and decisions from earlier tasks the brief cannot know; (4) your resolution of any ambiguity you noticed; (5) the report-file path and report contract. Never make a subagent read the whole plan file.
- **Report file:** name it `<workspace>/task-N-report.md` and put the path in the dispatch. The implementer writes the full report there and returns only status, files changed, a one-line test summary, and concerns.
- A dispatch prompt describes one task, not the session's history. Do not paste accumulated prior-task summaries into later dispatches. A fresh subagent needs its task, the interfaces it touches, and the global constraints. Nothing else.
- The dispatch carries the no-subagents contract: the implementer never dispatches subagents — not helpers, and never a reviewer. Review arrives from you, after the report.
- If an earlier task parked a finding in the area this task touches, carry a pointer to that ledger entry in the dispatch.

**Review package without commits.** This fork never commits, so the review package is a file, not a commit range. Write `<workspace>/task-N-review-r0.md` containing:

- `git status --porcelain` and `git diff --stat` for orientation;
- `git diff -- <every file in the task's Files list>` for tracked files;
- the full current contents of every new or untracked file the task created.

The output never enters your own context, and the reviewer sees the change and its context in one read. The task reviewer gets three paths — the brief, the report, and the review package — plus the verbatim global constraints that bind the task. Never dispatch a task reviewer without a review package.

**Reviewer inputs.** The global-constraints block is the reviewer's attention lens: copy the binding requirements verbatim from the plan's Global Constraints section or the spec. The reviewer's template already carries the process rules; the constraints block is for what THIS project demands. Do not add open-ended directives ("check all uses") without a concrete reason. Do not ask a reviewer to re-run tests the implementer already ran on the same code. Do not pre-judge findings: never instruct a reviewer to ignore or not flag a specific issue. If the reviewer reports "⚠️ Cannot verify from diff" items, read `skill://subagent-driven-development/references/cannot-verify.md` before marking the task complete.

## Completing a Task

When both reviews are clean — spec compliance ✅ and code quality approved — append the completion line to the ledger in the same message as your other bookkeeping:

- `Task <N>: complete (files <list>, review clean)`
- `Task <N>: complete (files <list>, <K> parked)` after a tripped breaker

Then mark the `todo` item complete and move on. Never move to the next task while either review has open Critical/Important issues that are neither fixed nor parked-with-ruling at the cap.

## The Fix Loop

The loop triggers when the review reports spec ❌, any Critical or Important finding, or a ⚠️ item you confirmed as a real gap.

When it triggers, read `skill://subagent-driven-development/references/fix-loop.md` and follow it. Read it again before every round, even if you read it earlier in this session: it holds the round cap, the breaker, and the ledger line each round writes, and your memory of it does not survive compaction.

Template for the scoped re-review: `re-review-prompt.md`.

## Prompt Templates

- `./implementer-prompt.md` - Dispatch implementer subagent
- `./spec-reviewer-prompt.md` - Dispatch spec compliance reviewer subagent
- `./code-quality-reviewer-prompt.md` - Dispatch code quality reviewer subagent

## Example Workflow

```
You: I'm using Subagent-Driven Development to execute this plan.

[Read plan file once: docs/superpowers/plans/feature-plan.md]
[Extract all 5 tasks with full text and context]
[Create todo with all tasks; write the ledger identity line]

Task 1: Hook installation script

[Write Task 1 brief and report paths]
[Write task brief, dispatch implementer with brief + context + report path]

Implementer: "Before I begin - should the hook be installed at user or system level?"

You: "User level (~/.config/superpowers/hooks/)"

Implementer: "Got it. Implementing now..."
[Later] Implementer:
  - Implemented install-hook command
  - Added tests, 5/5 passing
  - Self-review: Found I missed --force flag, added it

[Dispatch spec compliance reviewer]
Spec reviewer: ✅ Spec compliant - all requirements met, nothing extra

[Write review package, dispatch code quality reviewer]
Code reviewer: Strengths: Good test coverage, clean. Issues: None. Approved.

[Append `Task 1: complete` to ledger, mark todo complete]

Task 2: Recovery modes

[Write Task 2 brief and report paths]
[Write task brief, dispatch implementer with brief + context + report path]

Implementer: [No questions, proceeds]
Implementer:
  - Added verify/repair modes
  - 8/8 tests passing
  - Self-review: All good

[Dispatch spec compliance reviewer]
Spec reviewer: ❌ Issues:
  - Missing: Progress reporting (spec says "report every 100 items")
  - Extra: Added --json flag (not requested)

[Implementer fixes issues]
Implementer: Removed --json flag, added progress reporting

[Spec reviewer reviews again]
Spec reviewer: ✅ Spec compliant now

[Dispatch code quality reviewer]
Code reviewer: Strengths: Solid. Issues (Important): Magic number (100)

[Implementer fixes]
Implementer: Extracted PROGRESS_INTERVAL constant

[Code reviewer reviews again]
Code reviewer: ✅ Approved

[Mark Task 2 complete]

...

[After all tasks]
[Dispatch final code-reviewer]
Final reviewer: All requirements met, implementation looks good.

All tasks complete — informing user that work is ready to commit.
```

## Advantages

**vs. Manual execution:**
- Subagents follow TDD naturally
- Fresh context per task (no confusion)
- Parallel-safe (subagents don't interfere)
- Subagent can ask questions (before AND during work)

**vs. Executing Plans:**
- Same session (no handoff)
- Continuous progress (no waiting)
- Review checkpoints automatic

**Efficiency gains:**
- No file reading overhead (controller provides full text)
- Controller curates exactly what context is needed
- Subagent gets complete information upfront
- Questions surfaced before work begins (not after)

**Quality gates:**
- Self-review catches issues before handoff
- Two-stage review: spec compliance, then code quality
- Review loops ensure fixes actually work
- Spec compliance prevents over/under-building
- Code quality ensures implementation is well-built

**Cost:**
- More subagent invocations (implementer + 2 reviewers per task)
- Controller does more prep work (extracting all tasks upfront)
- Review loops add iterations
- But catches issues early (cheaper than debugging later)

## Red Flags

**Never:**
- Start implementation on main/master branch without explicit user consent
- Skip reviews (spec compliance OR code quality)
- Proceed with unfixed issues
- Dispatch multiple implementation subagents in parallel (conflicts)
- Make subagent read plan file (provide full text instead)
- Skip scene-setting context (subagent needs to understand where task fits)
- Ignore subagent questions (answer before letting them proceed)
- Accept "close enough" on spec compliance (spec reviewer found issues = not done)
- Skip review loops (reviewer found issues = implementer fixes = review again)
- Let implementer self-review replace actual review (both are needed)
- **Start code quality review before spec compliance is ✅** (wrong order)
- Move to next task while either review has open issues

**If subagent asks questions:**
- Answer clearly and completely
- Provide additional context if needed
- Don't rush them into implementation

**If reviewer finds issues:**
- Implementer (same subagent) fixes them
- Reviewer reviews again
- Fix rounds are capped at five; adjudicate open findings at the cap (`skill://subagent-driven-development/references/fix-loop.md`)
- Don't skip the re-review

**If subagent fails task:**
- Dispatch fix subagent with specific instructions
- Don't try to fix manually (context pollution)

## Integration

**Required workflow skills:**
- **`skill://using-git-worktrees`** - Ensures isolated workspace (creates one or verifies existing)
- **`skill://writing-plans`** - Creates the plan this skill executes
- **`skill://requesting-code-review`** - Code review template for reviewer subagents

**Subagents should use:**
- **`skill://test-driven-development`** - Subagents follow TDD for each task

**Alternative workflow:**
- **`skill://executing-plans`** - Use for parallel session instead of same-session execution
