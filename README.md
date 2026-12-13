# Ralph's Loop

`/ralph <spec.md>` (or `ralph <spec.md>`) turns a spec into reviewed, tested code changes in a git repo. A deterministic shell state machine drives the loop; each phase is a headless omp session with a pinned model. Claude Opus 5 writes the implementation plan, GLM-5-3 executes, and the result is reviewed twice: by ten persona subagents (the full review) and by Qodo. Ralph never commits.

## 1. What it does

Ten phases. Every phase is a headless omp session with a pinned model; the shell state machine owns ordering, resume, locking, and the iteration limit.

| #   | Phase          | Model                         | Output                                                        |
| --- | -------------- | ----------------------------- | ------------------------------------------------------------- |
| 1   | brainstorm     | Inkling 2 Small (interactive) | `spec-reviewed.md` — goals, requirements, edge cases, tests   |
| 2   | plan           | Claude Opus 5                 | `plan.md` — implementation tasks only                         |
| 3   | plan-testing   | Inkling 2 Small               | `plan-testing.md` — test tasks; the only source of test scope |
| 4   | revise         | Inkling 2 Small               | `plan-revised.md` — merged, executor-ready tasks              |
| 5   | execute        | GLM-5-3                       | code + tests in the repo; Report fields in the plan           |
| 6   | verify         | Inkling 2 Small               | `iter-N/review.md` (per 3-task batch)                         |
| 7   | fullreview     | Inkling 2 Small + 10 subagents | appends the surviving full-review findings to `review.md`; per-persona files in `fullreview/` |
| 8   | qodo           | Inkling 2 Small               | appends Qodo findings to `review.md`; skipped if unsupported  |
| 9   | receive-review | Inkling 2 Small               | verdicts + `**Loop decision:** STOP\|CONTINUE`                |
| 10  | fix-plan       | Inkling 2 Small               | `iter-N/fix-plan.md` (next iteration's execution plan)        |

```
brainstorm → plan → plan-testing → revise → ┌─ execute → verify → fullreview → qodo → receive-review ─┐
                                             │                                                         │
                                             └── fix-plan ◄── CONTINUE                  STOP ──► complete
                                                   (iteration 9 + CONTINUE ──► halted)
```

**Test scope is fixed in `plan-testing`.** Implementation tasks in `plan.md` do not specify tests. `plan-testing` inspects the repository's real test layers (unit, integration, e2e, ...) and writes test tasks with exact cases in pseudo-code. It audits the existing tests that touch the changed code and plans **additive extensions** to those files when the new code adds cases (new table rows, `When`/`It` cases, parameterized cases, fixtures, or e2e scenarios), as well as new test files where no suite exists. `revise` copies those tasks into the executable plan; `execute` may not invent tests. No later phase may add test coverage: a fix may correct a provably wrong test, but new coverage requires a human decision and a new plan-testing pass.

**Spec fidelity gates.** `revise`, `verify`, and `fix-plan` must build a goal-by-goal table against `spec-reviewed.md`, prove each goal is met, and report scope creep. `verify` and `receive-review` also audit tests against `plan-testing` and flag invented, weakened, or wrong-layer tests.

### 1.1 Required `infra-superpowers` skills

Every phase prompt names the skills it must read under **Required skills** and states that the phase does not run without them. A missing skill stops the phase with an explicit error; the phase does not improvise. Each phase applies the compatible parts and overrides the rest:

| Phase | Required skills | Overridden |
|---|---|---|
| 1 brainstorm | `brainstorming` | `docs/superpowers/specs/` path, invoking `writing-plans`, questions in a headless run |
| 2 plan | `writing-plans`; `go-coding-standards` / `ginkgo-testing-standards` when applicable | complete code in every step, tests/TDD inside the plan, `docs/superpowers/plans/` path, execution handoff |
| 3 plan-testing | `test-driven-development` + `references/test-quality.md`; `ginkgo-testing-standards`; `go-coding-standards` | RED-GREEN order; this phase defines test scope |
| 4 revise | `writing-plans`; `go-coding-standards` / `ginkgo-testing-standards` when applicable | complete code, new tests, `docs/superpowers/plans/` path, execution handoff |
| 5 execute | `subagent-driven-development`, `test-driven-development`, `verification-before-completion`; `go-coding-standards` / `ginkgo-testing-standards` when applicable | RED-GREEN order, git worktrees, `.superpowers/` ledger and per-task reviewer subagents, asking a human, committing; one sequential implementer subagent per task, reviews deferred to phase 6 |
| 6 verify | `verification-before-completion`, `requesting-code-review`, `test-driven-development/references/test-quality.md`; the Go/Ginkgo standards when applicable | fixing anything; this phase verifies and reports |
| 7 fullreview | `verification-before-completion`, `requesting-code-review` | fixing, claiming a clean review from incomplete coverage |
| 8 qodo | `verification-before-completion`, `requesting-code-review` | fixing, claiming a clean review from incomplete coverage |
| 9 receive-review | `receiving-code-review`, `test-driven-development/references/test-quality.md`; the Go/Ginkgo standards when applicable | implementing fixes, asking a human |
| 10 fix-plan | `writing-plans`, `test-driven-development`; `go-coding-standards` / `ginkgo-testing-standards` when applicable | new test coverage, `docs/superpowers/plans/` path, execution handoff |

The plugin is installed in omp user scope as `infra-superpowers@konflux-infra-marketplace`:

```bash
omp plugin install infra-superpowers@konflux-infra-marketplace
omp plugin list          # confirm the version
omp skill list           # confirm the skills are visible
```

Marketplace plugins under `~/.omp/plugins` load by default in every session, including the headless `omp -p` phase sessions. No `claude-plugins` source or custom skills directory is involved. `--standards-dir` remains available as an explicit fallback for sessions started with skills or plugins disabled; with the plugin installed it is unnecessary.

### 1.2 Reasoning effort and delegation

omp magic keywords are standalone lowercase prose words. They are turn-scoped, so a template gets one per file: placement inside the file does not narrow the effect, and a word inside backticks or a code block does not fire at all.

- `ultrathink`: adds a hidden multi-step reasoning notice and, when thinking is `auto`, resolves the turn to the highest effort the model exposes (`max`, or the nearest level below it). Phases 2-4, 6, 9 and 10 run with `--thinking auto` so the keyword binds. Phase 1 runs with `auto` too, plus the `phase1-max-thinking` extension: `auto` re-resolves on every user turn, and a human answer carries no keyword, so the extension appends `ultrathink` to each phase-1 submission. Every turn then resolves to the model's ceiling while `auto` stays configured. `install.sh` links that extension into the agent directory, where omp discovers it in every session; it acts only on phase-1 prompts, never rewrites slash commands, and drops the phase-1 flag when `spec-reviewed.md` is written or `ralph ... --from plan` starts.
- `workflowz`: adds the deterministic subagent contract, and omp injects its notice **only** when `eval` and `task` are enabled. `plan-testing` enables both: the repository audit fans out to one worker per implementation task and one per testing layer, and the parent remains the only writer of `plan-testing.md`.

`execute` gets neither keyword. It dispatches one implementer subagent per task and never two at once, so `workflowz`'s parallel fan-out contract contradicts it. Extra reasoning budget works against literal compliance, and the subagent, not the parent, writes the code. Delegated work inherits the phase model but starts at the agent's own thinking level, so a worker is cheaper than its parent. `qodo` gets neither: the review must stay in the foreground turn of the session that started it, and a subagent would outlive the headless session that spawned it. `fullreview` gets neither keyword either: its session only dispatches the ten reviewers and waits for them, so the reasoning happens in the subagents, and the session must not end its turn while they run.

| Phase | `ultrathink` | `workflowz` | `--thinking` |
| --- | --- | --- | --- |
| 1 brainstorm | yes | no | `auto` |
| 2 plan | yes | no | `auto` |
| 3 plan-testing | yes | yes | `auto` |
| 4 revise | yes | no | `auto` |
| 5 execute | no | no | unset |
| 6 verify | yes | no | `auto` |
| 7 fullreview | no | no | unset |
| 8 qodo | no | no | unset |
| 9 receive-review | yes | no | `auto` |
| 10 fix-plan | yes | no | `auto` |

### 1.3 Full review (phase 7)

Phase 7 runs ten reviewer personas against every change since the base commit (`git diff <base>` plus untracked files): correctness, security, security-triage, intent-coherence, style-conventions, docs-currency, cross-repo-contracts, user-experience, risk-assessment, and the challenger. The definitions are vendored in `fullreview/personas/`: verbatim copies of `skills/pr-review/sub-agents/*.md` from [fullsend-ai/agents](https://github.com/fullsend-ai/agents) at `e09a6458` (see `fullreview/README.md`). Nothing is fetched at install or run time.

The phase session only orchestrates. It writes a target brief from the reviewed spec and the executed plan, spawns nine personas in parallel as default `task` agents, `wait`s for them, then spawns the challenger over their review files. Every subagent inherits the phase model (`RALPH_MODEL_DEFAULT`); unlike upstream, no persona pins a model of its own. The challenger keeps, downgrades, or discards each finding and merges duplicates. Its survivors are appended to `iter-N/review.md` under `## Phase 7: Full Review`, in the same `### Finding` format as the other review phases with severities mapped (`critical` stays `critical`; `high` and `medium` become `important`; `low` and `info` become `minor`), so phase 9 validates them like any other finding. Discarded findings appear in a table, not as findings.

**Files.** The shell allocates the ten paths before the session starts, so the model never picks a name or counts a round: `<spec dir>/fullreview/<skill>__<repo>__<spec>__r<N>.md`, where `N` is how many times that skill has reviewed that repo for that spec. Iteration 0 is `r1`, iteration 1 is `r2`, and a rerun after a failure takes the next number. The allocation for an iteration is recorded in `iter-N/fullreview-slots.tsv`.

**Completeness.** After the session the shell checks every file: non-empty, with a `## Verdict` and a `## Coverage` section. A persona that fails the check is recorded under `### Incomplete personas` in `review.md`, with its reason, and the loop carries on; phase 9 copies the names into its validation summary, because a persona that wrote nothing has not given a clean result. If **no** persona produced a usable review, the phase fails and the loop stops. Rerunning retries the phase and replaces the earlier attempt's section.

**Policy.** The phase's bash policy (`<spec dir>/omp/fullreview.yml`) binds the subagents too: read-only `git` subcommands (`diff`, `log`, `show`, `status`, `ls-files`, `blame`, `rev-parse`, `merge-base`, with or without `-C <dir>`), `jq`, and the spec's `test_cmd`. Nothing else, so no persona can stash, reset, or check out over the executor's uncommitted work.

**Not a pull request.** The personas were written for PR review. The phase tells them there is no PR, to judge from the change set and the spec, and to report any signal they lack (PR metadata, the scripts `risk-assessment` mentions) under Coverage.

**Cost.** Ten subagents per iteration, and the phase runs every iteration (up to ten). There is no switch to turn it off.

## 2. Prerequisites

- `omp` (oh-my-pi), `just`, `jq`, `git`
- Qodo CLI, logged in (`qodo login`), with access to the target repository
- The target repo must have an `origin` remote; Qodo clones the base commit from it
- The `infra-superpowers` plugin installed in omp (section 1.1); every phase requires the skills it names
- Go repos: prompts tell the planner and executor to read the repo's `AGENTS.md` and existing standards. The Go/Ginkgo standards from the plugin are required and override repository style; see 1.1.
- `python3` for `ralph watch` and the auto-opened dashboard window; the loop itself runs without it
- GNOME Terminal is the supported window host for the auto-opened dashboard (see 4.1); `RALPH_WATCH=0` turns it off

`install.sh` checks the binaries and prints install URLs for missing ones. It installs nothing else.

## 3. Install and update

```bash
git clone <this repo> ~/anywhere/ralphs-loop
cd ~/anywhere/ralphs-loop
./install.sh                 # ~/.local/bin/ralph + ~/.omp/agent/commands/ralph.md
./install.sh --prefix /opt   # bin/ralph into /opt/bin
./install.sh --omp-agent-dir ~/.omp/agent   # explicit omp command dir
```

Install the required skills once per omp user:

```bash
omp plugin install infra-superpowers@konflux-infra-marketplace
```

`--standards-dir` remains as an explicit fallback for sessions with plugins disabled; it symlinks `go-coding-standards` and `ginkgo-testing-standards` into `<omp-agent-dir>/skills`. With the plugin installed, the phase sessions load all required skills from the plugin and `--standards-dir` is unnecessary.

Update: `git pull` in the clone, then `omp plugin upgrade infra-superpowers@konflux-infra-marketplace`. Uninstall: `./install.sh --uninstall` removes the symlinks only if they point into this clone; remove the plugin with `omp plugin uninstall infra-superpowers@konflux-infra-marketplace`.

Restart omp after installing: command directories are not watched continuously, so `/ralph` is discovered at the next command refresh, and the phase-1 extension is discovered at session start.

Named omp profiles use a different agent dir; pass `--omp-agent-dir ~/.omp/profiles/<name>/agent` or set `OMP_AGENT_DIR`.

## 4. Usage

Inside omp:

```text
/ralph path/to/spec.md
```

Phase 1 (brainstorm) is **interactive**: the command renders the phase 1 prompt with `ralph prepare`, then you and the agent review the spec together — the agent asks the clarifying questions, you pick among approaches — and it writes `spec-reviewed.md` only after you approve it. The loop then starts at phase 2 with `ralph <spec> --from plan`, so the reviewed spec is never regenerated behind your back. Because `/ralph` runs that session itself, ralph cannot set its thinking level: the `phase1-max-thinking` extension, installed by `./install.sh`, re-arms `ultrathink` on every phase-1 turn, so leave the session on `auto` and each turn resolves to max. Without the extension, set the level to `max` with Shift+Tab, or relaunch with `omp --thinking max`.

Outside omp:

```bash
ralph path/to/spec.md              # phase 1 opens an interactive omp session in your terminal
ralph path/to/spec.md --from plan  # skip phase 1; requires an existing spec-reviewed.md
ralph prepare path/to/spec.md      # render the phase 1 prompt and print its paths; creates nothing
```

The phase 1 session is interactive when stdin and stdout are a terminal. Set `RALPH_INTERACTIVE=0` to force the headless variant, or `=1` to force the interactive one — headless runs record ambiguity under **Assumptions** / **Open questions** instead of asking. The `/ralph` command always runs phase 1 in the invoking session, where there is no terminal to hand to a nested session.

The command runs `ralph` with the bash tool's `timeout: 0`, so the loop is not killed by the 300 s tool default. Run it from anywhere; a relative `repo:` in the spec resolves against the spec file's directory.

Recommended layout:

```
~/Desktop/Work/Konflux/                       # run ralph here
├── multi-platform-controller/                # target repo
├── multi-platform-controller-ralph-work/     # created by ralph
└── specs/arm64-pool.md
```

The work dir always lands beside the repo.

### 4.1 Visual tracking (`ralph watch`)

`ralph watch <spec.md>` opens a read-only dashboard for one spec: a header, then one block per
iteration, every phase colored by status, and the iteration's tasks listed under **Execute**.

```bash
ralph watch path/to/spec.md                  # live dashboard in this terminal
ralph watch path/to/spec.md --once           # one frame to stdout, then exit
ralph watch path/to/spec.md --once --no-color
ralph watch path/to/spec.md --color          # force color when NO_COLOR is set
ralph watch --state <spec-dir>/state.json    # skip spec resolution
```

**Automatic window.** `ralph prepare` — the first step of `/ralph` — opens one GNOME Terminal
window running `ralph watch`, so the view is present during the interactive brainstorm; it shows a
waiting frame until the loop writes `state.json`, then tracks live. `ralph <spec.md>` and
`ralph <spec.md> --from plan` open it just before the phase loop when one is not already running.
A rerun that only prints the final summary opens none. The pre-state window waits up to
`RALPH_WATCH_PREPARE_WAIT_MS` (default 24h) for `state.json`.

| `RALPH_WATCH` | Effect |
|---|---|
| unset or `auto` (default) | open a window when `DISPLAY` or `WAYLAND_DISPLAY` is set |
| `1`, `yes`, `true` | always attempt a window, display or not |
| `0`, `no`, `false` | never open a window |

Auto-opened windows force color — the status encoding is functional — even when the launching
shell sets `NO_COLOR`; `RALPH_WATCH_COLOR=0` opts out. A manually started `ralph watch` still
respects `NO_COLOR`; `--color` overrides it.

If GNOME Terminal is missing or the spawn fails, the loop prints one `WARNING:` line with the manual
command and continues. Closing the window, killing it, or never opening it changes nothing about the
loop's behavior, state, artifacts, or exit status.

**Controls.** `q`, `Q`, or `Ctrl-C` quits. `Up`/`Down` scroll one line, `PageUp`/`PageDown` one page,
and `Home`/`End` jump to the first/last line. On `q`, or when the run reaches `complete`/`halted`,
the dashboard leaves the alternate screen, prints the full frame to the normal screen, and waits for
Enter; the terminal's own scrollbar and scrollback then work. The running phase is visible when the
window opens; resizing redraws.

**Styles.** complete green, running bold white, pending grey, failed red with `(failed)`, skipped
yellow with `(skipped)`. `--no-color` or a non-empty `NO_COLOR` disables color and weight;
`--color` forces them back on, and `--no-color` wins if both are given. `--interval MS` changes
the 250 ms poll.

**Durations.** A phase line appends its duration when both ends are known: `Plan (13m02s)`,
`Execute (3h35m)`, `Verify (45s)`. A running phase counts up each second. Phase 1 marked complete
by `--from plan` has no start, so it shows no duration.

**History.** Every iteration rollover appends the finished iteration's phases to `state.json`'s
`history` array, so completed iterations stay on screen. Each phase entry records `started_at` when
it starts and `finished_at` when it ends; history keeps the timestamps of finished iterations.
Iteration 0 shows all ten phases; later iterations show the six loop phases. State files written
before this feature have no `history`, so only their current iteration is shown.

**Task status.** Tasks come from the iteration's execution plan — `plan-revised.md` for iteration 0,
`iter-<N-1>/fix-plan.md` afterwards — parsed from `### Task <n>: <title>` headings. A task counts as
complete once its `**Report:**` field is filled in; while Execute is running, the first unfilled task
is the running one. `(plan not written yet)` and `(no tasks)` appear when the plan file is missing or
contains no task headings.

**Limitations.** A separate window, not a split pane: omp exposes no pane or layout API. GNOME
Terminal on Linux only. One dashboard per spec — a second `ralph watch` for the same spec prints
`ralph watch already running (pid <pid>)` and exits 0. The dashboard cannot start, stop, or steer the
loop.

## 5. Spec format

The spec must start with YAML frontmatter containing `repo:` and `test_cmd:`.

```markdown
---
repo: ../multi-platform-controller
test_cmd: go test
---
# ARM64 pool support
...
```

- A relative `repo:` resolves against the spec file's directory.
- Required `test_cmd:` is the prefix of every test command (`go test`, `python3 -m unittest`, `npm test`, …). There is no default. Verify and receive-review sessions may run only `<test_cmd>` and `<test_cmd> *`; plans are told to use it. No parentheses or `*`. Pick a narrow prefix: `test_cmd: npm` would allow any `npm` command. Edits take effect on resume.
- One pair of surrounding quotes is stripped. No inline comments. Other keys are ignored.
- `repo:` must point at the repo's top level.
- The spec file name (minus `.md`) becomes the branch name `ralph/<spec-name>`, so it must be valid in a git branch name.

## 6. Work dir, resume, git, limits

```
<repo>-ralph-work/
├── common-pitfalls.md          # shared by every spec for this repo
└── <spec-name>/
    ├── state.json
    ├── .lock/                  # present only while a run is active
    ├── watch.pid               # present only while a dashboard is open
    ├── spec-reviewed.md  plan.md  plan-testing.md  plan-revised.md
    ├── iter-0/review.md  iter-0/fix-plan.md  iter-0/fullreview-slots.tsv  iter-1/…
    ├── fullreview/             # <skill>__<repo>__<spec>__r<N>.md, one per persona and round…
    ├── omp/                    # per-phase bash policy configs
    ├── rendered/               # every prompt sent to an agent
    └── archive/                # superseded review files
```

- **Phase timestamps:** each `phases.<phase>` entry carries `status` plus `started_at`/`finished_at` (ISO-8601 UTC) when known; `ralph watch` renders durations from them.
- **Resume:** rerun the same command. Completed phases are skipped; a failed or interrupted phase reruns. `--from plan` only takes effect while phase 1 is not yet complete.
- **Git, first run:** requires a clean tree, creates and checks out `ralph/<spec-name>`, records the base commit.
- **Git, resume:** requires that branch to be checked out. Uncommitted executor changes are expected.
- **Nothing is committed.** Review the branch with `git diff <base commit>` plus untracked files, then commit yourself.
- **Iteration limit:** 10 execution passes (iterations 0–9). Hitting it sets `halted` and exits 1.
- The final summary lists branch, base commit, iteration, last review path, and every `needs-discussion` finding.

## 7. Headless sessions: progress, limits, completion

Each phase runs `omp -p --mode json` and is filtered to one line per meaningful event: model, tool call, assistant message, and turn usage. Non-JSON output is ignored. The `execute` phase is the executor; it writes code and fills Report fields.

| Guard | Default | Override |
|---|---|---|
| Wall-clock limit per phase (each verify batch is its own phase session) | `60m` | `RALPH_PHASE_TIMEOUT=90m` |
| Wall-clock limit for the execute phase | `4h` | `RALPH_EXECUTE_TIMEOUT=6h` |
| Spend cap per phase (`--max-cost`; checked between requests, so one request can overshoot) | none | `RALPH_MAX_COST_USD=5` |

Values accept `timeout(1)` durations (`30s`, `45m`, `2h`). A hit limit fails the phase; rerun to resume. The shell also wraps each phase in `timeout`, so a hung omp cannot block the loop indefinitely.

**Completion marker.** Every phase prompt except execute ends with an instruction to append `<!-- ralph:done <random token> -->` to the phase's output file as its very last action. The token is new for each session. If the session exits without it — typically after announcing a next step and stopping — the phase fails even though the output file exists. The execute phase is the exception: the executor may stop early and report, and verify catches unfinished tasks.

**Model routing.** Override per run:

```bash
RALPH_MODEL_DEFAULT='enmaas-glm-5-3/rits/thinkingmachines/Inkling-2-Small' \
RALPH_MODEL_PLAN='anthropic-enmaas/claude-opus-5' \
RALPH_MODEL_EXECUTE='enmaas-glm-5-3/rits/zai-org/glm-5-3' \
ralph spec.md
```

## 8. Qodo repository support

The `qodo` phase runs a preflight before the review session:

1. `qodo read whoami --json` — must be authenticated.
2. Derive `owner/repo` (or `group/subgroup/repo`) from the repo's `origin` URL.
3. `qodo codebase search-repos --query <path>` — the exact repository must appear in the account's accessible repos.
4. `git branch -r --contains <base>` — the base commit must be on a remote-tracking branch, because Qodo clones it.

A repository the account cannot access is **not** a failure: the phase records
`{"supported": false, …}` in `iter-N/qodo-preflight.json`, appends a "Qodo review skipped"
note to `review.md`, marks the phase `skipped`, and the loop continues to phase 9. Every other
failed check (missing CLI, auth, lookup error, unpushed base) stops the phase with an actionable
error and no review is attempted. The review session writes `iter-N/qodo-context.json` and appends findings to `review.md`; a Qodo failure writes `iter-N/qodo-error.txt` and fails the phase rather than pretending the review was clean. The phase always runs Qodo with `--deep --full`; there is no fast checkpoint.

## 9. Troubleshooting

| Message | Fix |
|---|---|
| `'just' is not on PATH` / `Missing prerequisites: …` | Install the listed tools. |
| `Spec not found` / `no frontmatter` / `no closing '---'` / `no 'repo:' key` / `no 'test_cmd:' key` / `invalid 'test_cmd:' value` | Fix the spec header (section 5). |
| `Repo path does not exist` / `not a git repository top level` | Point `repo:` at the repo root; the resolved path is printed. |
| `Spec name '…' is not valid in a git branch name` | Rename the spec file. |
| `--from plan needs a non-empty …` | Write the reviewed spec first, or run without `--from plan` to brainstorm. |
| `state.json belongs to a different spec` | Two specs share a file name for one repo. Rename one. |
| `has uncommitted changes. Commit or stash first.` | Clean the tree before the first run. |
| `Branch ralph/… already exists … without matching ralph state` | Delete the branch or rename the spec. |
| `is on branch 'X', expected 'ralph/…'` | `git switch ralph/<spec-name>`, then rerun. |
| `Lock held: …/.lock` | Another run is active. If not, `rmdir` the printed path. |
| `prompt is empty or unrendered` | A template is broken; inspect the printed rendered file. |
| `omp timed out after …` | Rerun; raise `RALPH_PHASE_TIMEOUT` / `RALPH_EXECUTE_TIMEOUT` if the phase legitimately needs longer. |
| `ended unfinished: … has no completion marker` | The session stopped before its last step. Rerun. |
| `stopped at RALPH_MAX_COST_USD` | Raise the cap and rerun. |
| `Qodo is not authenticated` | `qodo login`, then rerun. |
| `Qodo does not expose repository '…'` | Not fatal: the phase is skipped and the loop continues. Register the repo or log in with an account that can access it to get Qodo findings. |
| `base commit … is not on any remote-tracking branch` | Push the base commit or fetch the remote. |
| `Qodo review failed: …` | Read `iter-N/qodo-error.txt`; fix auth/entitlement/transport, then rerun. `closed_preview` means the org is not enrolled; do not retry until it is. |
| `Full review: none of the 10 personas produced a usable review` | Every persona is listed under `### Incomplete personas` in `iter-N/review.md` with its reason. Fix the cause (model, quota, timeout), then rerun; the retry replaces that section. |
| `Full review: … has no '## Phase 7: Full Review' section` | The session ended without appending its findings. Rerun. |
| `WARNING: Full review: N/10 personas completed` | Not fatal. The missing personas are recorded in `review.md` and carried into the phase 9 summary. Rerun the phase only if you want their review. |
| `Phase <x> failed. Fix the cause, then rerun: ralph <spec>` | Read the agent output above it, fix, rerun. |
| `Interrupted` (exit 130) | Rerun to resume. |
| `Iteration limit reached` | Read the last `review.md`; finish by hand or adjust the spec and start a new spec name. |
| `ralph watch already running (pid …)` | A dashboard already owns this spec. Close it, or delete `<spec-dir>/watch.pid` if the process is gone. |
| `no state file at … after …s` | The loop has not written `state.json` yet. Start it with `ralph <spec.md>`, then reopen the dashboard. |
| `python3 is not on PATH` | Install Python 3; `ralph watch` and the auto-opened window need it. The loop runs without it. |
| `WARNING: gnome-terminal not found` or no window appears | Install GNOME Terminal, or run `ralph watch <spec.md>` in a second terminal. `RALPH_WATCH=0` suppresses the attempt. |

## Tests

```bash
tests/regress.sh
```

Stubs `omp` and `qodo`, uses throwaway repos under `mktemp -d`. No network, no model calls.
