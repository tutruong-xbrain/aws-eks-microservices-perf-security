$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Namespace = 'techx-storefront'
$App = Join-Path $Root 'gitops/apps/storefront'
$Platform = Join-Path $Root 'gitops/platform'
$Infra = Join-Path $Root 'infra'

function Invoke-Checked {
    $Program, $arguments = $args
    & $Program @arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed (exit $LASTEXITCODE)." }
}

function Get-LabOutputs {
    $tf = Invoke-Checked terraform "-chdir=$Infra" output -json | ConvertFrom-Json
    $endpoint = Invoke-Checked kubectl config view --minify -o 'jsonpath={.clusters[0].cluster.server}'
    if (!$tf.cluster_endpoint.value -or $endpoint -ne $tf.cluster_endpoint.value) {
        throw 'The active Kubernetes endpoint does not match this Terraform state.'
    }
    return $tf
}
