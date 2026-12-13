#!/usr/bin/env bash
# Phase-to-model routing. Single source of truth, overridable per run via env vars:
#   RALPH_MODEL_BRAINSTORM      Phase 1: brainstorm (default: anthropic-enmaas/claude-sonnet-5-5)
#   RALPH_MODEL_PLAN            Phase 2: plan (default: anthropic-enmaas/claude-opus-5)
#   RALPH_MODEL_PLAN_TESTING    Phase 3: plan-testing (default: openai-enmaas/gemini-4-neon)
#   RALPH_MODEL_REVISE          Phase 4: revise (default: openai-enmaas/gemini-4-neon)
#   RALPH_MODEL_EXECUTE         Phase 5: execute (default: enmaas-glm-5-3/rits/zai-org/glm-5-3)
#   RALPH_MODEL_VERIFY          Phase 6: verify (default: openai-enmaas/gemini-4-neon)
#   RALPH_MODEL_FULLREVIEW      Phase 7: fullreview + persona subagents (default: anthropic-enmaas/claude-sonnet-5-5)
#   RALPH_MODEL_QODO            Phase 8: qodo (default: anthropic-enmaas/claude-sonnet-5-5)
#   RALPH_MODEL_RECEIVE_REVIEW  Phase 9: receive-review (default: anthropic-enmaas/claude-sonnet-5-5)
#   RALPH_MODEL_FIX_PLAN        Phase 10: fix-plan (default: openai-enmaas/gemini-4-neon)
#   RALPH_MODEL_DEFAULT         Fallback override for all phases except plan and execute
#                               when the phase-specific variable is unset or empty.
# Empty env var values fall back to the next level / built-in default.

# ralph_model <phase>
# Prints the concrete <provider>/<model> selector for <phase>, or prints an error
# to stderr and returns 1 if <phase> has no mapping.
ralph_model() {
    case "$1" in
        brainstorm)
            printf '%s\n' "${RALPH_MODEL_BRAINSTORM:-${RALPH_MODEL_DEFAULT:-anthropic-enmaas/claude-sonnet-5-5}}" ;;
        plan)
            printf '%s\n' "${RALPH_MODEL_PLAN:-anthropic-enmaas/claude-opus-5}" ;;
        plan-testing)
            printf '%s\n' "${RALPH_MODEL_PLAN_TESTING:-${RALPH_MODEL_DEFAULT:-openai-enmaas/gemini-4-neon}}" ;;
        revise)
            printf '%s\n' "${RALPH_MODEL_REVISE:-${RALPH_MODEL_DEFAULT:-openai-enmaas/gemini-4-neon}}" ;;
        execute)
            printf '%s\n' "${RALPH_MODEL_EXECUTE:-enmaas-glm-5-3/rits/zai-org/glm-5-3}" ;;
        verify)
            printf '%s\n' "${RALPH_MODEL_VERIFY:-${RALPH_MODEL_DEFAULT:-openai-enmaas/gemini-4-neon}}" ;;
        fullreview)
            printf '%s\n' "${RALPH_MODEL_FULLREVIEW:-${RALPH_MODEL_DEFAULT:-anthropic-enmaas/claude-sonnet-5-5}}" ;;
        qodo)
            printf '%s\n' "${RALPH_MODEL_QODO:-${RALPH_MODEL_DEFAULT:-anthropic-enmaas/claude-sonnet-5-5}}" ;;
        receive-review)
            printf '%s\n' "${RALPH_MODEL_RECEIVE_REVIEW:-${RALPH_MODEL_DEFAULT:-anthropic-enmaas/claude-sonnet-5-5}}" ;;
        fix-plan)
            printf '%s\n' "${RALPH_MODEL_FIX_PLAN:-${RALPH_MODEL_DEFAULT:-openai-enmaas/gemini-4-neon}}" ;;
        *)
            echo "ERROR: no model mapped for phase '$1'" >&2
            return 1 ;;
    esac
}
