locals {
  cluster_name = "${var.project_name}-${var.environment}"
}

module "network" {
  source = "./modules/network"

  region               = var.region
  cluster_name         = local.cluster_name
  vpc_cidr             = var.vpc_cidr
  azs                  = var.azs
  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs
}

module "eks" {
  source = "./modules/eks"

  cluster_name                         = local.cluster_name
  cluster_version                      = var.cluster_version
  vpc_id                               = module.network.vpc_id
  private_subnet_ids                   = module.network.private_subnet_ids
  baseline_instance_types              = var.baseline_instance_types
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs
  baseline_desired_size                = var.baseline_desired_size
}

module "iam_irsa" {
  source = "./modules/iam-irsa"

  cluster_name                = local.cluster_name
  oidc_provider_arn           = module.eks.oidc_provider_arn
  oidc_provider_url           = module.eks.oidc_provider_url
  create_github_oidc_provider = var.create_github_oidc_provider
  github_repository           = var.github_repository
}

module "ecr" {
  source = "./modules/ecr"

  name_prefix  = var.project_name
  repositories = var.ecr_repositories
}

module "budgets" {
  source = "./modules/budgets"

  name_prefix        = local.cluster_name
  monthly_budget_usd = var.monthly_budget_usd
  alert_email        = var.budget_alert_email
}

module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "~> 20.24"

  cluster_name = module.eks.cluster_name
  iam_policy_statements = [{
    actions   = ["ec2:DescribeCapacityReservations"]
    resources = ["*"]
  }]
  enable_v1_permissions           = true
  create_pod_identity_association = true
  enable_spot_termination         = true
  create_access_entry             = true
  node_iam_role_name              = "${local.cluster_name}-karpenter"
  node_iam_role_use_name_prefix   = false
}
