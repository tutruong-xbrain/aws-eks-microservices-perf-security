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

  cluster_name            = local.cluster_name
  cluster_version         = var.cluster_version
  vpc_id                  = module.network.vpc_id
  private_subnet_ids      = module.network.private_subnet_ids
  baseline_instance_types = var.baseline_instance_types
  baseline_desired_size   = var.baseline_desired_size
}

module "iam_irsa" {
  source = "./modules/iam-irsa"

  cluster_name      = local.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  github_repository = var.github_repository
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
