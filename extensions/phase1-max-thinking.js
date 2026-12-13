// Ralph's Loop phase 1: keep the session at the model's top effort.
//
// omp resolves `auto` thinking once per user turn, and only a turn whose prompt
// carries the standalone `ultrathink` keyword resolves to `max`. Phase 1 is a
// conversation: the rendered template's keyword covers its first turn, but the
// human's answers arrive as later turns without it.
//
// This extension records a session as phase 1 when the phase-1 prompt appears,
// then appends the keyword to later human submissions. It never rewrites slash
// commands, and drops the flag once the reviewed spec is written or the loop
// starts, so the rest of the session is untouched. `auto` stays configured.

const markers = ["Ralph's Loop — Phase 1", "Phase 1 — interactive brainstorm"];
const phase1Sessions = new Set();
const SLASH_COMMAND = /^\s*\//;

function isPhase1Prompt(text) {
  return markers.some((marker) => text.includes(marker));
}

function sessionId(ctx) {
  try {
    return ctx?.sessionManager?.getSessionId();
  } catch {
    return undefined;
  }
}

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
    // Slash commands are omp commands, not prose. Rewriting one turns it into
    // text: `/exit ultrathink` no longer exits.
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
