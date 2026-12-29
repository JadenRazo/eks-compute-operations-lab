#!/usr/bin/env bash
# Terraform state restore drill for the lab network state.
#
# Damages the remote state object twice (once unparseable, once valid-but-empty),
# shows that `terraform plan` detects each, restores the recorded good version by
# copying it forward, and proves a no-change plan afterwards. Nothing in AWS other
# than the one state object is written. No object version is deleted.
#
# Usage: scripts/state-restore-drill.sh <evidence-dir>
# Needs: terraform initialised in terraform/network, aws CLI, jq, an identity
#        allowed to read object versions (the scoped backend role is not).
set -euo pipefail

BUCKET="eks-compute-lab-tfstate-919651863281-us-east-1"
KEY="network/terraform.tfstate"
STATE_ROLE="arn:aws:iam::919651863281:role/eks-lab-terraform-state"
REGION="us-east-1"
OUT="${1:?evidence directory required}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$OUT/drill.log"
mkdir -p "$OUT"; : > "$LOG"

say()  { printf '%s  %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$LOG"; }
now()  { date +%s.%N; }
took() { awk -v a="$1" -v b="$(now)" 'BEGIN{printf "%.1f", b-a}'; }
sha()  { aws s3 cp "s3://$BUCKET/$KEY" - --region "$REGION" 2>/dev/null | sha256sum | cut -d' ' -f1; }
current_version() { aws s3api head-object --bucket "$BUCKET" --key "$KEY" --region "$REGION" --query VersionId --output text; }

# Run a command as the scoped backend role (the identity Terraform itself uses).
as_state_role() {
  local c; c=$(aws sts assume-role --role-arn "$STATE_ROLE" --role-session-name state-restore-drill \
      --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text)
  AWS_ACCESS_KEY_ID=$(cut -f1 <<<"$c") AWS_SECRET_ACCESS_KEY=$(cut -f2 <<<"$c") AWS_SESSION_TOKEN=$(cut -f3 <<<"$c") "$@"
}

plan() { ( cd "$ROOT/terraform/network" && terraform plan -input=false -no-color -detailed-exitcode ) ; }

restore() {  # copy the recorded good version forward as the newest version
  aws s3api copy-object --bucket "$BUCKET" --key "$KEY" --region "$REGION" \
    --copy-source "$BUCKET/$KEY?versionId=$GOOD_VERSION" --query VersionId --output text
}

say "== 0. Baseline"
GOOD_VERSION=$(current_version)
GOOD_SHA=$(sha)
META=$(aws s3 cp "s3://$BUCKET/$KEY" - --region "$REGION" | jq -c '{serial, lineage, terraform_version, resources: (.resources|length)}')
say "good version id : $GOOD_VERSION"
say "good sha256     : $GOOD_SHA"
say "good state      : $META"
trap 'if [ "$(sha)" != "$GOOD_SHA" ]; then say "TRAP: state differs from baseline, restoring $GOOD_VERSION"; restore >/dev/null; fi' EXIT
t=$(now); set +e; plan > "$OUT/0-baseline-plan.txt" 2>&1; rc=$?; set -e
say "baseline plan exit=$rc ($(took "$t")s)  [0 = no changes]"
[ "$rc" -eq 0 ] || { say "ABORT: baseline is not clean"; exit 1; }

say "== 1. Can the scoped backend role restore a version by itself?"
set +e
as_state_role aws s3api list-object-versions --bucket "$BUCKET" --prefix "$KEY" --region "$REGION" --max-items 1 > "$OUT/1-role-list-versions.txt" 2>&1; r1=$?
as_state_role aws s3api get-object --bucket "$BUCKET" --key "$KEY" --version-id "$GOOD_VERSION" --region "$REGION" /dev/null > "$OUT/1-role-get-version.txt" 2>&1; r2=$?
set -e
say "list-object-versions as backend role: exit=$r1 ($(grep -o 'AccessDenied' "$OUT/1-role-list-versions.txt" | head -1 || true))"
say "get-object --version-id as backend role: exit=$r2 ($(grep -o 'AccessDenied' "$OUT/1-role-get-version.txt" | head -1 || true))"

say "== 2. Scenario A: state object replaced with unparseable content"
t=$(now)
printf 'this is not a terraform state file\n' | as_state_role aws s3 cp - "s3://$BUCKET/$KEY" --region "$REGION" >/dev/null
say "damaged version id: $(current_version)"
set +e; plan > "$OUT/2-scenarioA-plan.txt" 2>&1; rc=$?; set -e
say "plan exit=$rc, detected after $(took "$t")s: $(grep -m1 -E 'Error' "$OUT/2-scenarioA-plan.txt" | cut -c1-120)"
[ "$rc" -ne 0 ] || { say "UNEXPECTED: plan succeeded against garbage state"; exit 1; }
t=$(now); NEW=$(restore)
say "restored by copy, new version id: $NEW ($(took "$t")s)"
[ "$(sha)" = "$GOOD_SHA" ] || { say "FAIL: restored content differs from baseline"; exit 1; }
t=$(now); set +e; plan > "$OUT/2-scenarioA-after-restore-plan.txt" 2>&1; rc=$?; set -e
say "plan after restore exit=$rc ($(took "$t")s)"
[ "$rc" -eq 0 ] || { say "FAIL: plan not clean after restore"; exit 1; }

say "== 3. Scenario B: valid state with the same lineage but no resources"
t=$(now)
aws s3 cp "s3://$BUCKET/$KEY" - --region "$REGION" | jq '.serial += 1 | .resources = []' \
  | as_state_role aws s3 cp - "s3://$BUCKET/$KEY" --region "$REGION" >/dev/null
say "damaged version id: $(current_version)"
set +e; plan > "$OUT/3-scenarioB-plan.txt" 2>&1; rc=$?; set -e
say "plan exit=$rc, detected after $(took "$t")s: $(grep -m1 -E '^Plan:' "$OUT/3-scenarioB-plan.txt")"
[ "$rc" -eq 2 ] || { say "UNEXPECTED: plan did not report changes against empty state"; exit 1; }
t=$(now); NEW=$(restore)
say "restored by copy, new version id: $NEW ($(took "$t")s)"
[ "$(sha)" = "$GOOD_SHA" ] || { say "FAIL: restored content differs from baseline"; exit 1; }
t=$(now); set +e; plan > "$OUT/3-scenarioB-after-restore-plan.txt" 2>&1; rc=$?; set -e
say "plan after restore exit=$rc ($(took "$t")s)"
[ "$rc" -eq 0 ] || { say "FAIL: plan not clean after restore"; exit 1; }

say "== 4. Final state"
say "current version id: $(current_version)"
say "current sha256    : $(sha)  (baseline $GOOD_SHA)"
say "versions retained : $(aws s3api list-object-versions --bucket "$BUCKET" --prefix "$KEY" --region "$REGION" --query 'length(Versions)' --output text) (none deleted)"
say "RESULT: PASS"
