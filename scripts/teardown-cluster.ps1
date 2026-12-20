param([switch]$DestroyInfrastructure)
. "$PSScriptRoot/cluster-common.ps1"
$tf = Get-LabOutputs
# Remove Argo CD root/child Applications first so GitOps selfHeal does not recreate resources during teardown.
$argoNs = Invoke-Checked kubectl get namespace argocd --ignore-not-found -o name
if ($argoNs) {
    Invoke-Checked kubectl -n argocd delete applications.argoproj.io --all --ignore-not-found --wait --timeout=10m
}
# Keep both controllers alive until their cloud resource finalizers finish.
$ns = Invoke-Checked kubectl get namespace $Namespace --ignore-not-found -o name
if ($ns) {
    Invoke-Checked kubectl -n $Namespace delete ingress --all --wait --timeout=10m
    $services = Invoke-Checked kubectl -n $Namespace get services -o json | ConvertFrom-Json
    foreach ($svc in $services.items) {
        if ($svc.spec.type -eq 'LoadBalancer') {
            Invoke-Checked kubectl -n $Namespace delete service $svc.metadata.name --wait --timeout=10m
        }
    }
    Invoke-Checked kubectl -n $Namespace delete -f "$App/resilience-a3.yaml" -f "$App/hpa-a2.yaml" --ignore-not-found
    Invoke-Checked helm uninstall storefront -n $Namespace --ignore-not-found --wait --timeout 10m
}
$crd = Invoke-Checked kubectl get crd nodepools.karpenter.sh --ignore-not-found -o name
if ($crd) {
    Invoke-Checked kubectl delete nodepool storefront-spot --ignore-not-found --wait --timeout=15m
    Invoke-Checked kubectl delete nodeclaims -l karpenter.sh/nodepool=storefront-spot --wait --timeout=15m
    Invoke-Checked kubectl delete ec2nodeclass default --ignore-not-found --wait --timeout=5m
}
$deadline = (Get-Date).AddMinutes(15)
do {
    $nodes = Invoke-Checked kubectl get nodes -l karpenter.sh/nodepool=storefront-spot -o name
    $interfaces = Invoke-Checked aws ec2 describe-network-interfaces --region $tf.region.value `
        --filters "Name=vpc-id,Values=$($tf.vpc_id.value)" 'Name=description,Values=ELB*' `
        --query 'length(NetworkInterfaces)' --output text
    $instances = Invoke-Checked aws ec2 describe-instances --region $tf.region.value `
        --filters "Name=vpc-id,Values=$($tf.vpc_id.value)" 'Name=tag:karpenter.sh/nodepool,Values=storefront-spot' `
        'Name=instance-state-name,Values=pending,running,shutting-down,stopping,stopped' `
        --query 'length(Reservations[].Instances[])' --output text
    if (!$nodes -and $interfaces -eq '0' -and $instances -eq '0') { break }
    if ((Get-Date) -gt $deadline) { throw 'Spot nodes or load balancer interfaces remain. Inspect before destroying the VPC.' }
    Start-Sleep -Seconds 15
} while ($true)
foreach ($release in 'karpenter','aws-load-balancer-controller','metrics-server') {
    Invoke-Checked helm uninstall $release -n kube-system --ignore-not-found --wait --timeout 10m
}
Invoke-Checked helm uninstall kyverno -n kyverno --ignore-not-found --wait --timeout 10m
Invoke-Checked helm uninstall argocd -n argocd --ignore-not-found --wait --timeout 10m
if ($DestroyInfrastructure) {
    # Terraform still requires interactive confirmation of the destroy plan.
    Invoke-Checked terraform "-chdir=$Infra" destroy
}
