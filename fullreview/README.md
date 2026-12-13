# fullreview

Ten opinionated reviewer personas and one round-slot allocator, all vendored locally for **Phase 7 (`fullreview`)** of Ralph's Loop (see [../README.md#full-review-phase-7](../README.md#full-review-phase-7)). Ralph fetches nothing at install or run time — if your code gets roasted here, at least the roast stays on local disk.

Paths and commands below are relative to the repository root (`ralphs-loop/`).

## Layout

| Path | Role |
| --- | --- |
| `fullreview/personas/*.md` | Ten vendored review personas (nine Wave 1 reviewers plus `challenger`). |
| `fullreview/slots.sh` | Allocates per-persona review file paths and increments round numbers. Invoked by `lib/fullreview.sh`, never by the model. |
| `lib/fullreview.sh` | Shell helpers: locates `fullreview/`, sanitizes repo/spec tokens, runs `slots.sh`, drops stale Phase 7 sections on rerun, and checks persona completeness after the session. |
| `lib/agent.sh` | Generates the read-only bash policy (`ralph_write_fullreview_config`) and launches the headless `omp` session (`ralph_omp`). |
| `lib/models.sh` | Routes `fullreview` to `RALPH_MODEL_FULLREVIEW` (falling back to `RALPH_MODEL_DEFAULT`, default `anthropic-enmaas/claude-sonnet-5-5`). |
| `templates/7-fullreview.md` | Orchestration prompt, shared subagent rules, per-persona review-file format, and `review.md` output format. |
| `justfile` (`fullreview` recipe) | Wires section cleanup, slot allocation, policy generation, prompt rendering, `omp` execution, and completeness verification. |

## Personas

Nine specialists inspect the diff in parallel; then `challenger` walks in with a red pen to separate real defects from polite *narishkeit*.

| Persona | Wave | Scope | Runtime notes in Ralph |
| --- | --- | --- | --- |
| `correctness` | 1 | Logic correctness, edge cases, nil handling, API contracts, test adequacy/integrity | Runs in parallel with Wave 1. |
| `cross-repo-contracts` | 1 | Public API, schema, config, and CLI backward compatibility | Runs in parallel with Wave 1. |
| `docs-currency` | 1 | Documentation staleness against code changes | Runs in parallel with Wave 1. |
| `intent-coherence` | 1 | Architectural/design coherence, intent alignment, scope and tier matching | Runs in parallel with Wave 1. |
| `risk-assessment` | 1 | Composite change risk assessment | Upstream invokes external `risk-tier1.sh` / `risk-score.sh` scripts that are absent here and blocked by bash policy; subagent reports missing signals under `## Coverage`. |
| `security` | 1 | Vulnerabilities, auth/RBAC, data exposure, injection, privilege escalation, content security | Runs in parallel with Wave 1. |
| `security-triage` | 1 | Classifies security-critical files by path and diff heuristics | Upstream runs this as a preprocessor; in Ralph it runs concurrently with Wave 1. |
| `style-conventions` | 1 | Repo-specific naming, error-handling idioms, API shape, code organization | Runs in parallel with Wave 1. |
| `user-experience` | 1 | UI state coverage, microcopy, destructive-action safety, code-level accessibility | Upstream instructs `curl` fetches from `rh-uxd/ai-helpers` (`a609774f...`), which the Phase 7 bash policy blocks; subagent reports unavailable signals under `## Coverage`. |
| `challenger` | 2 | Adversarial adjudication: keeps, downgrades, or discards findings and deduplicates across personas | Runs after Wave 1 settles, only if at least one Wave 1 review file exists. |

## How Phase 7 runs

Phase 7 is driven by the private `fullreview` recipe in `justfile` during every loop iteration (iterations `0`–`9`; there is no flag to disable it):

