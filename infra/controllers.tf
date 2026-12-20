locals {
  controllers = {
    ebs = "ebs-csi-controller-sa"
    alb = "aws-load-balancer-controller"
  }
}

resource "aws_iam_role" "controller" {
  for_each = local.controllers
  name     = "${local.cluster_name}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = { StringEquals = {
        "aws:RequestTag/eks-cluster-name"           = local.cluster_name
        "aws:RequestTag/kubernetes-namespace"       = "kube-system"
        "aws:RequestTag/kubernetes-service-account" = each.value
      } }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ebs" {
  role       = aws_iam_role.controller["ebs"].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# Controller v2.14.1 policy, excluding unused Shield, WAF Classic and authentication integrations.
resource "aws_iam_policy" "alb" {
  name   = "${local.cluster_name}-alb"
  policy = file("${path.module}/policies/alb.json")
}

resource "aws_iam_role_policy_attachment" "alb" {
  role       = aws_iam_role.controller["alb"].name
  policy_arn = aws_iam_policy.alb.arn
}

resource "aws_eks_pod_identity_association" "controller" {
  for_each        = local.controllers
  cluster_name    = module.eks.cluster_name
  namespace       = "kube-system"
  service_account = each.value
  role_arn        = aws_iam_role.controller[each.key].arn
  depends_on      = [aws_iam_role_policy_attachment.ebs, aws_iam_role_policy_attachment.alb]
}

locals {
  kyverno_service_accounts = toset([
    "kyverno-admission-controller",
    "kyverno-reports-controller",
  ])
}

resource "aws_iam_role" "kyverno_ecr" {
  name = "${local.cluster_name}-kyverno-ecr"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/eks-cluster-name"     = local.cluster_name
          "aws:RequestTag/kubernetes-namespace" = "kyverno"
        }
        StringLike = {
          "aws:RequestTag/kubernetes-service-account" = "kyverno-*"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy_attachment" "kyverno_ecr" {
  role       = aws_iam_role.kyverno_ecr.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_eks_pod_identity_association" "kyverno_ecr" {
  for_each        = local.kyverno_service_accounts
  cluster_name    = module.eks.cluster_name
  namespace       = "kyverno"
  service_account = each.value
  role_arn        = aws_iam_role.kyverno_ecr.arn
  depends_on      = [aws_iam_role_policy_attachment.kyverno_ecr]
}
