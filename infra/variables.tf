variable "project_name" {
  description = "Short project identifier used as a resource prefix."
  type        = string
  default     = "eks-perf-sec"
}

variable "environment" {
  description = "Deployment environment label."
  type        = string
  default     = "lab"
}

variable "region" {
  description = "AWS region for the experimental testbed."
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.20.0.0/16"
}

variable "azs" {
  description = "Two Availability Zones for cost-constrained multi-AZ EKS scheduling."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "public_subnet_cidrs" {
  description = "Public subnet CIDRs matching var.azs."
  type        = list(string)
  default     = ["10.20.0.0/24", "10.20.1.0/24"]
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs matching var.azs."
  type        = list(string)
  default     = ["10.20.16.0/20", "10.20.32.0/20"]
}

variable "cluster_version" {
  description = "Amazon EKS Kubernetes control plane version."
  type        = string
  default     = "1.37"
}

variable "baseline_instance_types" {
  description = "EC2 instance types for the baseline managed node group."
  type        = list(string)
  default     = ["m7i-flex.large"]
}

variable "baseline_desired_size" {
  description = "Desired worker node count for the baseline managed node group."
  type        = number
  default     = 2
}

variable "ecr_repositories" {
  description = "First-party microservice ECR repository names."
  type        = list(string)
  default = [
    "frontend-proxy",
    "frontend",
    "checkout",
    "cart",
    "product-catalog",
    "product-reviews",
    "payment",
    "shipping",
    "quote",
    "currency",
    "email",
    "recommendation",
    "ad",
    "accounting",
    "fraud-detection",
    "image-provider",
  ]
}

variable "github_repository" {
  description = "GitHub repository in owner/repo format trusted by GitHub OIDC."
  type        = string
}

variable "monthly_budget_usd" {
  description = "Monthly AWS Budgets ceiling in USD."
  type        = number
  default     = 50
}

variable "budget_alert_email" {
  description = "Email address receiving AWS Budgets threshold notifications."
  sensitive   = true
  type        = string
}

variable "cluster_endpoint_public_access_cidrs" {
  type        = list(string)
  default     = ["0.0.0.0/0"]
  description = "Restrict the public API to trusted operator CIDRs before deployment."
}

variable "create_github_oidc_provider" {
  type    = bool
  default = true
}

variable "enable_cloudtrail" {
  type    = bool
  default = true
}

variable "enable_waf" {
  type    = bool
  default = true
}
