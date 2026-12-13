# fullreview

The reviewer personas and file-allocation helper behind phase 7 of Ralph's Loop (see the top-level README, section 1.3). Everything the phase needs is in this clone; nothing is fetched at install or run time.

| Path | Role |
|---|---|
| `personas/*.md` | The ten review aspects: correctness, security, security-triage, intent-coherence, style-conventions, docs-currency, cross-repo-contracts, user-experience, risk-assessment, challenger. |
| `slots.sh` | `FULLREVIEW_TMP=<dir> slots.sh <repo> <spec>` prints `<skill><TAB><path>` for every persona, with the next round number. Called by `lib/fullreview.sh`, never by the model. |

The orchestration contract is `templates/7-fullreview.md`; the completeness checks are in `lib/fullreview.sh`.

## Provenance

`personas/*.md` are verbatim copies of `skills/pr-review/sub-agents/*.md` from [fullsend-ai/agents](https://github.com/fullsend-ai/agents) at commit `e09a6458dfe3c3765959cd00549ad4c340ad3a57`, byte-identical to the upstream git blobs. They are not edited: their frontmatter (`model`, `tools`, ...) is upstream's and is ignored, because the phase prompt tells each subagent to run on the session's model with the tools it has. Upstream pins a model per persona; ralph deliberately does not.

`tests/regress.sh` pins each file's blob hash, so an accidental edit fails the suite. Verify one file by hand:

```bash
git hash-object personas/correctness.md
gh api 'repos/fullsend-ai/agents/contents/skills/pr-review/sub-agents/correctness.md?ref=e09a6458dfe3c3765959cd00549ad4c340ad3a57' --jq .sha
```

## Re-syncing from upstream

1. Overwrite `personas/*.md` with the new upstream files.
2. Replace the blob hashes in `personas_verbatim` in `tests/regress.sh` (`git hash-object personas/*.md`), and the commit above and in the top-level README.
3. Check that the phase prompt's shared rules still match what the personas expect, then run `tests/regress.sh`.

## `slots.sh` is adapted

`slots.sh` began as the standalone `fullreview` tool's allocator. Two changes for ralph: the output directory is required (`FULLREVIEW_TMP`, the spec's work dir) instead of defaulting next to the script, and the second argument is the spec name instead of a session id.
