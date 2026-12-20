output "cluster_name" {
  description = "Amazon EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Amazon EKS API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "configure_kubectl" {
  description = "Command to configure local kubectl context."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.network.vpc_id
}

output "github_actions_role_arn" {
  description = "IAM role ARN assumed by GitHub Actions via OIDC."
  value       = module.iam_irsa.github_actions_role_arn
}

output "ecr_repository_urls" {
  description = "Map of service names to Amazon ECR repository URLs."
  value       = module.ecr.repository_urls
}
output "karpenter_node_role_name" { value = module.karpenter.node_iam_role_name }

output "karpenter_queue_name" { value = module.karpenter.queue_name }

output "ebs_csi_role_arn" { value = aws_iam_role.controller["ebs"].arn }

output "alb_controller_role_arn" { value = aws_iam_role.controller["alb"].arn }

output "waf_web_acl_arn" { value = one(aws_wafv2_web_acl.storefront[*].arn) }

output "cloudtrail_bucket_name" { value = one(aws_s3_bucket.audit[*].id) }

output "region" { value = var.region }
