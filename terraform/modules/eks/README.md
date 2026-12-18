# EKS Module

**Last Updated:** 2026-12-18
**Purpose:** Provisions the EKS cluster, managed node group, OIDC provider (IRSA), kubectl access entries and pinned managed add-ons for one environment. Jira: PETPLAT-12, 13, 14, 84.

## Contents

- [Spec deviations](#spec-deviations)
- [Connect with kubectl](#connect-with-kubectl)
- [Add more users or roles](#add-more-users-or-roles)
- [Upgrade add-on versions](#upgrade-add-on-versions)
- [Upgrade the Kubernetes version](#upgrade-the-kubernetes-version)

## Spec deviations

| Spec value | Used | Why |
|------------|------|-----|
| Kubernetes `1.29` | `1.36` | EKS no longer offers 1.29 (oldest available is 1.32, in paid extended support). 1.36 is in standard support until 2027-08. |
| AMI `AL2_ARM_64` | `AL2023_ARM_64_STANDARD` | AL2 AMIs are not available for current Kubernetes versions. |

Both are defaults in `variables.tf`. Update `docs/technical-spec.md` to match.

## Connect with kubectl

```bash
cd terraform/environments/{env}
terraform output -raw kubeconfig_command | bash
kubectl get nodes
```

The principal that runs `terraform apply` is granted `AmazonEKSClusterAdminPolicy` through an EKS access entry. The cluster does not give the creator implicit admin rights.

## Add more users or roles

Add the IAM **user or role** ARN (not an `assumed-role` ARN) to the environment's tfvars, then plan and apply:

```hcl
additional_admin_principal_arns = ["arn:aws:iam::<account-id>:role/<role-name>"]
```

```bash
cd terraform/environments/{env}
terraform plan -out plan.out
terraform apply plan.out
```

For read-only access, add an `aws_eks_access_entry` plus an `aws_eks_access_policy_association` with `AmazonEKSViewPolicy` in the module.

## Upgrade add-on versions

1. List versions compatible with the cluster version:

   ```bash
   aws eks describe-addon-versions --addon-name coredns --kubernetes-version 1.36 --region eu-central-1 --query 'addons[0].addonVersions[].addonVersion'
   ```

   Repeat for `kube-proxy`, `vpc-cni` and `aws-ebs-csi-driver`.
2. Change the version in `addon_versions` (`terraform/modules/eks/variables.tf`, or override it in the environment).
3. `terraform plan -out plan.out`, review, then `terraform apply plan.out`. Upgrade dev first, verify `kubectl get pods -n kube-system`, then prod.

Add-ons use `resolve_conflicts = OVERWRITE` (initial setup). Once you customise add-on config, switch `addon_resolve_conflicts` to `PRESERVE`.

## Upgrade the Kubernetes version

Raise `cluster_version` one minor version at a time, then upgrade add-ons to versions compatible with it. The node group rolls with `max_unavailable = 1`.
