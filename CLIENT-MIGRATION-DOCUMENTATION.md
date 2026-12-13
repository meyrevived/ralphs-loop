# Client Migration Guide

Ralph's Loop separates state-machine orchestration from agent execution. The outer loop (`bin/ralph`, `bin/ralph-watch`, `bin/qodo-capture`, `lib/state.sh`, `lib/spec.sh`, `lib/git.sh`, `lib/render.sh`, `lib/fullreview.sh`, `fullreview/slots.sh`) is client-agnostic. Agent execution (`lib/agent.sh`, `lib/models.sh`, `lib/omp-progress.jq`, `extensions/phase1-max-thinking.js`, `commands/ralph.md`, `install.sh`, and `templates/*.md`) is currently coupled to `omp`.

This guide details how to decouple the core once and migrate Ralph's Loop to other EnMaaS-compatible clients: **Pi**, **OpenCode**, **Claude Code**, **Codex CLI**, and **VS Code**.

## Contents

- [Target Client Matrix](#target-client-matrix)
- [Part 1: Shared Core Decoupling (Do Once)](#part-1-shared-core-decoupling-do-once)
- [Part 2: Client-Specific Migration Guides](#part-2-client-specific-migration-guides)
  - [1. Pi (`pi-coding-agent` + EnMaaS)](#1-pi-pi-coding-agent--enmaas)
  - [2. OpenCode (V2 CLI + EnMaaS)](#2-opencode-v2-cli--enmaas)
  - [3. Claude Code (CLI + Anthropic-Compatible EnMaaS)](#3-claude-code-cli--anthropic-compatible-enmaas)
  - [4. Codex CLI (OpenAI-Compatible EnMaaS)](#4-codex-cli-openai-compatible-enmaas)
  - [5. VS Code (IDE + Integrated Terminal / Chat Extensions)](#5-vs-code-ide--integrated-terminal--chat-extensions)
- [Part 3: Acceptance Checklist for Any New Backend](#part-3-acceptance-checklist-for-any-new-backend)

## Target Client Matrix

| Client | Headless Loop Fit | Bash Policy Enforcement | Reasoning Control | Model Routing on EnMaaS |
| --- | --- | --- | --- | --- |
| `omp` (current) | Native | `--config` YAML (`bash.patterns`) | `--thinking auto` + `ultrathink` | Multi-provider (`anthropic-enmaas`, `openai-enmaas`, `enmaas-glm-5-3`) |
| Pi (`pi`) | High (`pi -p --mode json`) | `--extension <policy.js>` (`tool_call` hook) | `--thinking off\|minimal\|low\|medium\|high\|xhigh\|max` | Multi-provider (`~/.pi/agent/models.json`, `--list-models`) |
| OpenCode (V2 CLI) | High (`opencode run`) | `permissions` rules (`action: "shell"`) | Model `#variant` (e.g. `#high`) | Multi-provider (`providers` in `opencode.jsonc`) |
| Claude Code (CLI) | High (`claude -p`) | `--permission-mode dontAsk` + `--allowedTools` / `--settings` | `--effort low\|medium\|high\|xhigh\|max` | Anthropic Messages API (other models need an Anthropic-compatible EnMaaS gateway) |
| Codex CLI | Medium (`codex exec`) | `-s` sandbox + execpolicy `.rules` (coarser per-command filtering) | `-c model_reasoning_effort="..."` | OpenAI-compatible EnMaaS endpoints |
| VS Code (IDE) | Hybrid only (terminal runs CLI backend; IDE drives Phase 1, watch pane, diff review) | Inherited from chosen CLI backend | Inherited from chosen CLI backend | Inherited from chosen CLI backend |

---

## Part 1: Shared Core Decoupling (Do Once)

Every client migration requires the same four refactors in the repository. Complete these before writing any client adapter.

### Step 1 — Move Subagent Orchestration Out of Prompts into `justfile`

Three phases currently depend on `omp`'s `task` and `wait` tools (`templates/3-plan-testing.md`, `templates/5-execute.md`, `templates/7-fullreview.md`). Moving fan-out into bash turns every phase into a single-agent prompt-in / file-out invocation.

1. **Phase 7 (`fullreview`) in `justfile` and `templates/7-fullreview.md`:**
   - Replace the single orchestrator session with shell-managed parallelism over `<spec_dir>/iter-N/fullreview-slots.tsv`.
   - Render one self-contained prompt per Wave 1 persona (injecting the persona file from `fullreview/personas/<skill>.md`, `<base_commit>`, `spec-reviewed.md`, and `exec_plan`).
   - Launch the 9 Wave 1 personas in parallel with `&`, record PIDs, and `wait` for all 9.
   - If at least one Wave 1 file passes the completeness check (`## Verdict` + `## Coverage`), run `challenger` as a 10th headless call over the completed files to append `## Phase 7: Full Review` to `iter-N/review.md`.
   - Keep `ralph_fullreview_conclude` unchanged; it already validates all 10 files on disk.
   - Benefit: eliminates `task`/`wait`, enforces model and read-only bash policy on every persona identically, and gives each persona its own `timeout`.

2. **Phase 5 (`execute`) in `justfile` and `templates/5-execute.md`:**
   - Parse `### Task <N>:` boundaries from `exec_plan` in bash (matching `justfile`'s existing `grep -c '^### Task '` check).
   - Skip tasks whose `**Report:**` field is already filled (preserves resume semantics).
   - For each remaining task, render a single-task prompt containing only that task, `common-pitfalls.md` path, and required standards, then invoke one fresh headless session.
   - Keep `require_marker=0` on `execute` so Phase 6 (`verify`) remains the authoritative check.
   - Benefit: eliminates `subagent-driven-development` + `task`/`wait` tool assumptions and keeps executor context bounded on every client.

3. **Phase 3 (`plan-testing`) in `justfile` and `templates/3-plan-testing.md`:**
   - Remove the `workflowz` keyword from `templates/3-plan-testing.md`.
   - Remove `eval,task` from the Phase 3 tool list in `justfile` (`"read,write,edit,bash,grep,glob"`).
   - Run the repository test audit in a single session (or fan out per-task read-only audits in bash if repository size requires it).

### Step 2 — Introduce the Backend Adapter Interface

Split `lib/agent.sh` into generic helpers (Qodo preflight, `ralph_wants_interactive`, marker injection) and a backend adapter loaded via `RALPH_BACKEND` (default: `omp`).

1. Create `lib/backends/` with one file per client: `lib/backends/omp.sh`, `lib/backends/pi.sh`, `lib/backends/opencode.sh`, `lib/backends/claude.sh`, `lib/backends/codex.sh`.
2. Load the active backend in `lib/agent.sh`:

   ```bash
   RALPH_BACKEND="${RALPH_BACKEND:-omp}"
   backend_file="$RALPH_LIB_DIR/backends/${RALPH_BACKEND}.sh"
   [ -f "$backend_file" ] || { echo "ERROR: unknown RALPH_BACKEND '$RALPH_BACKEND'" >&2; exit 2; }
   source "$backend_file"
   ```

3. Implement this six-function contract in every backend file:

| Function | Signature | Responsibility |
| --- | --- | --- |
| `ralph_backend_check` | `()` | Verify required CLI binary is on `PATH`. Called by `justfile:run` and `install.sh`. |
| `ralph_backend_model` | `<phase>` | Print the client-specific model selector for `<phase>`. Must honor `RALPH_MODEL_<PHASE>` and `RALPH_MODEL_DEFAULT`. |
| `ralph_backend_write_policy` | `<kind> <file> [test_cmd]` | Write the phase policy config (`kind` is `test`, `qodo`, or `fullreview`). |
| `ralph_backend_run` | `<rendered> <out> <model> <tools> <policy> <limit> <require_marker> <thinking>` | Run one headless turn under `timeout --foreground -k 30s "$limit"`, pipe progress to stdout, check exit status, output presence, and completion marker. |
| `ralph_backend_brainstorm_interactive` | `<rendered> <out> <model> <tools>` | Launch interactive Phase 1 in the user's terminal and call `ralph_require_output "$out"`. |
| `ralph_backend_install` | `<agent_dir> <uninstall>` | Manage client-specific slash-command, skill, or extension symlinks from `install.sh`. |

4. Replace direct `omp` checks in `justfile` (`for bin in jq git just omp qodo`) and `install.sh` with `ralph_backend_check`.
5. Keep `lib/models.sh` as a thin dispatcher calling `ralph_backend_model "$1"` so `lib/render.sh` and phase recipes do not change.
6. Rename `ralph_omp` callers in `justfile` to `ralph_run_agent` (which prepares the completion marker and delegates to `ralph_backend_run`).
7. Move `lib/omp-progress.jq` to `lib/backends/omp-progress.jq`.

### Step 3 — Replace `skill://` URIs in `templates/*.md`

All 10 templates reference `skill://<name>` (an `omp`-only URI scheme) and `skill://test-driven-development/references/test-quality.md`.

1. Add `RALPH_SKILLS_DIR` (optional env var pointing at a directory containing `<skill-name>/SKILL.md`, e.g., a clone of `infra_superpowers/skills/`).
2. Add a backend helper `ralph_backend_skill_ref <skill> [subpath]`:
   - `omp`: prints `skill://<skill>` (or `skill://<skill>/<subpath>`).
   - File-based backends (Pi, OpenCode, Claude Code, Codex): prints `"$RALPH_SKILLS_DIR/<skill>/SKILL.md"` (or `"$RALPH_SKILLS_DIR/<skill>/<subpath>"`), failing fast if the file does not exist.
3. Add template placeholders in `lib/render.sh` (`{{SKILL_BRAINSTORMING}}`, `{{SKILL_WRITING_PLANS}}`, `{{SKILL_TDD}}`, `{{SKILL_TEST_QUALITY}}`, `{{SKILL_GO_STANDARDS}}`, `{{SKILL_GINKGO_STANDARDS}}`, `{{SKILL_VERIFICATION}}`, `{{SKILL_REQUESTING_REVIEW}}`, `{{SKILL_RECEIVING_REVIEW}}`).
4. Replace every literal `skill://...` in `templates/*.md` with its placeholder. Keep the requirement that the agent reads each file before step 1 and aborts if unreadable.

### Step 4 — Replace Magic Keywords with Explicit Thinking Parameters

1. Remove bare `ultrathink` prose triggers from `templates/{1,2,3,4,6,9,10}-*.md` (or inject via `{{THINKING_HINT}}` which only `omp` populates with `ultrathink`).
2. Pass an abstract effort level (`RALPH_THINKING=max` on phases 1–4, 6, 9, 10; empty on phases 5, 7, 8) into `ralph_backend_run`.
3. Keep `extensions/phase1-max-thinking.js` scoped exclusively to `lib/backends/omp.sh` and `install.sh --backend omp`.

### Step 5 — Parameterize `tests/regress.sh`

1. Add a `--backend <name>` flag (or `RALPH_BACKEND` loop) in `tests/regress.sh`.
2. Stub each backend CLI in `$T/stubs/<cli>` so every adapter's command line, policy file schema, progress filter, timeout handling, and exit-code translation are regression-tested offline.

---

## Part 2: Client-Specific Migration Guides

### 1. Pi (`pi-coding-agent` + EnMaaS)

Pi (`pi`) is the upstream coding agent `omp` derives from. It shares `omp`'s NDJSON event stream and extension API (`export default function (pi)`), making it the lowest-effort migration after Part 1.

#### Step 1 — Configure EnMaaS Providers

Configure your EnMaaS providers in `~/.pi/agent/models.json` (respecting `PI_CODING_AGENT_DIR`) and verify model resolution:

```bash
pi --list-models
```

#### Step 2 — Install Skills and `/ralph` Prompt Template

1. Pass `--skill /path/to/infra_superpowers/skills` on every `pi` invocation (or symlink into `~/.pi/agent/skills/`).
2. Symlink `commands/ralph.md` into `~/.pi/agent/prompts/ralph.md` (Pi loads slash prompt templates from `prompts/` or via `--prompt-template <path>`). Remove the `phase1-max-thinking` note and instruct the user to run with `--thinking max`.

#### Step 3 — Implement `lib/backends/pi.sh`

1. **Tool list translation:**
   Pi's built-in default tools are `read,bash,edit,write` (plus `grep,find,ls` when enabled via `--tools`). For no-shell phases (`revise`, `fix-plan`), pass `--tools "read,edit,write,grep,find"` (omitting `bash`).

2. **Policy generation (`ralph_backend_write_policy`):**
   Pi has no `--config` bash-pattern YAML flag. Instead, generate a small JS extension file (`<spec_dir>/pi/<kind>-policy.js`) and load it with `--extension "$policy_file"`:

   ```js
   // Generated per-phase bash allowlist extension for Pi
   const ALLOWED = [/* exact regexes for <test_cmd>, read-only git, jq, or qodo */];
   export default function (pi) {
     pi.on("tool_call", (event) => {
       if (event.toolName !== "bash") return;
       const cmd = String(event.input?.command ?? "").trim();
       if (!ALLOWED.some((re) => re.test(cmd))) {
         return { block: true, reason: `Blocked by Ralph phase policy: ${cmd}` };
       }
     });
   }
   ```
   - **`kind=test` (phases 6 & 9):** allow `^<escaped_test_cmd>(\s.*)?$` only.
   - **`kind=fullreview` (phase 7):** allow read-only `git` (`diff|log|show|status|ls-files|blame|rev-parse|merge-base`, with optional `-C <dir>`), `jq`, and `<test_cmd>`.
   - **`kind=qodo` (phase 8):** allow `<capture>`, `qodo`, `git`, `jq`, and `sleep`.

3. **Headless invocation (`ralph_backend_run`):**
   ```bash
   local args=(
     -p
     --mode json
     --no-session
     --model "$model"
     --tools "$pi_tools"
   )
   [ "$thinking" = max ] && args+=(--thinking max)
   [ -n "$policy_file" ] && args+=(--extension "$policy_file")
   [ -n "${RALPH_SKILLS_DIR:-}" ] && args+=(--skill "$RALPH_SKILLS_DIR")

   (
     cd "$(ralph_get repo_dir)" &&
     timeout --foreground -k 30s "$limit" pi "${args[@]}" < "$rendered"
   ) | jq -nRr --unbuffered -f "$RALPH_LIB_DIR/backends/omp-progress.jq"
   ```
   Pi's `--mode json` event stream matches `omp-progress.jq` (`message_start`, `message_update`, `tool_execution_start`, `tool_execution_end`, `message_end`, `turn_end`, `error`), so the existing progress filter can be reused directly.

4. **Interactive Phase 1 (`ralph_backend_brainstorm_interactive`):**
   ```bash
   (
     cd "$(ralph_get repo_dir)" &&
     pi --model "$model" --thinking max --tools "$pi_tools" \
       ${RALPH_SKILLS_DIR:+--skill "$RALPH_SKILLS_DIR"} \
       "$(cat "$rendered")"
   )
   ralph_require_output "$out"
   ```

#### Step 4 — Gaps to Account For

- **No `--cwd` / `--add-dir`:** Run inside `(cd "$repo_dir" && ...)` — Pi's `read`/`edit`/`write` tools accept absolute paths to `<work_dir>` and `<spec_dir>` directly.
- **No `--max-cost` flag:** Enforce `RALPH_MAX_COST_USD` inside a `turn_end` extension hook (exiting `3` when cumulative cost exceeds the cap) or fail fast if set without a cost extension.
- **No `--thinking auto` / `ultrathink`:** Pass `--thinking max` directly; `extensions/phase1-max-thinking.js` is unnecessary.

#### Step 5 — Verify

```bash
pi --list-models
RALPH_BACKEND=pi RALPH_SKILLS_DIR=/path/to/skills ralph prepare path/to/spec.md
RALPH_BACKEND=pi RALPH_SKILLS_DIR=/path/to/skills ralph path/to/spec.md
/usr/bin/bash tests/regress.sh --backend pi
```

---

### 2. OpenCode (V2 CLI + EnMaaS)

OpenCode V2 is the closest drop-in replacement for `omp`: it supports multi-provider EnMaaS routing, headless `opencode run`, JSON streaming, custom agents, and ordered shell allowlists.

#### Step 1 — Configure EnMaaS Providers

Add your EnMaaS endpoints to `~/.config/opencode/opencode.jsonc` using `{env:...}` substitution so keys stay out of config files:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "providers": {
    "anthropic-enmaas": {
      "settings": {
        "apiKey": "{env:ENMAAS_ANTHROPIC_API_KEY}",
        "baseURL": "{env:ENMAAS_ANTHROPIC_BASE_URL}"
      },
      "models": {
        "claude-opus-5": { "modelID": "claude-opus-5" },
        "claude-sonnet-5-5": { "modelID": "claude-sonnet-5-5" }
      }
    },
    "openai-enmaas": {
      "settings": {
        "apiKey": "{env:ENMAAS_OPENAI_API_KEY}",
        "baseURL": "{env:ENMAAS_OPENAI_BASE_URL}"
      },
      "models": {
        "gemini-4-neon": { "modelID": "gemini-4-neon" }
      }
    },
    "enmaas-glm": {
      "settings": {
        "apiKey": "{env:ENMAAS_GLM_API_KEY}",
        "baseURL": "{env:ENMAAS_GLM_BASE_URL}"
      },
      "models": {
        "glm-5-3": { "modelID": "rits/zai-org/glm-5-3" }
      }
    }
  }
}
```

Verify provider discovery before continuing:

```bash
opencode models
```

#### Step 2 — Install Skills and `/ralph` Command

1. Register your skills directory in `~/.config/opencode/opencode.jsonc` (or symlink each skill directory into `~/.config/opencode/skills/<name>/SKILL.md`):

   ```jsonc
   {
     "skills": ["/path/to/infra_superpowers/skills"]
   }
   ```

2. Create `~/.config/opencode/commands/ralph.md` from `commands/ralph.md`:
   - Remove the `phase1-max-thinking` extension note and the `omp --thinking max` fallback line.
   - Replace the `omp`-specific `bash` tool `timeout: 0` instruction with a note to run `ralph <spec-path> --from plan` in the foreground without aborting early.
   - Set `RALPH_BACKEND=opencode` in the invocation line (or export it in your shell profile).

#### Step 3 — Implement `lib/backends/opencode.sh`

1. **Model routing (`ralph_backend_model`):**
   Map phases to your configured OpenCode `provider/model` IDs (matching `opencode models` output). For reasoning phases (`RALPH_THINKING=max`), append `#high` or `#xhigh` if your provider defines model variants.

2. **Policy generation (`ralph_backend_write_policy`):**
   OpenCode V2 evaluates `permissions` in order and **the last matching rule wins** (opposite of first-match policies). Always place the broad `deny` first and narrow `allow` rules after it. A shell resource ending in ` *` matches both the bare command and commands with arguments.

   Write each phase policy as an OpenCode V2 agent definition (Markdown under `<spec_dir>/opencode/agents/` or JSONC under `agents.<id>.permissions`):

   - **No-bash phases (`revise`, `fix-plan`):**
     ```json
     [
       { "action": "shell", "resource": "*", "effect": "deny" },
       { "action": "subagent", "resource": "*", "effect": "deny" }
     ]
     ```
   - **Test-only phases (`verify`, `receive-review` — `kind=test`):**
     ```json
     [
       { "action": "shell", "resource": "*", "effect": "deny" },
       { "action": "shell", "resource": "<test_cmd> *", "effect": "allow" },
       { "action": "subagent", "resource": "*", "effect": "deny" }
     ]
     ```
   - **Full-review personas (`kind=fullreview`):**
     ```json
     [
       { "action": "shell", "resource": "*", "effect": "deny" },
       { "action": "shell", "resource": "git diff *", "effect": "allow" },
       { "action": "shell", "resource": "git log *", "effect": "allow" },
       { "action": "shell", "resource": "git show *", "effect": "allow" },
       { "action": "shell", "resource": "git status *", "effect": "allow" },
       { "action": "shell", "resource": "git ls-files *", "effect": "allow" },
       { "action": "shell", "resource": "git blame *", "effect": "allow" },
       { "action": "shell", "resource": "git rev-parse *", "effect": "allow" },
       { "action": "shell", "resource": "git merge-base *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * diff *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * log *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * show *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * status *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * ls-files *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * blame *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * rev-parse *", "effect": "allow" },
       { "action": "shell", "resource": "git -C * merge-base *", "effect": "allow" },
       { "action": "shell", "resource": "jq *", "effect": "allow" },
       { "action": "shell", "resource": "<test_cmd> *", "effect": "allow" },
       { "action": "subagent", "resource": "*", "effect": "deny" }
     ]
     ```
     *Note:* OpenCode V2 defaults `external_directory` to `allow`. If your global config restricts `external_directory`, append explicit `allow` rules for `<work_dir>/*`, `<spec_dir>/*`, and `<spec_parent>/*` for `external_directory`, `read`, and `edit`.
   - **Qodo phase (`kind=qodo`):**
     Deny `shell` `*`, then allow `<capture> *`, `qodo *`, `git *`, `jq *`, and `sleep *`.

   > **Warning:** Do not use V1 keys (`permission`, `bash`, `task`). OpenCode V2 uses `permissions`, `shell`, and `subagent`.

3. **Headless invocation (`ralph_backend_run`):**
   ```bash
   (
     cd "$(ralph_get repo_dir)" &&
     timeout --foreground -k 30s "$limit" \
       opencode run \
         --standalone \
         --archived \
         --auto \
         --format json \
         --model "$model" \
         --agent "$phase_agent" \
         "$(cat "$rendered")"
   ) | jq -nRr --unbuffered -f "$RALPH_LIB_DIR/backends/opencode-progress.jq"
   ```
   - `--standalone` starts an isolated private server per phase so environment variables and per-phase config do not bleed into your interactive OpenCode server.
   - `--archived` keeps headless phase sessions out of your interactive session inbox.
   - `--auto` auto-approves non-denied permissions in headless mode; explicit `deny` rules still block.

4. **Interactive Phase 1 (`ralph_backend_brainstorm_interactive`):**
   ```bash
   (
     cd "$(ralph_get repo_dir)" &&
     opencode mini --model "$model" --prompt "$(cat "$rendered")"
   )
   ralph_require_output "$out"
   ```

5. **Progress filter (`lib/backends/opencode-progress.jq`):**
   Capture one real run of `opencode run --standalone --format json "echo ok"` and map its NDJSON event types to the same compact line prefixes used by `omp-progress.jq` (`●`, `~`, `·`, `→`, `✗`, `✓`).

#### Step 4 — Gaps to Account For

- **Spend cap (`RALPH_MAX_COST_USD`):** `opencode run` does not enforce an `omp`-style `--max-cost` flag with exit code `3`. Track cumulative cost in the progress filter or document `RALPH_MAX_COST_USD` as unsupported on `opencode` (fail fast if set, or warn).
- **Project config discovery:** OpenCode merges `opencode.jsonc` files upward from `cwd` (`repo_dir`). Avoid writing temporary config files inside `repo_dir` (which would dirty the git tree). Place generated phase agents in a per-spec config directory or clean up strictly outside `repo_dir` (`<spec_dir>/opencode/`).

#### Step 5 — Verify

```bash
opencode models
RALPH_BACKEND=opencode RALPH_SKILLS_DIR=/path/to/skills ralph prepare path/to/spec.md
RALPH_BACKEND=opencode RALPH_SKILLS_DIR=/path/to/skills ralph path/to/spec.md
/usr/bin/bash tests/regress.sh --backend opencode
```

---

### 3. Claude Code (CLI + Anthropic-Compatible EnMaaS)

Claude Code (`claude -p`) matches Ralph's headless model closely: it natively supports `--add-dir`, `--tools`, `--effort`, `--max-budget-usd`, `--no-session-persistence`, `--settings`, and `stream-json`.

#### Step 1 — Configure EnMaaS Endpoint

Export your EnMaaS Anthropic-compatible endpoint variables (e.g. `ANTHROPIC_BASE_URL`, `ANTHROPIC_API_KEY` or `ANTHROPIC_AUTH_TOKEN`, per your EnMaaS setup) and confirm non-interactive execution:

```bash
claude -p --model claude-sonnet-5-5 --no-session-persistence "reply with OK"
```

**Model constraint:** Claude Code speaks the Anthropic Messages API. Unless your EnMaaS gateway translates non-Anthropic model IDs (`gemini-4-neon`, `glm-5-3`) behind Anthropic Messages endpoints, set `RALPH_MODEL_*` overrides in `lib/backends/claude.sh` to Claude models (for example, `claude-opus-5` for `plan` and `claude-sonnet-5-5` for the remaining phases).

#### Step 2 — Install Skills and `/ralph` Command

1. Load skills either by passing `--plugin-dir /path/to/infra_superpowers` on every `claude` invocation or installing the plugin in `~/.claude/`.
2. Copy `commands/ralph.md` to `~/.claude/commands/ralph.md`, replacing the `phase1-max-thinking` note with `/effort max` (or `claude --effort max`).

#### Step 3 — Implement `lib/backends/claude.sh`

1. **Tool list translation:**
   Map Ralph's lowercase tool names to Claude Code's capitalized built-ins:

   | Ralph tool | Claude Code `--tools` name |
   | --- | --- |
   | `read` | `Read` |
   | `write` | `Write` |
   | `edit` | `Edit` |
   | `bash` | `Bash` |
   | `grep` | `Grep` |
   | `glob` | `Glob` |

   Phases 4 (`revise`) and 10 (`fix-plan`) pass `--tools "Read,Write,Edit,Grep,Glob"` (no `Bash`).

2. **Policy generation (`ralph_backend_write_policy`):**
   Write a Claude settings JSON file passed via `--settings "$policy_file"` and combine it with `--permission-mode dontAsk` (any tool call not explicitly allowed is denied without prompting). **Never** pass `--dangerously-skip-permissions` on restricted phases (6–9).

   - **Test-only (`kind=test` — phases 6 & 9):**
     ```json
     {
       "permissions": {
         "allow": [
           "Read", "Write", "Edit", "Grep", "Glob",
           "Bash(<test_cmd>)",
           "Bash(<test_cmd> *)"
         ]
       }
     }
     ```
   - **Full-review (`kind=fullreview` — phase 7):**
     Allow `Read`, `Write`, `Edit`, `Grep`, `Glob`, `Bash(jq *)`, `Bash(<test_cmd>)`, `Bash(<test_cmd> *)`, plus `Bash(git <sub>)`, `Bash(git <sub> *)`, `Bash(git -C * <sub>)`, `Bash(git -C * <sub> *)` for `diff log show status ls-files blame rev-parse merge-base`.
   - **Qodo (`kind=qodo` — phase 8):**
     Allow `Read`, `Write`, `Edit`, `Grep`, `Glob`, `Bash(<capture> *)`, `Bash(qodo *)`, `Bash(git *)`, `Bash(jq *)`, `Bash(sleep *)`.
   - **Unrestricted phases (`brainstorm`, `plan`, `plan-testing`, `execute`):**
     Allow `Read`, `Write`, `Edit`, `Grep`, `Glob`, `Bash`.

   Validate every generated settings file with `jq . "$file" >/dev/null` before launch; `claude -p` silently ignores settings files that fail validation.

3. **Headless invocation (`ralph_backend_run`):**
   ```bash
   local args=(
     -p
     --output-format stream-json
     --verbose
     --no-session-persistence
     --add-dir "$(ralph_get work_dir)"
     --add-dir "$(ralph_get spec_dir)"
     --add-dir "$(dirname "$(ralph_get spec_path)")"
     --model "$model"
     --tools "$claude_tools"
     --permission-mode dontAsk
     --settings "$policy_file"
   )
   [ "$thinking" = max ] && args+=(--effort max)
   [ -n "${RALPH_MAX_COST_USD:-}" ] && args+=(--max-budget-usd "$RALPH_MAX_COST_USD")
   [ -n "${RALPH_CLAUDE_PLUGIN_DIR:-}" ] && args+=(--plugin-dir "$RALPH_CLAUDE_PLUGIN_DIR")

   (
     cd "$(ralph_get repo_dir)" &&
     timeout --foreground -k 30s "$limit" claude "${args[@]}" < "$rendered"
   ) | jq -nRr --unbuffered -f "$RALPH_LIB_DIR/backends/claude-progress.jq"
   ```

4. **Interactive Phase 1 (`ralph_backend_brainstorm_interactive`):**
   ```bash
   (
     cd "$(ralph_get repo_dir)" &&
     claude \
       --model "$model" \
       --effort max \
       --add-dir "$(ralph_get work_dir)" \
       --add-dir "$(ralph_get spec_dir)" \
       --add-dir "$(dirname "$(ralph_get spec_path)")" \
       "$(cat "$rendered")"
   )
   ralph_require_output "$out"
   ```

5. **Progress filter (`lib/backends/claude-progress.jq`):**
   Parse `stream-json` events (`system`, `assistant` content blocks `thinking`/`text`/`tool_use`, `user` `tool_result` errors, and `result` usage/cost) into Ralph's single-line format.

#### Step 4 — Gaps to Account For

- **Silent settings validation skip:** Always validate `--settings` JSON before running `claude -p`; malformed rules drop silently instead of failing closed.
- **Settings precedence:** Claude Code merges user/project settings with `--settings`. Pass `--setting-sources ""` or `--bare` only if local hooks/MCP servers interfere with deterministic phase runs (note `--bare` requires explicit `--plugin-dir` and `ANTHROPIC_API_KEY`).
- **Bash command timeout in Phase 8 (`qodo`):** Set `BASH_DEFAULT_TIMEOUT_MS` and `BASH_MAX_TIMEOUT_MS` in the Phase 8 environment so long `qodo review --deep --full` runs are not killed by Claude Code's default shell tool timeout.

#### Step 5 — Verify

```bash
claude -p --model claude-sonnet-5-5 --no-session-persistence --output-format stream-json --verbose "echo ok" | head -n 5
RALPH_BACKEND=claude RALPH_SKILLS_DIR=/path/to/skills ralph path/to/spec.md
/usr/bin/bash tests/regress.sh --backend claude
```

---

### 4. Codex CLI (OpenAI-Compatible EnMaaS)

Codex CLI (`codex exec`) supports headless JSONL streaming (`--json`), ephemeral sessions (`--ephemeral`), working-root selection (`-C`), extra writable directories (`--add-dir`), and config overrides (`-c`).

#### Step 1 — Configure EnMaaS Provider

Define your OpenAI-compatible EnMaaS profile in `~/.codex/config.toml` (or `$CODEX_HOME/<profile>.config.toml`) and verify:

```bash
codex exec --ephemeral --json -m gemini-4-neon "reply with OK"
```

#### Step 2 — Implement `lib/backends/codex.sh`

1. **Headless invocation (`ralph_backend_run`):**
   ```bash
   local args=(
     exec
     --json
     --ephemeral
     -C "$(ralph_get repo_dir)"
     --add-dir "$(ralph_get work_dir)"
     --add-dir "$(ralph_get spec_dir)"
     --add-dir "$(dirname "$(ralph_get spec_path)")"
     -m "$model"
     -s "$sandbox_mode"
   )
   [ -n "${RALPH_CODEX_PROFILE:-}" ] && args+=(-p "$RALPH_CODEX_PROFILE")
   [ "$thinking" = max ] && args+=(-c 'model_reasoning_effort="high"')

   timeout --foreground -k 30s "$limit" codex "${args[@]}" - < "$rendered" \
     | jq -nRr --unbuffered -f "$RALPH_LIB_DIR/backends/codex-progress.jq"
   ```

2. **Sandbox and policy caveat (important):**
   Phases 4, 6, 7, 8, 9, and 10 must **not** modify `repo_dir`, yet **must** write artifacts inside `spec_dir` (`review.md`, `plan-revised.md`, `fix-plan.md`, `fullreview/*.md`, `qodo-*.json`).
   - `-s read-only` blocks writing to `spec_dir` too; it can only be used if you capture stdout via `-o "$out"` and let the shell write the artifact (viable for phases 4 and 10, not for multi-file phase 7/8).
   - `-s workspace-write` allows writes inside `repo_dir` as well as `--add-dir` paths. To enforce Ralph's read-only repo guarantee on phases 6–9, pair `-s workspace-write` with Codex execpolicy `.rules` restricting shell commands AND add a post-phase `git status --porcelain` diff-fingerprint check in `lib/backends/codex.sh` that fails the phase if `repo_dir` changed during a review/planning phase.

3. **Interactive Phase 1 (`ralph_backend_brainstorm_interactive`):**
   ```bash
   codex -C "$(ralph_get repo_dir)" --add-dir "$(ralph_get spec_dir)" -m "$model" "$(cat "$rendered")"
   ralph_require_output "$out"
   ```

#### Step 3 — Gaps to Account For

- **No built-in `--max-cost` flag:** Fail fast or warn when `RALPH_MAX_COST_USD` is set.
- **No per-tool disable list like `--tools`:** Enforce tool restrictions via `-s`, execpolicy `.rules`, and post-phase `git status` invariant checks.
- **Qodo Phase 8:** Ensure `codex`'s shell timeout config allows long-running `bin/qodo-capture` runs.

#### Step 4 — Verify

```bash
codex exec --ephemeral --json -C . -m gemini-4-neon "reply with OK"
RALPH_BACKEND=codex RALPH_SKILLS_DIR=/path/to/skills ralph path/to/spec.md
/usr/bin/bash tests/regress.sh --backend codex
```

---

### 5. VS Code (IDE + Integrated Terminal / Chat Extensions)

#### Architectural Reality

VS Code GUI agent extensions (GitHub Copilot Chat, Cline, Roo Code, Continue) **cannot** replace the headless loop runner for phases 2–10:
- They expose no scriptable headless CLI with deterministic per-phase tool subsets (`revise`/`fix-plan` without shell), command-level bash allowlists (`verify`/`receive-review` locked to `<test_cmd>`, `fullreview` locked to read-only `git`), and process-group `timeout` enforcement.
- Running 10 phases + 10 review personas + multi-batch verification inside one IDE chat thread violates Ralph's fresh-context isolation invariant.

The supported VS Code workflow is **hybrid**:
- **Phase 1 (interactive brainstorm):** VS Code Chat *or* VS Code integrated terminal.
- **Phases 2–10 (headless loop):** VS Code integrated terminal driving a CLI backend (`pi`, `opencode`, `claude`, `codex`, or `omp`).
- **Live dashboard (`ralph watch`):** Split integrated terminal pane inside VS Code (no external GNOME Terminal window needed).
- **Review & commit:** VS Code Source Control diff view against `<base_commit>`.

#### Step 1 — Install One Headless CLI Backend

Complete the setup for **Pi**, **OpenCode**, **Claude Code**, **Codex CLI**, or **`omp`** above and confirm `ralph --help` works inside VS Code's integrated terminal (`Ctrl+\``).

#### Step 2 — Configure `.vscode/tasks.json`

Add workspace tasks in your parent work folder (or repo) so running, resuming, and watching Ralph's Loop require one Command Palette action (`Tasks: Run Task`). Set `RALPH_WATCH=0` so Ralph does not spawn an external GNOME Terminal window outside VS Code:

```json
{
  "version": "2.0.0",
  "inputs": [
    {
      "id": "specPath",
      "type": "promptString",
      "description": "Path to Ralph spec file (e.g. specs/my-feature.md)"
    }
  ],
  "tasks": [
    {
      "label": "Ralph: Run Loop (from Phase 1)",
      "type": "shell",
      "command": "ralph",
      "args": ["${input:specPath}"],
      "options": {
        "env": {
          "RALPH_BACKEND": "opencode",
          "RALPH_WATCH": "0"
        }
      },
      "presentation": { "reveal": "always", "panel": "dedicated" },
      "problemMatcher": []
    },
    {
      "label": "Ralph: Run Loop (--from plan)",
      "type": "shell",
      "command": "ralph",
      "args": ["${input:specPath}", "--from", "plan"],
      "options": {
        "env": {
          "RALPH_BACKEND": "opencode",
          "RALPH_WATCH": "0"
        }
      },
      "presentation": { "reveal": "always", "panel": "dedicated" },
      "problemMatcher": []
    },
    {
      "label": "Ralph: Watch Dashboard",
      "type": "shell",
      "command": "ralph",
      "args": ["watch", "${input:specPath}"],
      "presentation": {
        "reveal": "always",
        "panel": "dedicated",
        "group": "ralph"
      },
      "problemMatcher": []
    }
  ]
}
```

#### Step 3 — Optional: Run Phase 1 Inside VS Code Chat

If you prefer conducting the interactive brainstorm inside VS Code's built-in Chat (Copilot / Cline / OpenCode extension) instead of the terminal:

1. In a terminal, render the Phase 1 prompt without creating a branch or lock:
   ```bash
   ralph prepare path/to/spec.md
   ```
   Copy the printed `prompt=` and `reviewed_spec=` paths.
2. Add a reusable prompt file (for Copilot Chat: `.github/prompts/ralph-brainstorm.prompt.md`) instructing the IDE agent to:
   - read the `prompt=` file and the required `brainstorming` `SKILL.md` file,
   - explore the repository before asking clarifying questions,
   - write only the `reviewed_spec=` file after your explicit approval (never edit repository files),
   - stop once `spec-reviewed.md` is approved.
3. Run the VS Code task **Ralph: Run Loop (`--from plan`)** in one terminal pane and **Ralph: Watch Dashboard** in a split pane beside it.

#### Step 4 — Inspect and Commit in VS Code

When the loop reaches `complete` (or `halted`):
1. Open `<spec_dir>/iter-N/review.md` in VS Code to inspect verdicts and any `needs-discussion` items.
2. Open VS Code's **Source Control** panel to review every modified and untracked file on `ralph/<spec-name>` (nothing has been committed).
3. Stage and commit manually when satisfied.

#### Step 5 — Verify

1. Run `ralph prepare path/to/spec.md` in VS Code's integrated terminal; confirm `prompt=` renders with zero `{{` placeholders.
2. Start **Ralph: Watch Dashboard** in a split pane; confirm the waiting frame renders cleanly inside VS Code's terminal emulator.
3. Start **Ralph: Run Loop (`--from plan`)** with `RALPH_WATCH=0`; confirm no external GNOME Terminal window opens and the dashboard transitions live once `state.json` appears.

---

## Part 3: Acceptance Checklist for Any New Backend

Before declaring a client migration complete, verify every invariant below:

1. **Tool isolation:** Phases 4 (`revise`) and 10 (`fix-plan`) have no shell execution capability.
2. **Test-only cage:** Phases 6 (`verify`) and 9 (`receive-review`) can run only `<test_cmd>` and `<test_cmd> *`; any other shell command is denied.
3. **Read-only full review:** Phase 7 (`fullreview`) permits only read-only `git` subcommands, `jq`, and `<test_cmd>`, and leaves `repo_dir` unmodified.
4. **Qodo foreground execution:** Phase 8 (`qodo`) runs `bin/qodo-capture` synchronously without timing out prematurely or abandoning background jobs.
5. **Completion marker enforcement:** A session that exits 0 without appending `<!-- ralph:done <token> -->` fails every phase except Phase 5 (`execute`).
6. **Hard wall-clock ceiling:** `timeout --foreground -k 30s` terminates hung sessions and `Ctrl-C` triggers `justfile`'s `INT` trap to mark the active phase `failed` and release `.lock`.
7. **Regression suite green:** `/usr/bin/bash tests/regress.sh` passes with zero failures against the new backend stub.
