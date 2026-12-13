#!/usr/bin/env bash
# Phase-to-model routing. Single source of truth, overridable per run via env vars:
#   RALPH_MODEL_DEFAULT  All phases except plan and execute, plus fullreview persona
#                        subagents (default: enmaas-glm-5-3/rits/thinkingmachines/Inkling-2-Small)
#   RALPH_MODEL_PLAN     Phase 2: plan (default: anthropic-enmaas/claude-opus-5)
#   RALPH_MODEL_EXECUTE  Phase 5: execute (default: enmaas-glm-5-3/rits/zai-org/glm-5-3)
# Empty env var values fall back to the defaults.

# ralph_model <phase>
# Prints the concrete <provider>/<model> selector for <phase>, or prints an error
# to stderr and returns 1 if <phase> has no mapping.
ralph_model() {
    case "$1" in
        brainstorm|plan-testing|revise|verify|fullreview|qodo|receive-review|fix-plan)
            printf '%s\n' "${RALPH_MODEL_DEFAULT:-enmaas-glm-5-3/rits/thinkingmachines/Inkling-2-Small}" ;;
        plan)
            printf '%s\n' "${RALPH_MODEL_PLAN:-anthropic-enmaas/claude-opus-5}" ;;
        execute)
            printf '%s\n' "${RALPH_MODEL_EXECUTE:-enmaas-glm-5-3/rits/zai-org/glm-5-3}" ;;
        *)
            echo "ERROR: no model mapped for phase '$1'" >&2
            return 1 ;;
    esac
}
