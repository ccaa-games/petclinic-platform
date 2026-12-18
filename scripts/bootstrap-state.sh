#!/usr/bin/env bash
set -euo pipefail

#
# bootstrap-state.sh — Create the Terraform remote-state S3 bucket and DynamoDB lock table.
#
# One-time setup, run before `terraform init`. Idempotent: safe to re-run.
#
# Usage:
#   ./scripts/bootstrap-state.sh [--region eu-central-1]
#

REGION="eu-central-1"
TABLE="petclinic-terraform-locks"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region) REGION="${2:?--region requires a value}"; shift 2 ;;
    -h|--help) echo "Usage: $0 [--region <aws-region>]  (default: eu-central-1)"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
BUCKET="petclinic-terraform-state-${ACCOUNT_ID}"
echo "Account: ${ACCOUNT_ID}  Region: ${REGION}  Bucket: ${BUCKET}  Table: ${TABLE}"

# --- S3 bucket ---
# Distinguish "not found" from other errors (e.g. AccessDenied / owned by someone else).
if HEAD_ERR="$(aws s3api head-bucket --bucket "$BUCKET" --region "$REGION" --expected-bucket-owner "$ACCOUNT_ID" 2>&1)"; then
  echo "Bucket exists, ensuring settings."
elif grep -qE "404|Not Found|NoSuchBucket" <<<"$HEAD_ERR"; then
  echo "Creating bucket..."
  if [[ "$REGION" == "us-east-1" ]]; then
    aws s3api create-bucket --bucket "$BUCKET" --region "$REGION"
  else
    aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
      --create-bucket-configuration "LocationConstraint=${REGION}"
  fi
else
  echo "ERROR: cannot access bucket ${BUCKET}: ${HEAD_ERR}" >&2
  exit 1
fi

OWNER=(--expected-bucket-owner "$ACCOUNT_ID")

aws s3api put-bucket-ownership-controls --bucket "$BUCKET" "${OWNER[@]}" \
  --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'

aws s3api put-bucket-versioning --bucket "$BUCKET" "${OWNER[@]}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption --bucket "$BUCKET" "${OWNER[@]}" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"},"BucketKeyEnabled":true}]}'

aws s3api put-public-access-block --bucket "$BUCKET" "${OWNER[@]}" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# Deny any non-TLS access to state.
POLICY="$(cat <<JSON
{"Version":"2012-10-17","Statement":[{"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::${BUCKET}","arn:aws:s3:::${BUCKET}/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}}]}
JSON
)"
aws s3api put-bucket-policy --bucket "$BUCKET" "${OWNER[@]}" --policy "$POLICY"

aws s3api put-bucket-tagging --bucket "$BUCKET" "${OWNER[@]}" --tagging \
  'TagSet=[{Key=Project,Value=petclinic},{Key=ManagedBy,Value=terraform},{Key=Component,Value=terraform-state}]'

# --- DynamoDB lock table ---
if aws dynamodb describe-table --table-name "$TABLE" --region "$REGION" >/dev/null 2>&1; then
  echo "Table exists, skipping."
else
  echo "Creating DynamoDB table..."
  aws dynamodb create-table --table-name "$TABLE" --region "$REGION" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --sse-specification Enabled=true \
    --tags Key=Project,Value=petclinic Key=ManagedBy,Value=terraform Key=Component,Value=terraform-state >/dev/null
  aws dynamodb wait table-exists --table-name "$TABLE" --region "$REGION"
fi

echo "Done. Backend ready: s3://${BUCKET} / ${TABLE}"
