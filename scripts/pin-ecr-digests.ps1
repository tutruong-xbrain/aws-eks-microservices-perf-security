<#
.SYNOPSIS
Queries the live signed Amazon ECR image digests for all 15 microservices and
injects them into the Argo CD techx-storefront Application via Helm parameters
without committing any AWS Account ID to Git.
#>
param(
    [string]$Region = 'us-east-1',
    [string]$Prefix = 'eks-perf-sec'
)

$ErrorActionPreference = 'Stop'

$accountId = (aws sts get-caller-identity --query Account --output text).Trim()
if (-not $accountId) { throw 'Unable to resolve AWS Account ID from current credentials.' }
$registry = "$accountId.dkr.ecr.$Region.amazonaws.com"

$services = @(
    'frontend-proxy', 'frontend', 'checkout', 'cart', 'product-catalog',
    'payment', 'shipping', 'quote', 'currency', 'email',
    'recommendation', 'ad', 'accounting', 'fraud-detection', 'image-provider'
)

$params = @()
foreach ($svc in $services) {
    $repoName = "$Prefix/$svc"
    $imgsJson = aws ecr describe-images --region $Region --repository-name $repoName --output json
    $imgs = ($imgsJson | ConvertFrom-Json).imageDetails
    # Pick the newest non-.sig/.att image tag
    $candidate = $imgs |
        Where-Object { $_.imageTags -and ($_.imageTags | Where-Object { $_ -notmatch '\.(sig|att)$' }).Count -gt 0 } |
        Sort-Object -Property imagePushedAt -Descending |
        Select-Object -First 1
    if (-not $candidate) { throw "No signed image found in Amazon ECR repository $repoName. Run supply-chain-ecr workflow first." }

    $tag = ($candidate.imageTags | Where-Object { $_ -notmatch '\.(sig|att)$' } | Select-Object -First 1)
    $digest = $candidate.imageDigest
    Write-Host ("Pinning {0,-16} -> <ECR>/{1}:{2}@{3}" -f $svc, $repoName, $tag, $digest.Substring(0, 19))

    $params += @{ name = "components.$svc.imageOverride.repository"; value = "$registry/$repoName" }
    $params += @{ name = "components.$svc.imageOverride.tag";        value = "$tag@$digest" }
}

$app = kubectl -n argocd get application techx-storefront -o json | ConvertFrom-Json
$sources = $app.spec.sources
$sources[0].helm | Add-Member -NotePropertyName 'parameters' -NotePropertyValue $params -Force

$patchObj = @{ spec = @{ sources = $sources } }
$patchFile = Join-Path $env:TEMP 'argocd-ecr-patch.json'
$patchObj | ConvertTo-Json -Depth 10 | Set-Content -Path $patchFile -Encoding utf8

kubectl -n argocd patch application techx-storefront --type merge --patch-file $patchFile
Remove-Item -Path $patchFile -Force -ErrorAction SilentlyContinue
kubectl -n argocd annotate application techx-storefront argocd.argoproj.io/refresh=hard --overwrite
Write-Host "`nUpdated Argo CD techx-storefront to pull all 15 microservices from Amazon ECR by immutable @sha256 digest."
