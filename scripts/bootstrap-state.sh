#!/usr/bin/env bash
set -euo pipefail

#
# bootstrap-state.sh — Create the Terraform remote-state S3 bucket and DynamoDB lock table.
#
# One-time setup, run before `terraform init`. Idempotent: safe to re-run
# (all settings are re-applied on every run).
#
# Usage:
#   ./scripts/bootstrap-state.sh [--region eu-central-1]
#
# Requires a recent AWS CLI v2 (DynamoDB --deletion-protection-enabled).
# Note: --region must match the `region` in terraform/environments/*/backend.tf.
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

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text | tr -d '\r')"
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

S3=(--bucket "$BUCKET" --region "$REGION" --expected-bucket-owner "$ACCOUNT_ID")

aws s3api put-bucket-ownership-controls "${S3[@]}" \
  --ownership-controls 'Rules=[{ObjectOwnership=BucketOwnerEnforced}]'

aws s3api put-bucket-versioning "${S3[@]}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption "${S3[@]}" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

aws s3api put-public-access-block "${S3[@]}" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# Bucket policy: TLS only (>= 1.2) and no bucket deletion.
# To retire the bucket deliberately, delete this policy first (s3:DeleteBucketPolicy).
POLICY="$(cat <<JSON
{"Version":"2012-10-17","Statement":[
{"Sid":"DenyInsecureTransport","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::${BUCKET}","arn:aws:s3:::${BUCKET}/*"],"Condition":{"Bool":{"aws:SecureTransport":"false"}}},
{"Sid":"DenyOldTls","Effect":"Deny","Principal":"*","Action":"s3:*","Resource":["arn:aws:s3:::${BUCKET}","arn:aws:s3:::${BUCKET}/*"],"Condition":{"NumericLessThan":{"s3:TlsVersion":"1.2"}}},
{"Sid":"DenyBucketDeletion","Effect":"Deny","Principal":"*","Action":"s3:DeleteBucket","Resource":"arn:aws:s3:::${BUCKET}"}
]}
JSON
)"
aws s3api put-bucket-policy "${S3[@]}" --policy "$POLICY"

# Shared by dev and prod, hence Environment=shared.
aws s3api put-bucket-tagging "${S3[@]}" --tagging \
  'TagSet=[{Key=Project,Value=petclinic},{Key=Environment,Value=shared},{Key=ManagedBy,Value=terraform},{Key=Component,Value=terraform-state}]'

# --- DynamoDB lock table ---
if DESC_ERR="$(aws dynamodb describe-table --table-name "$TABLE" --region "$REGION" 2>&1 >/dev/null)"; then
  echo "Table exists, verifying key schema."
  SCHEMA="$(aws dynamodb describe-table --table-name "$TABLE" --region "$REGION" \
    --query 'Table.[length(KeySchema),KeySchema[0].AttributeName,KeySchema[0].KeyType,AttributeDefinitions[?AttributeName==`LockID`]|[0].AttributeType]' --output text | tr -d '\r')"
  if [[ "$SCHEMA" != $'1\tLockID\tHASH\tS' ]]; then
    echo "ERROR: table ${TABLE} has unexpected key schema (${SCHEMA}); expected a single LockID (S) HASH key." >&2
    exit 1
  fi
elif grep -q "ResourceNotFoundException" <<<"$DESC_ERR"; then
  echo "Creating DynamoDB table..."
  aws dynamodb create-table --table-name "$TABLE" --region "$REGION" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --sse-specification Enabled=true \
    --deletion-protection-enabled \
    --tags Key=Project,Value=petclinic Key=Environment,Value=shared Key=ManagedBy,Value=terraform Key=Component,Value=terraform-state >/dev/null
  aws dynamodb wait table-exists --table-name "$TABLE" --region "$REGION"
else
  echo "ERROR: cannot describe table ${TABLE}: ${DESC_ERR}" >&2
  exit 1
fi

# Re-applied on every run (also covers tables created by earlier versions of this script).
aws dynamodb update-table --table-name "$TABLE" --region "$REGION" --deletion-protection-enabled >/dev/null
aws dynamodb wait table-exists --table-name "$TABLE" --region "$REGION"
aws dynamodb update-continuous-backups --table-name "$TABLE" --region "$REGION" \
  --point-in-time-recovery-specification PointInTimeRecoveryEnabled=true >/dev/null

echo "Done. Backend ready: s3://${BUCKET} / ${TABLE}"
