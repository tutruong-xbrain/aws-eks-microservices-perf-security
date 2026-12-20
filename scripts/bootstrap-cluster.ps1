param(
    [ValidateSet('A0','A1','A2','A3')][string]$Profile = 'A0',
    [switch]$Kyverno
)
. "$PSScriptRoot/cluster-common.ps1"
$tf = Get-LabOutputs
$cluster = $tf.cluster_name.value
if ($tf.karpenter_node_role_name.value -ne 'eks-perf-sec-lab-karpenter' -or $cluster -ne 'eks-perf-sec-lab') {
    throw 'Align the EC2NodeClass discovery tags and role with Terraform before installation.'
}
$level = [int]$Profile.Substring(1)
$system = @('-n','kube-system','--wait','--timeout','10m')
Invoke-Checked kubectl apply -f "$Platform/storage/gp3-storageclass.yaml"
$classes = (Invoke-Checked kubectl get storageclass -o json | ConvertFrom-Json).items
foreach ($sc in $classes) {
    if ($sc.metadata.name -eq 'gp2' -and $sc.metadata.annotations.'storageclass.kubernetes.io/is-default-class' -eq 'true') {
        Invoke-Checked kubectl annotate storageclass gp2 storageclass.kubernetes.io/is-default-class=false --overwrite
    }
}
Invoke-Checked helm upgrade --install metrics-server metrics-server --repo https://kubernetes-sigs.github.io/metrics-server --version 3.13.0 @system
Invoke-Checked helm upgrade --install aws-load-balancer-controller aws-load-balancer-controller `
    --repo https://aws.github.io/eks-charts --version 1.14.1 @system `
    --set "clusterName=$cluster,region=$($tf.region.value),vpcId=$($tf.vpc_id.value)" `
    --set 'serviceAccount.name=aws-load-balancer-controller,enableShield=false,enableWaf=false,enableWafv2=true'
Invoke-Checked helm upgrade --install karpenter oci://public.ecr.aws/karpenter/karpenter --version 1.6.3 @system `
    --set "settings.clusterName=$cluster,settings.interruptionQueue=$($tf.karpenter_queue_name.value)" `
    --set 'serviceAccount.name=karpenter,controller.resources.requests.cpu=150m,controller.resources.requests.memory=256Mi'
Invoke-Checked kubectl apply -f "$Platform/karpenter/ec2nodeclass-default.yaml"
Invoke-Checked kubectl wait --for=condition=Ready ec2nodeclass/default --timeout=5m
Invoke-Checked kubectl apply -f "$Platform/karpenter/spot-nodepool.yaml"
if ($Kyverno) {
    Invoke-Checked helm upgrade --install kyverno kyverno --repo https://kyverno.github.io/kyverno/ `
        --version 3.5.2 -n kyverno --create-namespace --wait --timeout 10m
}

$values = if ($level -eq 0) { @('-f',"$App/values-a0.yaml") } else { @('-f',"$App/values-a1.yaml") }
for ($i = 2; $i -le $level; $i++) { $values += @('-f',"$App/values-a$i.yaml") }
$existing = Invoke-Checked kubectl get namespace $Namespace --ignore-not-found -o json | ConvertFrom-Json
if ($existing) {
    if ($level -eq 0 -and $existing.metadata.labels.'security.eks-perf-sec/resources' -eq 'enforce') {
        throw 'Remove hardening explicitly before returning to the A0 baseline. See README.'
    }
    if ($level -lt 2) { Invoke-Checked kubectl -n $Namespace delete -f "$App/hpa-a2.yaml" --ignore-not-found }
    if ($level -lt 3) {
        Invoke-Checked kubectl -n $Namespace delete -f "$App/resilience-a3.yaml" --ignore-not-found
        $previous = Invoke-Checked kubectl -n $Namespace get deployments -o json | ConvertFrom-Json
        foreach ($deploy in $previous.items) {
            if ($deploy.spec.template.metadata.annotations.'lab.eks-perf-sec/resilience' -eq 'a3') {
                $name = $deploy.metadata.name
                $patch = "spec: {template: {spec: {topologySpreadConstraints: null, containers: [{name: $name, lifecycle: null}]}}}"
                Invoke-Checked kubectl -n $Namespace patch deployment $name --type strategic -p $patch
            }
        }
    }
}
Invoke-Checked helm upgrade --install storefront opentelemetry-demo --repo https://open-telemetry.github.io/opentelemetry-helm-charts `
    --version 0.38.0 --reset-values -n $Namespace --create-namespace @values --wait --timeout 15m
if ($level -ge 2) { Invoke-Checked kubectl -n $Namespace apply -f "$App/hpa-a2.yaml" }
if ($level -eq 3) {
    Invoke-Checked kubectl -n $Namespace apply -f "$App/resilience-a3.yaml"
    $template = Get-Content -Raw "$App/deployment-a3.patch.yaml"
    $budgets = Invoke-Checked kubectl -n $Namespace get -f "$App/resilience-a3.yaml" -o json | ConvertFrom-Json
    foreach ($budget in $budgets.items) {
        $name = $budget.metadata.name
        Invoke-Checked kubectl -n $Namespace patch deployment $name --type strategic -p ($template.Replace('COMPONENT_NAME',$name))
        Invoke-Checked kubectl -n $Namespace rollout status "deployment/$name" --timeout=5m
    }
}
Invoke-Checked kubectl -n $Namespace apply -f "$App/ingress-alb.yaml"
if ($tf.waf_web_acl_arn.value) {
    Invoke-Checked kubectl -n $Namespace annotate ingress storefront "alb.ingress.kubernetes.io/wafv2-acl-arn=$($tf.waf_web_acl_arn.value)" --overwrite
} else {
    Invoke-Checked kubectl -n $Namespace annotate ingress storefront alb.ingress.kubernetes.io/wafv2-acl-arn=none --overwrite
}
Invoke-Checked kubectl -n $Namespace get ingress storefront
