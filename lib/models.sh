#!/usr/bin/env bash
# Model routing. One place, overridable per run through the environment.

# Prints the concrete provider/model selector for <phase>.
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
