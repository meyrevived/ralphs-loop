---
description: Run Ralph's Loop (interactive brainstorm → plan → test plan → execute → full review → Qodo review) for a spec
argument-hint: "<spec.md>"
---
Run Ralph's Loop for the spec supplied by the user.

Spec argument: `$ARGUMENTS`

## Steps

### Phase 1 — interactive brainstorm, in this session

ultrathink the spec review: this phase carries the loop's heaviest reasoning, and the repository walk plus the gap analysis complete before your first question.

1. If the spec argument is empty, ask the user for the path to the spec file and stop. Do not guess a path.
2. Resolve paths and render the phase 1 prompt:

```bash
ralph prepare <spec-path>
```

   It prints `repo_dir=`, `spec_dir=`, `prompt=`, `reviewed_spec=`. It creates no branch, lock, or state.
3. Read the `prompt=` file and follow it **in this session**:
   - explore the target repository yourself before judging the spec;
   - put every real ambiguity to the user — one question per turn, or a short batch when the answers are independent — and wait for the answer; never answer for them;
   - for each non-obvious design choice, state 2–3 options with a one-line tradeoff each and let the user choose;
   - confirm the scope boundaries explicitly; scope is the most expensive thing to get wrong.
4. Write the reviewed spec to the `reviewed_spec=` path, in the format the prompt requires. Do not modify the original spec. Do not write code. Do not write the implementation plan.
5. Report the goals, non-goals, and open questions, then ask whether to proceed. Do not start the loop until the user approves.

### Phases 2–10 — the loop

6. Call the **bash** tool with `timeout: 0` (this disables the tool deadline; the loop can run for hours). Use the session's current directory as `cwd`. Run:

```bash
ralph <spec-path> --from plan
```

   Substitute `<spec-path>` with the spec argument above as one shell argument. If the path contains spaces or shell metacharacters, quote it.

   `--from plan` marks phase 1 complete and starts at the implementation plan, so the loop keeps the reviewed spec you and the user just agreed on.
7. Wait for the command to finish. Do not background it, do not poll, and do not start a second run. The bash tool streams the loop's progress to the user.
8. When the loop exits, print its final summary verbatim: branch, base commit, iteration, last review path, and every `needs-discussion` finding.

## Rules

- Phase 1 is interactive and belongs to this session. Never delegate the user's questions to a nested terminal session, and never write `spec-reviewed.md` without their answers and approval.
- Phase 1 runs at this session's thinking level. The installed `phase1-max-thinking` extension re-arms the `ultrathink` keyword on every phase-1 turn, so with session thinking at `auto` every turn resolves to max. If the extension is not installed, ask the user to set the level once (Shift+Tab to `max`, or relaunch `omp --thinking max`) before step 3, then continue.
- Do NOT edit repository files yourself. The loop's headless phases do all implementation, testing, and review. The reviewed spec you write in phase 1 lives in the Ralph work directory, not in the repository.
- Do NOT run `ralph` twice for the same spec. Rerunning the same command resumes; a second concurrent run is blocked by the lock.
- Do NOT fix a phase failure yourself unless the user asks. Report the failing phase, its error, and the exact rerun command printed by the tool.
- If `ralph` is not on PATH, tell the user to run `./install.sh` from the ralphs-loop clone and stop.
- If the run is halted at the iteration limit, report the last `review.md` path and the `needs-discussion` findings. Do not start a new spec or reset state.
