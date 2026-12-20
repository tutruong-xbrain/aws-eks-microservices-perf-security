# AWS Cloud-Native Architecture for Improving Microservices Performance and Security

Graduation Project repository — Faculty of Computer Science, Vietnam - Korea University of Information and Communication Technology (VKU).

- **Author:** Truong Cong Tu (`22IT323` – Class `22SE1`)
- **Supervisor:** Dr. Nguyen Si Thin
- **Project Mentor:** Bach Doan Vuong

## Overview

This repository provides a reproducible, cost-constrained AWS Cloud-Native platform on **Amazon EKS** engineered to evaluate and improve both **Performance Efficiency** and **Defense-in-Depth Security** for a polyglot e-commerce microservices workload (adapted from the OpenTelemetry Demo / TechX Storefront reference workload).

### Architecture Highlights
- **Ephemeral Cost-Controlled Infrastructure (`infra/`):** Modular Terraform provisioning a 2-AZ VPC (`ap-southeast-1a/1b`), a single NAT Gateway, free S3 Gateway endpoint, Amazon EKS with AWS VPC CNI eBPF NetworkPolicy enabled, least-privilege IAM/IRSA & GitHub OIDC, immutable Amazon ECR repositories, and AWS Budgets threshold alerts.
- **Controlled Incremental Optimization (`gitops/apps/storefront/`):** Four isolated overlays (`values-a0.yaml` through `values-a3.yaml`) covering Baseline (A0), Empirical Resource Right-Sizing (A1), Horizontal Pod Autoscaling (A2), and Karpenter Spot elasticity + headless gRPC `round_robin` load balancing + Envoy overload protection (A3).
- **Four-Layer Security (`gitops/policies/`, `.github/workflows/`):** Shift-left CI gates (Gitleaks, Semgrep, Trivy IaC/CVE, CycloneDX SBOM, Cosign OIDC keyless signing), Kubernetes admission control (Pod Security Admission Restricted + `ValidatingAdmissionPolicy` CEL + Kyverno), runtime hardening, and `default-deny-all` eBPF NetworkPolicies.
- **Reproducible Benchmarking & Evidence Export (`loadtest/`, `security-tests/`):** Off-cluster Docker Locust runner and automated Positive/Negative security suite exporting all evidence locally prior to `terraform destroy`.

## Repository Layout

```text
aws-eks-microservices-perf-security/
├── infra/                   # Modular Terraform IaC (network, eks, iam-irsa, ecr, budgets)
├── gitops/
│   ├── apps/storefront/     # Incremental overlays: values-{a0,a1,a2,a3}.yaml
│   ├── platform/karpenter/  # Spot/On-Demand NodePool consolidation config
│   └── policies/            # NetworkPolicy default-deny-all + PSA & VAP (CEL)
├── .github/workflows/       # Fail-closed CI security gate (Gitleaks, Semgrep, Trivy)
├── loadtest/                # External Locust harness (no AI routes) + PowerShell runner
├── security-tests/          # Automated Before/After positive & negative security checks
└── evidence/                # Off-cluster exported CSVs, PromQL, traces & security logs
```

## Quick Start (Session Spin-Up, Benchmark & Teardown)

1. **Authenticate to your personal AWS account & configure variables:**
   ```powershell
   aws login
   Copy-Item infra\terraform.tfvars.example infra\terraform.tfvars
   # Edit infra\terraform.tfvars with your GitHub repo and budget email
   ```
2. **Provision AWS infrastructure:**
   ```powershell
   cd infra
   terraform init
   terraform apply
   aws eks update-kubeconfig --region ap-southeast-1 --name eks-perf-sec-lab
   ```
3. **Run external Locust benchmark & export evidence (example: A0 @ 100 users):**
   ```powershell
   .\loadtest\run-benchmark.ps1 -Config a0 -Users 100 -TargetUrl "http://host.docker.internal:8080" -DurationSec 360
   ```
4. **Run Before/After security validation:**
   ```powershell
   .\security-tests\run-security-tests.ps1 -Phase after
   ```
5. **Tear down immediately after exporting off-cluster evidence:**
   ```powershell
   cd infra
   terraform destroy
   ```

## Attribution

The storefront microservice workload specification is adapted from the open-source OpenTelemetry Astronomy Shop / TechX Corp reference workload. All Terraform modules, A0–A3 experimental overlays, security policies, CI workflows, and benchmarking scripts in this repository are organized independently for this graduation project.
