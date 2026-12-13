# Ralph's Loop — Phase 8: Qodo Code Review

**Repository:** {{REPO_DIR}}
**Branch:** {{BRANCH}}
**Base commit:** {{BASE_COMMIT}}
**Iteration:** {{ITERATION}}
**Phase model:** {{MODEL}}
**Required skills:** `skill://verification-before-completion` and `skill://requesting-code-review`. Read them before step 1. This phase does not run without them; if one is unavailable, stop and report that instead of improvising.

**Preflight result:** {{QODO_PREFLIGHT}}
**Context file to write:** {{QODO_CONTEXT}}
**Failure marker:** {{QODO_ERROR}}

## Preflight

The shell already checked, before this session:

1. `qodo` is installed and authenticated (`qodo read whoami`).
2. Qodo exposes this repository to the logged-in account (`qodo codebase search-repos`).
3. `{{BASE_COMMIT}}` is on a remote-tracking branch, so Qodo can clone it.

Read `{{QODO_PREFLIGHT}}`. If it is missing or lacks `"supported": true`, write the reason to `{{QODO_ERROR}}` and stop.

## Your task

Run a Qodo review on every change since `{{BASE_COMMIT}}` and append the findings to `{{REVIEW}}`. The change set is `git diff {{BASE_COMMIT}}` plus every untracked file listed by `git ls-files --others --exclude-standard`. Untracked files are part of the change set.

1. Read `{{REVIEWED_SPEC}}` and `{{EXEC_PLAN}}`. The reviewer cannot see this session, so the context you attach must be self-contained.
2. Write the Qodo context file to exactly `{{QODO_CONTEXT}}`:

   ```json
   {
     "summary": "<2-3 sentences: what this change does and why, in user-visible terms>",
     "decisions": [
       "<a choice the implementation made and its rationale>",
       "<a constraint that explains why the code looks the way it does>"
     ]
   }
   ```

   - Do not write a verdict on whether the code is correct. Describe intent and decisions; let Qodo judge.
   - Do not include credentials or long prose. Lead with load-bearing intent.
   - Name the spec goals (`G1`, `G2`, ...) the change satisfies, so the reviewer can judge requirements coverage.
3. Run Qodo on the exact base commit in synchronous mode, capturing its JSON to a file:

   ```bash
   {{QODO_CAPTURE}} {{SPEC_DIR}}/iter-{{ITERATION}}/qodo-review.json --base {{BASE_COMMIT}} --context-file {{QODO_CONTEXT}} --json --deep --full
   ```

   - `--deep` is mandatory. Never pass `--fast`; this phase requires a thorough review. `--full`
     controls scope, not depth.
   - The wrapper redirects Qodo's stdout to `{{SPEC_DIR}}/iter-{{ITERATION}}/qodo-review.json`; do not add shell redirection, `tee`, pipes, or `rtk`.
   - Do **not** pass `--async`. Do not run `qodo review status`, and do not use `sleep` to wait.
   - Run it as one foreground bash call with `timeout: 0`. This phase's config disables bash auto-backgrounding; if the tool still returns a background job id, call the `wait` tool for that job immediately in this same turn.
   - Do not end your turn, reply with a progress note, or append the completion marker while the review is running. A headless `omp -p` session ends when the turn ends, which abandons the review.
   - Exit code `0` means the complete `{findings, meta}` document is in the capture file. Read it with `jq` (for example `jq -c '.findings[] | {title, severity, file, description, suggestion}' <path>`) or the `read` tool. Do not re-run the review to see truncated output.
   - Read `meta.coverage.complete` and `meta.analysis.mode`. If coverage is incomplete, say so.
   - If the result contains `finding_state`, read `finding_state.introduced` **and** `finding_state.still_open`. An empty `findings` array alone does not mean clean: append `still_open` findings too, and report `finding_state.complete` when false.
4. Append every finding to `{{REVIEW}}`.

## Required skills

Read these before step 1. They are required for this phase, not optional.

- `skill://verification-before-completion`: apply it. Read the capture file, report coverage and analysis mode exactly as recorded, and never claim a clean review when coverage is incomplete or the review failed.
- `skill://requesting-code-review`: apply its reviewer discipline — the context file describes intent, it does not argue the verdict; grade findings by their stated severity; do not suppress a finding you dislike.

## Output format (append to {{REVIEW}})

```markdown
## Phase 8: Qodo Review ({{MODEL}})

**Repository:** <owner/repo>
**Base commit:** <sha>
**Coverage:** complete | incomplete (<reason>)
**Analysis mode:** full | incremental | reused

### Finding 1: [short title from Qodo]
**Severity:** [from Qodo]
**File:** [file:line]
**Description:** [Qodo's finding]
**Qodo suggestion:** [Qodo's recommended fix]

### Finding 2: ...
```

If Qodo produces zero findings: append the section header and metadata with "No findings." Do not write an empty findings table.

## If Qodo fails

- `closed_preview`: the organization is not enrolled. Surface Qodo's `message` and `hint` verbatim; do not retry.
- Authentication, permission, rate-limit, or transport failure: record the exact error.
- Repository unsupported: the shell preflight should have caught it; record the message.

In every failure case:
1. Write the exact error (message, code, operation id if any) to `{{QODO_ERROR}}`.
2. Append a `## Phase 8: Qodo Review` section to `{{REVIEW}}` with `**Qodo failed:** <exact error>` and no invented findings.
3. Append the completion marker to `{{REVIEW}}` as your final action, so the shell can report the Qodo error instead of an unfinished-phase error.
4. Stop. The shell marks the phase failed and the user reruns after fixing the cause.

## Important

- Do NOT fix anything. Review and report only.
- Do NOT drop `--context-file` to make the review faster or to silence findings.
- Do NOT use `--async` or `qodo review status`; this phase runs exactly one synchronous review.
- Do NOT end the turn while the review command is running.
- Do NOT claim the change is clean when coverage is incomplete or the review failed.
