# EKS storefront performance and security lab

Run the OpenTelemetry Astronomy Shop on a dedicated, disposable EKS cluster in us-east-1. The default control plane is 1.37. Two on-demand m7i-flex.large workers span two private subnets. The managed group caps at four workers (8 vCPUs). Only Spot capacity can burst through Karpenter, with limits of 16 vCPUs and 32 GiB. These limits are eventually consistent. The managed group does not automatically grow when Spot is unavailable.

## 1. Prepare the account and plan

Use PowerShell, Terraform 1.9+, AWS CLI, kubectl, Helm with OCI support and Docker. Authenticate with a short-lived AWS session. Confirm regional version and add-on availability, instance offerings, Spot service-linked role and quotas before provisioning. Planning cannot verify all launch prerequisites.

Free Tier eligibility depends on the account and remaining credits. EKS, EC2, public IPv4, ALB, NAT, CloudWatch and S3 can accrue charges. The first copy of CloudTrail management events has no trail delivery fee. Storage and additional copies can cost money. The $50 budget sends alerts and does not stop spending.

```powershell
Copy-Item infra/terraform.tfvars.example infra/terraform.tfvars
$env:TF_VAR_budget_alert_email = 'you@example.com'
terraform -chdir=infra init
terraform -chdir=infra validate
terraform -chdir=infra plan -input=false -out=lab.tfplan
```

Replace the example email in the environment. Before planning, restrict the public API CIDR in the copied file to your current public IP with /32. The default allows all IPv4 sources. Set create_github_oidc_provider to false if the account already has the GitHub provider. The optional WAF adds managed common rules and a 2,000 request per IP rate limit. Leave it off for performance runs. Keep state, plans and credentials private.

## 2. Provision and bootstrap

Review the saved plan before applying. Use a dedicated lab account and cluster. Bootstrap verifies the active kubeconfig endpoint, expects the default cluster name and takes ownership of named lab releases. The ALB serves public HTTP. Use synthetic data only.

```powershell
terraform -chdir=infra apply lab.tfplan
aws eks update-kubeconfig --region us-east-1 --name eks-perf-sec-lab
./scripts/bootstrap-cluster.ps1 -Profile A0
kubectl get nodes -o custom-columns=NAME:.metadata.name,PODS:.status.allocatable.pods
kubectl -n kube-system get deployments
kubectl -n techx-storefront get pods,ingress
```

Bootstrap makes encrypted gp3 the default, installs Metrics Server, AWS Load Balancer Controller and Karpenter, then deploys the storefront. Add -Kyverno for the optional policy engine. Pod Identity supplies controller credentials. The ALB policy derives from [controller v2.14.1](https://github.com/kubernetes-sigs/aws-load-balancer-controller/blob/v2.14.1/docs/install/iam_policy.json). The ingress uses the Terraform WAF output when enabled. Change the discovery tags, role and bootstrap guard together if renaming the cluster. Update the ALB NetworkPolicy source range when changing the public subnets.

## 3. Compare the profiles

Run each profile separately, wait for healthy ALB targets and repeat the same workload. The first two profiles are independent. Later profiles layer on A1. The estimates exclude system pods and reflect requests at minimum scale.

| Profile | Helm files in order | Behavior |
| --- | --- | --- |
| A0 | values-a0.yaml | Single replicas and upstream resource defaults, no HPA |
| A1 | values-a1.yaml | CPU and memory sizing including init containers, 1450m and 3440 MiB |
| A2 | A1 then values-a2.yaml | Five CPU HPAs at 65%, 2 to 6 replicas, 1950m and 3979 MiB minimum |
| A3 | A1 then A2 then values-a3.yaml | Adds five disruption budgets, zone spreading and five-second preStop sleep |

Chart 0.38.0 includes PostgreSQL, Kafka and Valkey. It has no product-reviews service. The network policy reserves that path for a compatible extension. External Locust replaces the load generator. The collector sends metrics to Prometheus via OTLP. Cluster discovery, Grafana, OpenSearch, Jaeger and the flag editor are disabled. The chart does not expose native HPA, topology spread or lifecycle fields. Bootstrap applies hpa-a2.yaml, resilience-a3.yaml and the component-specific strategic merge patch separately. A Helm render alone covers only the chart.

```powershell
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts --force-update
$app = 'gitops/apps/storefront'
helm template storefront open-telemetry/opentelemetry-demo --version 0.38.0 -n techx-storefront -f "$app/values-a1.yaml" -f "$app/values-a2.yaml" -f "$app/values-a3.yaml" | Out-Null
./scripts/bootstrap-cluster.ps1 -Profile A3
kubectl -n techx-storefront get hpa,pdb
$alb = kubectl -n techx-storefront get ingress storefront -o 'jsonpath={.status.loadBalancer.ingress[0].hostname}'
./loadtest/run_benchmark.ps1 -Config A3 -Users 100 -TargetUrl "http://$alb" -DurationSec 360 -Snapshot
```

Each run writes Locust CSVs and UTC timestamps under evidence. Snapshot adds pre-run and post-run node, pod, HPA and utilization records. A failed workload returns a nonzero exit status. Confirm the installed profile before assigning a benchmark label.

## 4. Harden and test after the baseline

Use A1, A2 or A3. Run the first command before installing lab policies. Apply admission first, then network isolation. Wait for admission bindings and CNI rules to propagate before testing again.

```powershell
./security-tests/run_security_suite.ps1 -Phase before
kubectl apply -f gitops/policies/admission/psa-and-vap.yaml
kubectl apply -f gitops/policies/network-policy/default-deny-and-core.yaml
./security-tests/run_security_suite.ps1 -Phase after
```

The storefront enforces baseline PSA, tagged images and CPU and memory limits. Restricted Pod Security Admission runs in audit and warning mode there because the stock images and init containers have mixed security contexts. The isolated storefront-security namespace enforces restricted PSA and digest pinning. The suite uses server dry-runs with a synthetic digest, checks ready endpoints and launches a temporary product-reviews probe Deployment. Catalog must connect. Payment must connect before hardening and time out afterward. Unexpected failures or missing probes fail the run.

For another baseline on this disposable lab, remove the network rules and storefront labels explicitly. Deleting the admission manifest would also delete the storefront namespace.

```powershell
kubectl delete -f gitops/policies/network-policy/default-deny-and-core.yaml
kubectl label namespace techx-storefront security.eks-perf-sec/resources- pod-security.kubernetes.io/enforce- pod-security.kubernetes.io/audit- pod-security.kubernetes.io/warn-
./scripts/bootstrap-cluster.ps1 -Profile A0
```

## 5. Tear down

Export evidence first. Keep the same Terraform inputs and kubeconfig. The script removes storefront ingress and load balancer services, releases and Spot capacity. It waits for controller cleanup and checks VPC load balancer interfaces before removing controllers. Investigate any timeout before retrying. Do not strip finalizers. Destroying the lab deletes the audit bucket and ECR images. Audit objects otherwise expire after seven days.

```powershell
./scripts/teardown-cluster.ps1 -DestroyInfrastructure
```

Terraform prompts for confirmation. Omitting the switch leaves infrastructure and associated charges in place.

## Attribution

The storefront and workload are based on the [OpenTelemetry Demo](https://github.com/open-telemetry/opentelemetry-demo) and the TechX Corp reference workload.
