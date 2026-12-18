locals {
  name_prefix = "${var.project}-${var.environment}"

  # Applied to every resource via provider default_tags
  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# Module calls are added in later epics (VPC, EKS, ECR, RDS, ...).
