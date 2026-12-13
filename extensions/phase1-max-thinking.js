/**
 * @file Ralph's Loop phase-1 `omp` extension: keep multi-turn brainstorming at max thinking effort.
 *
 * `omp` resolves `--thinking auto` once per user turn and escalates a turn to `max` only when
 * the submitted prompt contains the standalone keyword `ultrathink`. Phase 1 is an interactive
 * conversation: the initial prompt already contains `ultrathink`, but subsequent human replies
 * do not. This extension tracks active phase-1 sessions by session ID and appends `ultrathink`
 * to follow-up prose turns while leaving the session's thinking setting at `auto`.
 *
 * Loading paths:
 * - CLI interactive path (`justfile`, `brainstorm` recipe): passed explicitly via
 *   `--thinking auto --extension "$RALPH_INSTALL_DIR/extensions/phase1-max-thinking.js"` with
 *   rendered `templates/1-brainstorm.md` as the positional prompt (detected in `before_agent_start`).
 * - `/ralph` slash command (`install.sh`, `commands/ralph.md`): symlinked by `install.sh` into
 *   `<omp-agent-dir>/extensions/phase1-max-thinking.js` and auto-loaded by `omp` (initial command
 *   body detected in `input`).
 *
 * Lifecycle & caveats:
 * - Slash commands (leading `/`) and turns already containing standalone `ultrathink` are never
 *   rewritten.
 * - Tracking ends when a `write`/`edit` tool call targets `*spec-reviewed.md` or a `bash` tool
 *   call invokes `ralph ... --from plan` (space or `=`).
 * - Tracking is in-memory per `omp` process; abandoning phase 1 without hitting a stop trigger
 *   keeps appending `ultrathink` for the remainder of that session.
 * - Requires session thinking to be `auto` for `ultrathink` to escalate to `max` (see
 *   `commands/ralph.md` Rules for the manual fallback).
 */

// Prompt substrings identifying phase-1 start:
// - "Ralph's Loop — Phase 1": heading in templates/1-brainstorm.md (CLI interactive path)
// - "Phase 1 — interactive brainstorm": heading in commands/ralph.md (/ralph command path)
const markers = ["Ralph's Loop — Phase 1", "Phase 1 — interactive brainstorm"];
const phase1Sessions = new Set();
const SLASH_COMMAND = /^\s*\//;

/**
 * Check whether prompt text contains a Ralph phase-1 start marker.
 *
 * @param {string} text - Prompt or user input text to inspect.
 * @returns {boolean} True when any known phase-1 marker appears in `text`.
 */
function isPhase1Prompt(text) {
  return markers.some((marker) => text.includes(marker));
}

/**
 * Safely read the active `omp` session identifier from hook context.
 *
 * @param {object} ctx - Extension event context provided by `omp`.
 * @returns {string | undefined} Session ID, or `undefined` if unavailable or throwing.
 */
function sessionId(ctx) {
  try {
    return ctx?.sessionManager?.getSessionId();
  } catch {
    return undefined;
  }
}

/**
 * Register Ralph phase-1 thinking hooks on the `omp` extension host.
 *
 * Hooks registered via `pi.on`:
 * - `before_agent_start`: marks the session active on CLI launches whose positional prompt
 *   bypasses `input`.
 * - `input`: marks the session active on `/ralph` expansion and appends `ultrathink` to later
 *   non-command human turns.
 * - `tool_call`: clears the session flag once `spec-reviewed.md` is written/edited or
 *   `ralph ... --from plan` starts phases 2–10.
 *
 * @param {object} pi - `omp` extension API host exposing `on(eventName, handler)`.
 */
export default function (pi) {
  // Covers the CLI path, where the template is the first prompt and never passes
  // through `input`.
  pi.on("before_agent_start", async (event, ctx) => {
    const id = sessionId(ctx);
    const prompt = typeof event?.prompt === "string" ? event.prompt : "";
    if (id && isPhase1Prompt(prompt)) phase1Sessions.add(id);
  });

  // Covers `/ralph`, where the command body is the first submission, and every
  // human answer after either path.
  pi.on("input", async (event, ctx) => {
    const id = sessionId(ctx);
    if (!id) return;
    const text = typeof event?.text === "string" ? event.text : "";
    if (isPhase1Prompt(text)) {
      phase1Sessions.add(id);
      return;
    }
    // Slash commands are omp commands, not prose. Rewriting `/exit` into
    // `/exit ultrathink` doesn't exit — it turns a polite goodbye into an
    // existential hostage situation where the model ponders why you wish to leave.
    if (SLASH_COMMAND.test(text)) return;
    if (!phase1Sessions.has(id) || /\bultrathink\b/.test(text)) return;
    return { text: `${text} ultrathink` };
  });

  // Phase 1 ends when the reviewed spec is written or the deterministic run
  // starts. Dropping the flag here keeps later work in the same session intact.
  pi.on("tool_call", async (event, ctx) => {
    const id = sessionId(ctx);
    if (!id || !phase1Sessions.has(id)) return;
    const name = event?.toolName;
    const input = event?.input ?? {};
    if (
      (name === "write" || name === "edit") &&
      typeof input.path === "string" &&
      input.path.endsWith("spec-reviewed.md")
    ) {
      phase1Sessions.delete(id);
      return;
    }
    if (
      name === "bash" &&
      typeof input.command === "string" &&
      /\bralph\b[^\n]*--from[=\s]+plan\b/.test(input.command)
    ) {
      phase1Sessions.delete(id);
    }
  });
}
