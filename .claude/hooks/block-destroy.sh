#!/usr/bin/env bash
# Hook: block-destroy.sh (PreToolUse on Bash and PowerShell)
# Purpose: Prevents 'terraform destroy' from running. This is a HARD BLOCK.
# Why: Destroy is irreversible. In a shared AWS account, accidental destroy
#      can delete VPCs, EKS clusters, RDS databases — causing hours of downtime.
# How: Reads the tool input JSON from stdin, extracts the command, and checks for
#      Terraform destroys and for kubectl deletes in production.
#      Exits 2 to deny execution; the reason goes to stderr, which Claude sees.
# Test: bash .claude/hooks/test-hooks.sh

set -euo pipefail

# Claude Code passes tool input as JSON on stdin (jq on Windows may emit CRs)
COMMAND=$(jq -r '.tool_input.command // empty' | tr -d '\r')

# Fast exit for commands this hook has no opinion on
case "${COMMAND,,}" in
  *terraform* | *terragrunt* | *kubectl*) ;;
  *) exit 0 ;;
esac

# Join continued lines (backslash in Bash, backtick in PowerShell)
COMMAND=${COMMAND//\\$'\n'/ }
COMMAND=${COMMAND//\`$'\n'/ }

# Blocking messages must go to stderr
exec >&2

# Regex building blocks. All matching ignores case, because PowerShell does.
SQ="'"
# One global option, possibly quoted: -chdir=dir, -chdir="my dir", "-chdir=dir"
OPT="\"-[^\"]*\"|${SQ}-[^${SQ}]*${SQ}|-([^[:space:]\"${SQ}]|\"[^\"]*\"|${SQ}[^${SQ}]*${SQ})+"
# terraform/terragrunt, plus any global options before the subcommand
TF="(terraform|terragrunt)(\.exe)?[\"${SQ}]?([[:space:]]+(${OPT}|run-all|run))*[[:space:]]+"
END="([[:space:];|&)\"${SQ}]|\$)"

if grep -qiE "${TF}destroy${END}" <<<"$COMMAND"; then
  echo "BLOCKED: 'terraform destroy' is not allowed via Claude Code."
  echo ""
  echo "Destroying infrastructure must be done manually with explicit human oversight:"
  echo "  1. Run 'terraform plan -destroy' to review what will be destroyed"
  echo "  2. Review the plan carefully"
  echo "  3. Run 'terraform destroy' directly in your terminal (not via Claude)"
  echo ""
  echo "This safety hook exists because destroy is irreversible and can cause"
  echo "significant downtime if run accidentally."
  exit 2
fi

# 'terraform apply -destroy' is the alternative destroy syntax
if grep -qiE "${TF}apply[[:space:]][^;|&]*-destroy" <<<"$COMMAND"; then
  echo "BLOCKED: 'terraform apply -destroy' is equivalent to 'terraform destroy'."
  echo ""
  echo "This syntax destroys all resources. Use your terminal directly if intentional."
  exit 2
fi

# A SAVED destroy plan would later run as a harmless-looking 'terraform apply x.out'.
# Reviewing with 'plan -destroy' (no -out) stays allowed.
if grep -ioE "${TF}plan[[:space:]][^;|&]*" <<<"$COMMAND" \
  | grep -iE -- '-destroy' | grep -iE -- '-out' >/dev/null; then
  echo "BLOCKED: Saving a destroy plan ('plan -destroy -out') is not allowed via Claude Code."
  echo ""
  echo "Applying that file would destroy everything. To only review, leave out '-out'."
  exit 2
fi

# kubectl deletes; flags may come before or after the 'delete' verb
KUBE_DELETE=$(grep -ioE "kubectl(\.exe)?[\"${SQ}]?[[:space:]][^;|&]*" <<<"$COMMAND" \
  | grep -iE '[[:space:]]delete[[:space:]]' || true)

if grep -qiE "delete[[:space:]]+(.*[[:space:]])?(namespaces?|ns)([[:space:]/]|[[:space:]].*[[:space:]])[\"${SQ}]?petclinic-prod" <<<"$KUBE_DELETE"; then
  echo "BLOCKED: Deleting the production namespace is not allowed via Claude Code."
  echo ""
  echo "This would destroy ALL resources in petclinic-prod (deployments, services,"
  echo "configmaps, secrets, ingress, PVCs — everything)."
  echo ""
  echo "If you need to do this, run it directly in your terminal with full awareness."
  exit 2
fi

CRITICAL="all|deployments?|deploy|services?|svc|ingress(es)?|ing|secrets?|configmaps?|cm|pvc|persistentvolumeclaims?|daemonsets?|ds|statefulsets?|sts"
if grep -iE "delete[[:space:]]+(.*[[:space:],])?(${CRITICAL})([[:space:]/,.]|\$)" <<<"$KUBE_DELETE" \
  | grep -iE -- "(-n|--namespace)[=[:space:]\"${SQ}]*petclinic-prod" >/dev/null; then
  echo "BLOCKED: Deleting critical resources in petclinic-prod is not allowed via Claude Code."
  echo ""
  echo "Deleting resources in production can cause downtime. If intentional:"
  echo "  1. Verify the impact first with 'kubectl get ... -n petclinic-prod'"
  echo "  2. Run the command directly in your terminal"
  exit 2
fi

# Allow all other commands
exit 0
