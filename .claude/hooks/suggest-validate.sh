#!/usr/bin/env bash
# Hook: suggest-validate.sh (PostToolUse on Write|Edit)
# Purpose: After editing infrastructure files, suggests running validation.
# Why: Terraform and K8s YAML files can have subtle errors that only validation catches.
#      Running validate after every edit catches errors early, before plan/apply/deploy.
# How: Checks the edited file path and returns the matching tip as JSON in
#      'additionalContext', which Claude Code passes to Claude. Plain text on
#      stdout would reach nobody. Purely informational — never blocks.
# Test: bash .claude/hooks/test-hooks.sh

set -euo pipefail

# Both the Write and Edit tools use .tool_input.file_path
FILE_PATH=$(jq -r '.tool_input.file_path // empty' | tr -d '\r')
# On Windows the path has backslashes; the checks below expect forward slashes
FILE_PATH=${FILE_PATH//\\//}

TIP=""

case "$FILE_PATH" in
  *.tf)
    TIP="You edited a Terraform file. Run 'terraform validate' in $(dirname "$FILE_PATH")/ to check for errors, and 'terraform fmt -check' to verify formatting."
    ;;
  *.github/workflows/*.yaml | *.github/workflows/*.yml)
    TIP="You edited a GitHub Actions workflow. Review it with the pipeline-reviewer agent before committing. Validate locally with 'act --dryrun' (if installed) or push to a feature branch to test."
    ;;
  *helm/*.yaml | *helm/*.yml | *helm/*.tpl | *helm-values/*.yaml | *helm-values/*.yml | *helm-values/*.tpl)
    TIP="You edited a Helm file. Validate with: helm template petclinic helm/petclinic-service/ -f helm-values/{service}.yaml -f helm-values/{env}.yaml and: helm lint helm/petclinic-service/ -f helm-values/{service}.yaml -f helm-values/{env}.yaml"
    ;;
  *k8s/*.yaml | *k8s/*.yml)
    TIP="You edited a K8s manifest. Run 'kubectl apply --dry-run=client -f ${FILE_PATH}' to validate."
    ;;
esac

if [ -n "$TIP" ]; then
  jq -n --arg tip "Tip: $TIP" '{
    hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $tip}
  }'
fi

exit 0
