variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Environment name (must be \"prod\" in this root module)"
  type        = string
  default     = "prod"

  validation {
    condition     = var.environment == "prod"
    error_message = "This root module is the prod environment; environment must be \"prod\"."
  }
}

variable "project" {
  description = "Project name used for naming and tagging"
  type        = string
  default     = "petclinic"
}

variable "allowed_account_ids" {
  description = "AWS account IDs this configuration may run against (guards against a wrong profile)"
  type        = list(string)
  default     = ["555546134754"]
}

variable "additional_admin_principal_arns" {
  description = "Extra IAM user/role ARNs granted cluster-admin on the EKS cluster (besides the principal running Terraform)"
  type        = list(string)
  default     = []
}
