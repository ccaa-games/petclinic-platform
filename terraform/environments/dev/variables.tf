variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "eu-central-1"
}

variable "environment" {
  description = "Environment name (must be \"dev\" in this root module)"
  type        = string
  default     = "dev"

  validation {
    condition     = var.environment == "dev"
    error_message = "This root module is the dev environment; environment must be \"dev\"."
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
