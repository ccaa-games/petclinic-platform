# Remote state: S3 + DynamoDB locking. Bootstrap first: scripts/bootstrap-state.sh
terraform {
  backend "s3" {
    bucket         = "petclinic-terraform-state-555546134754"
    key            = "petclinic/prod/terraform.tfstate"
    region         = "eu-central-1"
    dynamodb_table = "petclinic-terraform-locks"
    encrypt        = true
  }
}
