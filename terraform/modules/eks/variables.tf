variable "project" {
  description = "Project name"
  type        = string
  default     = "petclinic"
}

variable "environment" {
  description = "Environment name (dev or prod)"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.environment)
    error_message = "environment must be \"dev\" or \"prod\"."
  }
}

variable "cluster_version" {
  description = "Kubernetes version. 1.29 (in the original spec) is no longer offered by EKS; use a version in standard support."
  type        = string
  default     = "1.36"
}

variable "subnet_ids" {
  description = "Subnet IDs for the cluster and node group (public subnets, ADR-0001)"
  type        = list(string)
}

variable "cluster_sg_id" {
  description = "Additional security group attached to the control plane ENIs"
  type        = string
}

variable "node_sg_id" {
  description = "Security group attached to worker nodes (via launch template)"
  type        = string
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API server endpoint. Private endpoint access is enabled, so nodes keep working when this is restricted; restrict to your own IP/32 where possible."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "enabled_cluster_log_types" {
  description = "Control plane log types to enable"
  type        = list(string)
  default     = ["api", "audit", "authenticator"]
}

variable "cluster_log_retention_days" {
  description = "CloudWatch retention for control plane logs"
  type        = number
  default     = 30
}

variable "enable_secrets_encryption" {
  description = "Envelope-encrypt Kubernetes secrets with a customer-managed KMS key (about 1 USD/month)"
  type        = bool
  default     = true
}

variable "admin_principal_arns" {
  description = "IAM user/role ARNs granted cluster-admin via EKS access entries (must be user or role ARNs, not assumed-role ARNs)"
  type        = list(string)
  default     = []
}

variable "node_instance_types" {
  description = "Instance types for the managed node group"
  type        = list(string)
  default     = ["t4g.large"]
}

variable "node_ami_type" {
  description = "AMI type for nodes. AL2 AMIs are not available for current Kubernetes versions; use AL2023."
  type        = string
  default     = "AL2023_ARM_64_STANDARD"
}

variable "node_capacity_type" {
  description = "ON_DEMAND or SPOT"
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type must be ON_DEMAND or SPOT."
  }
}

variable "node_min_size" {
  description = "Minimum node count"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Maximum node count"
  type        = number
  default     = 4
}

variable "node_desired_size" {
  description = "Desired node count"
  type        = number
  default     = 2
}

variable "node_disk_size" {
  description = "Node root volume size in GB"
  type        = number
  default     = 20
}

variable "node_labels" {
  description = "Additional Kubernetes labels for nodes (merged with environment and managed-by)"
  type        = map(string)
  default     = {}
}

variable "node_taints" {
  description = "Kubernetes taints for nodes"
  type = list(object({
    key    = string
    value  = optional(string)
    effect = string # NO_SCHEDULE | NO_EXECUTE | PREFER_NO_SCHEDULE
  }))
  default = []
}

variable "addon_versions" {
  description = "Pinned EKS add-on versions (never 'latest'). Must be compatible with cluster_version; see README for how to upgrade."
  type        = map(string)
  default = {
    "coredns"            = "v1.14.7-eksbuild.42"
    "kube-proxy"         = "v1.36.0-eksbuild.71"
    "vpc-cni"            = "v1.23.3-eksbuild.2"
    "aws-ebs-csi-driver" = "v1.69.1-eksbuild.1"
  }
}

variable "addon_resolve_conflicts" {
  description = "Conflict strategy for add-on create/update. OVERWRITE for initial setup; consider PRESERVE afterwards."
  type        = string
  default     = "OVERWRITE"
}

variable "tags" {
  description = "Additional tags"
  type        = map(string)
  default     = {}
}
