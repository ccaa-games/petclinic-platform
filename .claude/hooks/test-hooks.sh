#!/usr/bin/env bash
# Tests for the safety hooks in this directory.
# Purpose: Feeds sample commands to each hook as JSON and checks the decision.
#          The sample commands are NEVER executed.
# Usage:   bash .claude/hooks/test-hooks.sh     (on Windows: from Git Bash)
# Exit:    0 if everything passes, 1 otherwise.

set -uo pipefail

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HOOKS/../.." && pwd)"
SETTINGS="$ROOT/.claude/settings.json"

PASS=0
FAIL=0

ok()  { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; }

# check <block|ask|allow> <hook> <command>
check() {
  local want="$1" hook="$2" cmd="$3" out rc got
  out=$(jq -n --arg c "$cmd" '{tool_name: "PowerShell", tool_input: {command: $c}}' \
    | bash "$HOOKS/$hook.sh" 2>"$ERR")
  rc=$?

  if [ "$rc" -eq 2 ] && [ -s "$ERR" ]; then
    got=block
  elif [ "$rc" -eq 2 ]; then
    got="block-without-reason"
  elif [ "$rc" -eq 0 ] && [ -z "$out" ]; then
    got=allow
  elif [ "$rc" -eq 0 ] && jq -e '.hookSpecificOutput
      | .hookEventName == "PreToolUse" and .permissionDecision == "ask"
        and (.permissionDecisionReason | length > 0)' <<<"$out" >/dev/null 2>&1; then
    got=ask
  else
    got="unexpected(exit $rc)"
  fi

  if [ "$got" = "$want" ]; then ok; else bad "$hook: want $want, got $got: $cmd"; fi
}

# --- block-destroy ---------------------------------------------------------
section_1() {
H=block-destroy
check block $H 'terraform destroy'
check block $H 'terraform.exe destroy'
check block $H 'Terraform Destroy'
check block $H 'terraform destroy -auto-approve'
check block $H 'cd terraform/environments/dev && terraform destroy'
check block $H 'terraform -chdir=terraform/environments/dev destroy'
check block $H 'terraform -chdir="my envs/dev" destroy'
check block $H 'terraform "-chdir=terraform\environments\dev" destroy'
check block $H '& "C:\tools\terraform.exe" destroy'
check block $H $'terraform `\n  destroy'
check block $H $'terraform \\\n  destroy'
check block $H 'terragrunt run-all destroy'
check block $H 'terraform apply -destroy'
check block $H 'terraform -chdir=terraform/environments/dev apply -auto-approve -destroy'
check block $H 'terraform plan -destroy -out x.out'
check block $H 'terraform -chdir=dev plan -out=x.out -destroy'
check block $H 'kubectl delete namespace petclinic-prod'
check block $H 'kubectl delete ns/petclinic-prod'
check block $H 'kubectl delete deployment api-gateway -n petclinic-prod'
check block $H 'kubectl delete deploy/api-gateway --namespace=petclinic-prod'
check block $H 'kubectl -n petclinic-prod delete deploy api-gateway'
check block $H 'kubectl.exe delete secrets db --namespace "petclinic-prod"'
check block $H 'kubectl delete all --all -n petclinic-prod'
check allow $H 'terraform plan -out plan.out'
check allow $H 'terraform plan -destroy'
check allow $H 'terraform apply plan.out'
check allow $H 'terraform fmt -recursive'
check allow $H 'kubectl get deploy -n petclinic-prod'
check allow $H 'kubectl delete pod api-gateway-abc -n petclinic-prod'
check allow $H 'kubectl delete deploy api-gateway -n petclinic-dev'
check allow $H 'kubectl delete ns petclinic-dev; kubectl get pods -n petclinic-prod'
check allow $H 'git status'

}

# --- block-dangerous-rm ----------------------------------------------------
section_2() {
H=block-dangerous-rm
check block $H 'rm -rf terraform/'
check block $H 'rm -rf ./helm-values'
check block $H 'rm -r -f .github'
check block $H 'rm --recursive "docs"'
check block $H 'Remove-Item -Recurse -Force terraform'
check block $H 'Remove-Item .\terraform -Recurse -Force'
check block $H 'REMOVE-ITEM -Path ".\k8s\base" -Recurse'
check block $H 'rm -Recurse -Force .\terraform'
check block $H 'ri -r -fo .claude'
check block $H 'del -Recurse scripts'
check block $H 'rd -r helm'
check block $H 'rmdir docs -Recurse'
check block $H 'cmd /c rmdir /s /q terraform'
check block $H 'Remove-Item -Recurse docs, scripts'
check block $H 'Get-ChildItem terraform | Remove-Item -Recurse -Force'
check allow $H 'Remove-Item scratch.txt'
check allow $H 'rm docs/old-page.md'
check allow $H 'rm -rf node_modules'
check allow $H 'Remove-Item -Recurse -Force .terraform'
check allow $H 'rm -rf build && ls terraform'
check allow $H 'docker run --rm -v data:/x image terraform'
check allow $H 'terraform -chdir=terraform/environments/dev fmt -recursive'

}

