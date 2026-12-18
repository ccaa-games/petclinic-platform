# All-public subnet design (ADR-0001): no NAT Gateway, no private subnets, no VPC endpoints.
# Security groups are the perimeter.

locals {
  name_prefix = "${var.project}-${var.environment}"

  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    },
    var.tags,
  )
}

# ---------------------------------------------------------------------------
# VPC, subnets, internet gateway, routing
# ---------------------------------------------------------------------------

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-vpc"
    Component = "networking"
  })
}

# Lock down the VPC default security group (no rules = no traffic).
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-default-sg-unused"
    Component = "networking"
  })
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-igw"
    Component = "networking"
  })
}

resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.this.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = var.availability_zones[count.index]
  map_public_ip_on_launch = true

  lifecycle {
    # Cross-variable check done here (not in a variable validation) to support Terraform < 1.9.
    precondition {
      condition     = length(var.availability_zones) == length(var.public_subnet_cidrs)
      error_message = "availability_zones and public_subnet_cidrs must have the same length."
    }
  }

  tags = merge(local.common_tags, {
    Name                                         = "${local.name_prefix}-public-${var.availability_zones[count.index]}"
    Component                                    = "networking"
    "kubernetes.io/cluster/${local.name_prefix}" = "shared"
    "kubernetes.io/role/elb"                     = "1"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-public-rt"
    Component = "networking"
  })
}

resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.this.id
}

resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ---------------------------------------------------------------------------
# Security groups (empty groups + standalone rules to avoid circular references)
# ---------------------------------------------------------------------------

resource "aws_security_group" "eks_cluster" {
  # checkov:skip=CKV2_AWS_5: attached to the EKS cluster in the eks module (E-3)
  name        = "${local.name_prefix}-eks-cluster-sg"
  description = "EKS control plane security group"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-eks-cluster-sg"
    Component = "networking"
  })
}

resource "aws_security_group" "eks_node" {
  # checkov:skip=CKV2_AWS_5: attached to the EKS node group in the eks module (E-3)
  name        = "${local.name_prefix}-eks-node-sg"
  description = "EKS worker node security group"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-eks-node-sg"
    Component = "networking"
  })
}

resource "aws_security_group" "rds" {
  # checkov:skip=CKV2_AWS_5: attached to the RDS instance in the rds module (E-5)
  name        = "${local.name_prefix}-rds-sg"
  description = "RDS MySQL security group (3306 from EKS nodes only)"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-rds-sg"
    Component = "networking"
  })
}

resource "aws_security_group" "alb" {
  # checkov:skip=CKV2_AWS_5: attached to the ALB by the AWS Load Balancer Controller (E-6)
  name        = "${local.name_prefix}-alb-sg"
  description = "Public ALB security group (80/443 from internet)"
  vpc_id      = aws_vpc.this.id

  tags = merge(local.common_tags, {
    Name      = "${local.name_prefix}-alb-sg"
    Component = "networking"
  })
}

# --- EKS cluster SG ---

resource "aws_vpc_security_group_ingress_rule" "cluster_api_from_nodes" {
  security_group_id            = aws_security_group.eks_cluster.id
  description                  = "API server access from nodes"
  referenced_security_group_id = aws_security_group.eks_node.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_egress_rule" "cluster_all_out" {
  security_group_id = aws_security_group.eks_cluster.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- EKS node SG ---

resource "aws_vpc_security_group_ingress_rule" "node_from_cluster" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "All traffic from cluster SG"
  referenced_security_group_id = aws_security_group.eks_cluster.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "node_from_self" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "Inter-node communication"
  referenced_security_group_id = aws_security_group.eks_node.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "node_kubelet_from_cluster" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "Kubelet API from cluster"
  referenced_security_group_id = aws_security_group.eks_cluster.id
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
}

resource "aws_vpc_security_group_ingress_rule" "node_nodeport_from_alb" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "NodePort services from ALB"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 30000
  to_port                      = 32767
}

# Counterpart of the ALB -> node 8080 egress rule in the spec (health checks / IP targets).
resource "aws_vpc_security_group_ingress_rule" "node_http_from_alb" {
  security_group_id            = aws_security_group.eks_node.id
  description                  = "ALB health checks and IP-mode targets on 8080"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

resource "aws_vpc_security_group_egress_rule" "node_all_out" {
  security_group_id = aws_security_group.eks_node.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- RDS SG (ingress from nodes only; no egress rules needed) ---

resource "aws_vpc_security_group_ingress_rule" "rds_mysql_from_nodes" {
  security_group_id            = aws_security_group.rds.id
  description                  = "MySQL from EKS nodes"
  referenced_security_group_id = aws_security_group.eks_node.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# --- ALB SG ---

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  # checkov:skip=CKV_AWS_260: public ALB listener on 80 (HTTP->HTTPS redirect), allowed by CLAUDE.md security rule 3
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from internet"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "alb_to_nodeports" {
  security_group_id            = aws_security_group.alb.id
  description                  = "To nodes (NodePort range)"
  referenced_security_group_id = aws_security_group.eks_node.id
  ip_protocol                  = "tcp"
  from_port                    = 30000
  to_port                      = 32767
}

resource "aws_vpc_security_group_egress_rule" "alb_health_to_nodes" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Health checks to nodes"
  referenced_security_group_id = aws_security_group.eks_node.id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}
