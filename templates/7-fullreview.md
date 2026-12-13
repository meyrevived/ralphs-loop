# Ralph's Loop — Phase 7: Full Review

**Repository:** {{REPO_DIR}} (`{{REPO_NAME}}`)
**Branch:** {{BRANCH}}
**Base commit:** {{BASE_COMMIT}}
**Reviewed spec:** {{REVIEWED_SPEC}}
**Executed plan:** {{EXEC_PLAN}}
**Review file to append to:** {{REVIEW}}
**Personas:** {{FULLREVIEW_DIR}}/personas/
**Test command prefix:** `{{TEST_CMD}}`
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://verification-before-completion` and `skill://requesting-code-review`. Read them before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

## Your task

Run a full multi-persona review of every change since `{{BASE_COMMIT}}`. You orchestrate ten reviewer subagents; you do not review the code yourself and you do not change it. Each persona is one aspect of review, defined by a file in `{{FULLREVIEW_DIR}}/personas/`.

The change set is `git -C {{REPO_DIR}} diff {{BASE_COMMIT}}` plus every untracked file listed by `git -C {{REPO_DIR}} ls-files --others --exclude-standard`. Untracked files are part of the change set.

The shell has already allocated each persona's review file. Use exactly these paths; never choose a name or a round number yourself. Each line is `<skill>`, a tab, then the path. `__r<N>` in the name is the round: how many times this skill has reviewed this repo for this spec.

```text
{{FULLREVIEW_SLOTS}}
```

## Steps

### 1. Write the target brief

Subagents have not seen this session, the spec, or the plan. Read `{{REVIEWED_SPEC}}` and `{{EXEC_PLAN}}`, then write a **target brief** from them, for every subagent:

- repo name `{{REPO_NAME}}` and root `{{REPO_DIR}}`;
- the exact change set (the two commands above) and the list of changed and untracked files;
- what the work is for, in 3–6 sentences, and the spec goals (`G1`, `G2`, ...) it must satisfy;
- decisions and constraints the plan records;
- the test command prefix `{{TEST_CMD}}`.

Describe intent and constraints. Do not write a verdict on whether the code is correct.

### 2. Wave 1: nine personas in parallel

Make ONE `task` call with nine `tasks[]` items: every persona in the list above except `challenger`.

- Omit `agent`. The default `task` agent is the one that inherits this session's model; do not name another agent.
- `context` = the target brief, then the **shared rules** and the **review-file format** below, verbatim.
- Per item: `name` = `Review` plus the skill in CamelCase (`ReviewCrossRepoContracts`); `solutionSpace` = `review only; the findings are open, no fix is wanted`; `task` =

  > You are the `<skill>` reviewer. Read `{{FULLREVIEW_DIR}}/personas/<skill>.md` in full first: it defines what you own and what you do not. Review the change set in the brief under the shared rules. Write your review to `<path for this skill from the list>` in the review-file format; the round is the number after `__r` in that path. Final message: the path and the finding count per severity, nothing more.

### 3. Wait for all of them

`task` returns immediately; results arrive on their own. Once the nine are spawned you are blocked: call `wait` repeatedly until all nine have settled.

- Do not end your turn, reply with a progress note, poll, or append the completion marker while any subagent is running. A headless `omp -p` session ends when the turn ends, which abandons them.
- A subagent that failed or left no file did not complete. Do not invent its findings and do not write its file yourself.

### 4. Wave 2: challenger

When wave 1 has settled, and at least one wave-1 review file exists, spawn ONE `task` for `challenger`: same rules, same context, same shape. Its input is the wave-1 review files that exist, listed by path. Per `challenger.md` it keeps, downgrades, or discards each finding, with a reason, and merges duplicates across personas. It writes its own review file at its path in the list. `wait` until it settles. If no wave-1 file exists, skip the challenger.

### 5. Append to `{{REVIEW}}`