# --- warn-apply-without-plan -----------------------------------------------
section_3() {
H=warn-apply-without-plan
check ask   $H 'terraform apply'
check ask   $H 'terraform.exe apply'
check ask   $H 'terraform apply -auto-approve'
check ask   $H 'terraform -chdir=terraform/environments/dev apply'
check ask   $H 'terraform apply -auto-approve > apply.out'
check ask   $H 'terraform apply plan.out; terraform apply'
check allow $H 'terraform apply plan.out'
check allow $H 'terraform apply "plan.out"'
check allow $H 'terraform -chdir=terraform/environments/dev apply "plan.out"'
check allow $H 'terraform apply dev.tfplan'
check allow $H 'terraform plan -out plan.out'
check allow $H 'kubectl apply --dry-run=client -f x.yaml'

}

# --- block-secret-commit ---------------------------------------------------
section_4() {
H=block-secret-commit
check block $H 'git add .'
check block $H 'git add ./'
check block $H 'git add .\'
check block $H 'git add "."'
check block $H 'git add -A'
check block $H 'git add --all'
check block $H 'git add *'
check block $H 'git add -v .'
check block $H 'git add .; git commit -m x'
check block $H 'git -C ../petclinic-platform add .'
check block $H 'git add terraform/environments/dev/terraform.tfvars'
check block $H 'git add "terraform.tfvars"'
check block $H "git add 'prod.tfvars'"
check block $H 'git add .env'
check block $H 'git add certs\server.pem'
check block $H 'git commit server.key -m x'
check allow $H 'git add .gitignore'
check allow $H 'git add .gitattributes .claude/hooks/block-destroy.sh'
check allow $H 'git add ./docs/runbook.md'
check allow $H 'git add terraform/environments/dev/terraform.tfvars.example'
check allow $H 'git add terraform/modules/secrets/main.tf'
check allow $H 'git commit -m "Add VPC module."'
check allow $H 'git status .'

}

# --- block-mcp-destroy (the MCP tools pass the bare subcommand) ------------
section_5() {
H=block-mcp-destroy
check block $H 'destroy'
check allow $H 'plan'

}

# --- wiring in settings.json ------------------------------------------------
section_6() {
# A correct script protects nothing if settings.json does not run it.
for hook in block-destroy block-dangerous-rm warn-apply-without-plan block-secret-commit; do
  for tool in Bash PowerShell; do
    line=$(jq -r --arg t "$tool" --arg h "$hook.sh" '
      .hooks.PreToolUse[] | select(.matcher | split("|") | index($t))
      | .hooks[] | select(.command | contains($h))
      | "\(.onFailure) \(.command)"' "$SETTINGS" | tr -d '\r')
    if [ -z "$line" ]; then bad "settings: $hook does not run for the $tool tool"; continue; fi
    if [ "${line%% *}" = block ]; then ok; else bad "settings: $hook has no onFailure=block ($tool)"; fi

    # Run the configured command from a subfolder, as Claude Code would.
    (cd "$HOOKS" && jq -n '{tool_input: {command: "git status"}}' \
      | CLAUDE_PROJECT_DIR="$ROOT" bash -c "${line#* }" >/dev/null 2>&1)
    if [ $? -eq 0 ]; then ok; else bad "settings: $hook cannot start from a subfolder ($tool)"; fi
  done
done

}

# --- line endings -----------------------------------------------------------
section_7() {
for f in "$HOOKS"/*.sh "$ROOT"/scripts/*.sh; do
  if grep -q $'\r' "$f"; then bad "CRLF line endings: ${f#"$ROOT"/}"; else ok; fi
done

}

# --- suggest-validate -------------------------------------------------------
# tip <file path> <text the tip must contain, or empty for no output>
# Plain text on stdout reaches nobody after an edit, so the tip must be JSON.
tip() {
  local out got
  out=$(jq -n --arg p "$1" '{tool_input: {file_path: $p}}' | bash "$HOOKS/suggest-validate.sh")
  if [ -z "$2" ]; then
    if [ -z "$out" ]; then ok; else bad "suggest-validate: unexpected output for $1"; fi
    return
  fi
  got=$(jq -r '.hookSpecificOutput | select(.hookEventName == "PostToolUse")
    | .additionalContext // empty' <<<"$out" 2>/dev/null)
  if [[ "$got" == *"$2"* ]]; then ok; else bad "suggest-validate: no tip reaches Claude for $1"; fi
}

section_8() {
tip 'k8s/base/a.yaml' 'kubectl apply --dry-run=client -f k8s/base/a.yaml'
tip 'D:\x\k8s\base\a.yaml' 'kubectl apply --dry-run=client -f D:/x/k8s/base/a.yaml'
tip 'D:\x\helm-values\dev.yaml' 'helm lint'
tip 'D:\x\.github\workflows\ci.yml' 'pipeline-reviewer'
tip 'D:\x\terraform\modules\vpc\main.tf' 'D:/x/terraform/modules/vpc'
tip 'D:\x\README.md' ''
}

# --- runner: sections are independent, so run them in parallel ---
TMP="$(mktemp -d)"
trap 'rm -r "$TMP"' EXIT

SECTIONS=$(compgen -A function section_ | sed "s/section_//")
for n in $SECTIONS; do
  (
    ERR="$TMP/err.$n"
    "section_$n"
    echo "$PASS $FAIL" >"$TMP/count.$n"
  ) >"$TMP/out.$n" 2>&1 &
done
wait

for n in $SECTIONS; do
  cat "$TMP/out.$n"
  if read -r p f 2>/dev/null <"$TMP/count.$n"; then
    PASS=$((PASS + p)); FAIL=$((FAIL + f))
  else
    bad "section $n crashed"
  fi
done

echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" -eq 0 ]
