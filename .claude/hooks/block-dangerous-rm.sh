#!/usr/bin/env bash
# Hook: block-dangerous-rm.sh (PreToolUse on Bash and PowerShell)
# Purpose: Blocks recursive/forced deletes of critical infrastructure directories.
# Why: Accidentally deleting terraform/, k8s/, or .github/ means
#      losing all infrastructure code. Git can recover it, but the blast radius
#      of an accidental 'rm -rf terraform/' is too high to leave unguarded.
# How: Looks for a delete command (rm, Remove-Item and its aliases, cmd's rmdir)
#      with a recursive/force flag and a protected directory in the same pipeline.
#      Exits 2 to deny execution; the reason goes to stderr, which Claude sees.
# Test: bash .claude/hooks/test-hooks.sh

set -euo pipefail

COMMAND=$(jq -r '.tool_input.command // empty' | tr -d '\r')

if [ -z "$COMMAND" ]; then
  exit 0
fi

# Join continued lines (backslash in Bash, backtick in PowerShell)
COMMAND=${COMMAND//\\$'\n'/ }
COMMAND=${COMMAND//\`$'\n'/ }

# Blocking messages must go to stderr
exec >&2

# Regex building blocks. All matching ignores case, because PowerShell does.
SQ="'"
DELETE="(^|[[:space:]|({/\\\"${SQ}])(rm|rmdir|rd|del|erase|ri|remove-item)(\.exe)?"
# -rf, -r, -f, --recursive, --force | -Recurse, -Force, -fo | cmd's /s
FLAG="[[:space:]](-r[a-z]*|-fo(r|rc|rce)?|-[ivd]*[rf][ivdrf]*|--recursive|--force|/s)([[:space:]:)}\"${SQ}]|\$)"
# Protected directories — these contain all our infrastructure code
PROTECTED="terraform|k8s|helm|helm-values|\.github|docs|scripts|\.claude"
TARGET="(^|[[:space:]/\\\"${SQ},=(])(\.[/\\])?(${PROTECTED})([[:space:]/\\\"${SQ},)*]|\$)"

# Split at ; and & but keep pipelines whole, so that
# 'Get-ChildItem terraform | Remove-Item -Recurse' is caught too
if tr ';&' '\n\n' <<<"$COMMAND" \
  | grep -iE "${DELETE}([[:space:]].*)?${FLAG}" \
  | grep -iE "$TARGET" >/dev/null; then
  echo "BLOCKED: Recursive or forced delete of a protected directory."
  echo ""
  echo "Protected: terraform/ k8s/ helm/ helm-values/ .github/ docs/ scripts/ .claude/"
  echo "These directories contain critical infrastructure code."
  echo "If you need to remove specific files, delete them individually."
  echo "If you need to reset a directory, use 'git checkout -- <dir>/'."
  exit 2
fi

# Allow all other commands
exit 0