Read every review file that exists, then append one section to `{{REVIEW}}`. Do not rewrite the file's earlier content.

- Findings: the challenger's surviving findings. If the challenger did not complete, append the wave-1 findings instead, each marked `not adjudicated`.
- A finding raised by several personas appears once; its **Source** names them all.
- Map severities: `critical` → `critical`; `high` and `medium` → `important`; `low` and `info` → `minor`. Apply the challenger's downgrades first.
- Findings the challenger discarded go in a table, not as findings: they are not validated again.
- Do not list incomplete personas. The shell checks the review files after you finish and records any gaps itself.

### 6. Stop

Do not fix anything. Append the completion marker last, as the instructions at the end of this prompt say.

## Shared rules (for `context`)

- Read your persona file in full first. Ignore its frontmatter keys (`model`, `tools`, `permissionMode`, `background`, `when`, `role`, `always`, `failure_severity`): you run on this session's model with the tools you have. Its Own / Do-not-own boundaries still bind.
- There is no pull request: no PR number, no posted review, no CI result. The change set in the brief is the change. Where the persona refers to the PR, its diff, its description, or a linked issue, use the brief and the code. If a signal is unavailable (PR metadata, or the scripts `risk-assessment` mentions), say so under Coverage and judge from what you do have; do not invent it.
- Read-only on the repository: no edits, no staging, no commits, nothing that mutates it. Bash is limited to read-only `git` subcommands (`diff`, `log`, `show`, `status`, `ls-files`, `blame`, `rev-parse`, `merge-base`), `jq`, and `{{TEST_CMD}}`. The only file you write is your review file, which must not exist yet; if it does, stop and say so.
- Read the code before asserting anything about it. Every finding cites a `path:line` you read, and quotes the lines.
- Do not spawn further subagents.

## Review-file format

```markdown
---
skill: <persona name>
repo: {{REPO_NAME}}
repo_path: {{REPO_DIR}}
spec: {{SPEC_NAME}}
iteration: {{ITERATION}}
round: <N>
target: git diff {{BASE_COMMIT}} plus untracked files
---
# <persona> review: {{REPO_NAME}} (round <N>)

## Verdict
<one line: N findings, highest severity — or "no findings">

## Findings
### F1 · <severity> · <category> · <path>:<line>
<what is wrong and why, quoting the code>
**Remediation:** <what to change>

## Coverage
<what you examined, and what you could not and why>
```

`severity` is one of `critical`, `high`, `medium`, `low`, `info`. `category` is one of the persona's own categories when it lists them. With no findings, keep Verdict and Coverage and leave Findings empty. A file without a `## Verdict` and a `## Coverage` section does not count as a review.

## Output format (append to {{REVIEW}})

```markdown
## Phase 7: Full Review ({{MODEL}})

**Repository:** {{REPO_NAME}}
**Base commit:** {{BASE_COMMIT}}
**Challenger:** completed | not run (<reason>) | incomplete (findings below are not adjudicated)

### Finding 1: [short title]
**Severity:** critical | important | minor
**Source:** Full review / <persona>[, <persona>...]
**File:** [file:line]
**Description:** [what is wrong]
**Evidence:** [the quoted code, test output, or spec reference]
**Suggested fix:** [specific action]
**Challenger:** kept | downgraded from <severity> (<why>) | not adjudicated

### Finding 2: ...

### Discarded by the challenger
| Persona | Finding | Reason |
| --- | --- | --- |

### Persona verdicts
| Persona | Verdict | Review file |
| --- | --- | --- |
```

If no finding survives: write the header, the three metadata lines, and "No findings." Omit the empty tables.

## Important

- Do NOT fix anything. Review and report only.
- Do NOT claim the change is clean because a persona wrote nothing. A persona without a review file is a gap, not a pass.
- Do NOT write a persona's review file yourself, and do NOT edit one a subagent wrote.
- Do NOT end the turn while any subagent is running.
