#!/usr/bin/env bash
# Hook: block-secret-commit.sh (PreToolUse on Bash and PowerShell)
# Purpose: Blocks git add/commit of files that may contain secrets.
# Why: Committing .env files, *.tfvars, credentials, or key files to git is a
#      security incident. Once pushed, secrets are in git history forever
#      (even after deletion). Prevention is much cheaper than rotation.
# How: Checks if the command is a git add or git commit, then scans for
#      secret-like filenames OR dangerous bulk-add patterns.
#      Exits 2 to deny; the reason goes to stderr, which Claude sees.
# Test: bash .claude/hooks/test-hooks.sh

set -euo pipefail

COMMAND=$(jq -r '.tool_input.command // empty' | tr -d '\r')

# Fast exit for commands this hook has no opinion on
case "${COMMAND,,}" in
  *git*) ;;
  *) exit 0 ;;
esac

# Join continued lines (backslash in Bash, backtick in PowerShell)
COMMAND=${COMMAND//\\$'\n'/ }
COMMAND=${COMMAND//\`$'\n'/ }

# Blocking messages must go to stderr
exec >&2

# Regex building blocks. All matching ignores case, because PowerShell does.
SQ="'"
# git, plus any global options before the subcommand (e.g. git -C dir add)
GIT="git(\.exe)?[\"${SQ}]?([[:space:]]+(-C[[:space:]]+(\"[^\"]*\"|${SQ}[^${SQ}]*${SQ}|[^[:space:]]+)|-[^[:space:]]+))*[[:space:]]+"
END="([[:space:];|&),\"${SQ}]|\$)"

# Only check git add and git commit commands
if ! grep -qiE "${GIT}(add|stage|commit)${END}" <<<"$COMMAND"; then
  exit 0
fi

# BLOCK 1: Catch bulk adds that could sweep in secret files
# 'git add .', 'git add -A', 'git add --all', 'git add *' stage everything.
# The END boundary keeps 'git add .gitignore' and 'git add ./docs/x.md' allowed.
if grep -qiE "${GIT}(add|stage)([[:space:]][^;|&]*)?[[:space:]][\"${SQ}]?(-[a-z]*a[a-z]*|--all|\.[/\\]?|\*)${END}" <<<"$COMMAND"; then
  echo "BLOCKED: 'git add .' / 'git add -A' can accidentally stage secret files."
  echo ""
  echo "Instead, add files explicitly by name:"
  echo "  git add terraform/modules/vpc/main.tf terraform/modules/vpc/variables.tf"
  echo ""
  echo "Or use 'git add -p' interactively in your terminal to review each change."
  echo "This protects against accidentally committing .env, .tfvars, .pem, etc."
  exit 2
fi

# BLOCK 2: Check for specific secret-like filenames in the command
# These match actual secret FILES, not infrastructure code about secrets:
# terraform/modules/secrets/ and *.tfvars.example stay allowed.
SECRET_FILES="\.(env|tfvars|pem|key|p12|pfx)(/|${END})|kubeconfig|aws-credentials|credentials\.(json|yaml)"

if MATCH=$(grep -ioE "[^[:space:]\"${SQ}]*(${SECRET_FILES})" <<<"$COMMAND"); then
  echo "BLOCKED: Detected potential secret file in git command."
  echo ""
  echo "The command appears to stage or commit: ${MATCH}"
  echo ""
  echo "Files that may contain secrets should NEVER be committed to git."
  echo "Instead:"
  echo "  - Add the file to .gitignore"
  echo "  - Store secrets in AWS Secrets Manager"
  echo "  - Use terraform.tfvars.example with placeholder values"
  echo ""
  echo "If this is a false positive, run the git command directly in your terminal."
  exit 2
fi

exit 0
