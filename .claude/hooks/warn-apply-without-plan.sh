#!/usr/bin/env bash
# Hook: warn-apply-without-plan.sh (PreToolUse on Bash and PowerShell)
# Purpose: Asks the user before running 'terraform apply' without a saved plan file.
# Why: Running 'terraform apply' without a plan can make unexpected changes.
#      The safe workflow is: plan -out plan.out → review → apply plan.out.
#      This hook doesn't block — it escalates to ask the user for confirmation.
# How: Checks if 'terraform apply' or 'terragrunt apply' is run without a
#      .out/.tfplan file. If so, prints a JSON "ask" decision and exits 0.
#      (Exit 1 would NOT ask: Claude Code treats it as a failed hook.)
#      Print nothing else to stdout, or the JSON becomes invalid.
# Test: bash .claude/hooks/test-hooks.sh

set -euo pipefail

COMMAND=$(jq -r '.tool_input.command // empty' | tr -d '\r')

# Fast exit for commands this hook has no opinion on
case "${COMMAND,,}" in
  *terraform* | *terragrunt*) ;;
  *) exit 0 ;;
esac

# Join continued lines (backslash in Bash, backtick in PowerShell)
COMMAND=${COMMAND//\\$'\n'/ }
COMMAND=${COMMAND//\`$'\n'/ }

# Regex building blocks (same as block-destroy.sh)
SQ="'"
OPT="\"-[^\"]*\"|${SQ}-[^${SQ}]*${SQ}|-([^[:space:]\"${SQ}]|\"[^\"]*\"|${SQ}[^${SQ}]*${SQ})+"
TF="(terraform|terragrunt)(\.exe)?[\"${SQ}]?([[:space:]]+(${OPT}|run-all|run))*[[:space:]]+"

# Every apply in the command needs its own plan file. '>' ends the match, so a
# redirect such as '> apply.out' does not count as a plan.
UNPLANNED=$(grep -ioE "${TF}apply([[:space:])\"${SQ}][^;|&>]*|[;|&>]|\$)" <<<"$COMMAND" \
  | grep -viE "\.(out|tfplan)([[:space:])\"${SQ}]|\$)" || true)

if [ -n "$UNPLANNED" ]; then
  jq -n --arg reason "'terraform apply' without a saved plan file: Terraform will re-plan at apply time, so the changes may differ from what was reviewed. Recommended: terraform plan -out plan.out, review it, then terraform apply plan.out." '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "ask",
      permissionDecisionReason: $reason
    }
  }'
fi

exit 0