1. **Clean prior attempt (`ralph_fullreview_drop_section`).** Removes any existing `## Phase 7: Full Review` section (through the next `## ` heading) from `<spec dir>/iter-<N>/review.md` so a rerun never leaves duplicate findings or stale gap records.
2. **Allocate slots (`ralph_fullreview_allocate`).** Sanitizes the repo directory basename and spec filename stem with `ralph_fullreview_token`, runs `fullreview/slots.sh` with `FULLREVIEW_TMP=<spec dir>/fullreview`, and writes the `<skill><TAB><path>` table to `<spec dir>/iter-<N>/fullreview-slots.tsv`.
3. **Write bash policy (`ralph_write_fullreview_config`).** Writes `<spec dir>/omp/fullreview.yml`, inherited by all subagents:
   - **Allowed:** read-only `git` subcommands (`diff`, `log`, `show`, `status`, `ls-files`, `blame`, `rev-parse`, `merge-base`, with or without `-C *`), `jq *`, and the spec's `test_cmd` (`<test_cmd>` and `<test_cmd> *`).
   - **Denied:** `*` (blocks mutating git commands over uncommitted executor changes as well as network tools such as `curl`).
4. **Render and run orchestrator.** `lib/render.sh` injects `{{FULLREVIEW_DIR}}` and `{{FULLREVIEW_SLOTS}}` into `templates/7-fullreview.md` (saved to `<spec dir>/rendered/7-fullreview.md`). `ralph_omp` launches one headless session with tools `read,write,edit,bash,grep,glob,task,wait`, `RALPH_THINKING` unset, and model `ralph_model fullreview`.
   - Required skills: `skill://verification-before-completion` and `skill://requesting-code-review`.
   - The orchestrator builds a target brief from `spec-reviewed.md` and the executed plan, spawns all nine Wave 1 personas in one `task` call (omitting `agent` so every subagent inherits the session's model), waits for all nine, then spawns `challenger` over existing Wave 1 review files.
   - Surviving findings are appended to `review.md` under `## Phase 7: Full Review` with severities mapped (`critical` → `critical`; `high`/`medium` → `important`; `low`/`info` → `minor`), followed by the session completion marker `<!-- ralph:done <token> -->`. If `challenger` did not complete, Wave 1 findings are appended marked `not adjudicated`.
5. **Check completeness (`ralph_fullreview_conclude`).** Validates every path in `fullreview-slots.tsv` and `review.md`:
   - A persona counts as usable only when its file exists, is non-empty, and contains both `^## Verdict` and `^## Coverage` headings.
   - **Partial completion (≥1 usable, some incomplete):** appends `### Incomplete personas` with per-persona reasons to `review.md`, logs a `WARNING`, and exits `0` so the loop proceeds (Phase 9 copies incomplete persona names into its validation summary).
   - **Zero usable personas:** appends `## Phase 7: Full Review` (if missing) and `### Incomplete personas`, logs an `ERROR`, and returns `1` (stops before Phase 8).
   - **Missing `## Phase 7: Full Review` section in `review.md`:** logs an `ERROR` and returns `1`.

## File allocation (`fullreview/slots.sh`)

Never ask an LLM to pick filenames or count rounds — that way lies `review_final_v2_REAL.md` and endless *tsuris*. The shell allocates every path up front:

```bash
FULLREVIEW_TMP=/path/to/review-dir fullreview/slots.sh <repo> <spec>
```

Prints one `<skill><TAB><absolute path>` line per `fullreview/personas/*.md`:

```text
<FULLREVIEW_TMP>/<skill>__<repo>__<spec>__r<N>.md
```

- **`FULLREVIEW_TMP` (required):** target directory for review files. `slots.sh` creates it with `mkdir -p` and prints canonicalized absolute paths; it creates no review files. Unset or empty `FULLREVIEW_TMP` exits non-zero.
- **Name validation:** `<repo>` and `<spec>` must match `^[A-Za-z0-9][A-Za-z0-9.-]*(_[A-Za-z0-9.-]+)*$` (alphanumeric start, `[A-Za-z0-9._-]` only, and no `__` because `__` separates fields). Invalid arguments or wrong arity exit `2`. `ralph_fullreview_token` in `lib/fullreview.sh` maps characters outside `[A-Za-z0-9.-]` (including `_`) to `-` and strips leading non-alphanumerics before calling `slots.sh`.
- **Round numbering:** `N` is `1 + max(existing numeric rounds)` for that exact `(skill, repo, spec)` tuple (compared numerically via base-10 arithmetic, so `r10` doesn't lose a lexicographical fistfight to `r9` and `08` doesn't spook bash's octal parser). Rounds increment across iterations and reruns (`iter-0` starts at `r1`; `iter-1` or a retry takes `r2`, etc.).

### Adaptation from standalone `fullreview`

`slots.sh` began as the standalone `fullreview` tool's allocator, with two changes for Ralph:

1. The output directory is required via `FULLREVIEW_TMP` (Ralph passes `<spec dir>/fullreview`, from `ralph_path fullreview_dir`) instead of defaulting next to the script.
2. The second positional argument is the spec name instead of a session ID.

## Environment variables

| Variable | Default | Effect on Phase 7 |
| --- | --- | --- |
| `FULLREVIEW_TMP` | *(required by `slots.sh`)* | Output directory for per-persona review files. Set by `lib/fullreview.sh` to `<spec dir>/fullreview`. |
| `RALPH_MODEL_FULLREVIEW` | `anthropic-enmaas/claude-sonnet-5-5` | Model used by the Phase 7 orchestrator and inherited by all ten subagents (`lib/models.sh`). |
| `RALPH_MODEL_DEFAULT` | *(unset)* | Fallback model override for Phase 7 (and other non-plan/non-execute phases) when `RALPH_MODEL_FULLREVIEW` is unset (`lib/models.sh`). |
| `RALPH_PHASE_TIMEOUT` | `60m` | Wall-clock limit for the Phase 7 `omp` session (`lib/agent.sh`). |
| `RALPH_MAX_COST_USD` | *(unset)* | Optional `--max-cost` spend cap passed to `omp` (`lib/agent.sh`). |
| `RALPH_INSTALL_DIR` | parent of `RALPH_LIB_DIR` | Root directory used by `ralph_fullreview_root` and `lib/render.sh` to locate `fullreview/`. |

## Provenance

`fullreview/personas/*.md` are verbatim copies of `skills/pr-review/sub-agents/*.md` from [fullsend-ai/agents](https://github.com/fullsend-ai/agents) at commit `e09a6458dfe3c3765959cd00549ad4c340ad3a57`, byte-identical to the upstream git blobs.

Yes, `tests/regress.sh` guards every single byte of these ten files with SHA-1 pins while `templates/7-fullreview.md` solemnly ignores half their frontmatter — think of it as preserving Aunt Rivka's original recipe card intact, then quietly skipping the raisins when you cook. Do not edit persona files locally:

- Upstream frontmatter keys (`model`, `tools`, `permissionMode`, `background`, `when`, `role`, `always`, `failure_severity`) are explicitly ignored by `templates/7-fullreview.md`. Unlike upstream, Ralph does not pin per-persona models; every subagent runs on the phase model with the session's tools and bash policy.
- `name` (must match the filename stem) and `categories` (used in the review-file finding headers) remain active.
- `tests/regress.sh` enforces exact persona count, `name:` alignment (`personas_ok`), and git blob SHA-1 hashes (`personas_verbatim`).

Verify one file against upstream from the repository root:

```bash
git hash-object fullreview/personas/correctness.md
gh api 'repos/fullsend-ai/agents/contents/skills/pr-review/sub-agents/correctness.md?ref=e09a6458dfe3c3765959cd00549ad4c340ad3a57' --jq .sha
```

## Re-syncing from upstream

1. Overwrite `fullreview/personas/*.md` with the updated upstream files.
2. Regenerate the `<sha1> <skill>` entries in `personas_verbatim` in `tests/regress.sh`:

   ```bash
   for f in fullreview/personas/*.md; do
       printf '%s %s\n' "$(git hash-object "$f")" "$(basename "$f" .md)"
   done
   ```

   If personas were added, removed, or renamed, also update `skills`, `personas_ok` (the persona count check), and the Phase 7 test expectations in `tests/regress.sh`.
3. Update the pinned upstream commit SHA in three places:
   - `fullreview/README.md` (Provenance section above)
   - `tests/regress.sh` (comment above `personas_verbatim`)
   - `README.md` (`Full review (phase 7)`)
4. Verify that `templates/7-fullreview.md` (shared rules, ignored frontmatter keys, unavailable-signal notes, and Wave 1 / Wave 2 split) still matches what the updated personas expect, then run `tests/regress.sh`.
