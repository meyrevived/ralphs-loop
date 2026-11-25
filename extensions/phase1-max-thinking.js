// Ralph's Loop phase 1: keep the session at the model's top effort.
//
// omp resolves `auto` thinking once per user turn, and only a turn whose prompt
// carries the standalone `ultrathink` keyword resolves to `max`. Phase 1 is a
// conversation: the rendered template's keyword covers its first turn, but the
// human's answers arrive as later turns without it.
//
// This extension records a session as phase 1 when the phase-1 prompt appears,
// then appends the keyword to every later submission. `auto` stays configured,
// and every turn still resolves to the model's ceiling.

const markers = ["Ralph's Loop — Phase 1", "Phase 1 — interactive brainstorm"];
const phase1Sessions = new Set();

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
    if (isPhase1Prompt(text)) phase1Sessions.add(id);
    if (!phase1Sessions.has(id) || /\bultrathink\b/.test(text)) return;
    return { text: `${text} ultrathink` };
  });
}
