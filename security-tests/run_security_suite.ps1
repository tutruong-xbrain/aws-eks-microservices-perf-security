param([ValidateSet('before','after')][string]$Phase = 'after')
. "$PSScriptRoot/../scripts/cluster-common.ps1"
$null = Get-LabOutputs
$run = "probe-$([guid]::NewGuid().ToString('N').Substring(0,8))"
$log = Join-Path $Root "evidence/security-$Phase-$run.txt"
New-Item -ItemType Directory -Force (Split-Path $log) | Out-Null
$hardened = $Phase -eq 'after'

function Test-Admission([string]$Case, [string]$Expected = '') {
    $target = if ($hardened -and $Case -in 'digest','privileged','restricted') { 'storefront-security' } else { $Namespace }
    $container = @{
        name = 'probe'
        image = 'busybox:1.37.0'
        securityContext = @{
            runAsNonRoot = $true
            runAsUser = 10001
            allowPrivilegeEscalation = $false
            capabilities = @{drop = @('ALL')}
            seccompProfile = @{type = 'RuntimeDefault'}
        }
        resources = @{limits = @{cpu = '50m'; memory = '64Mi'}}
    }
    $spec = @{containers = @($container)}
    switch ($Case) {
        'latest' { $container.image = 'busybox:latest' }
        'untagged' { $container.image = 'registry.example.com:5000/busybox' }
        'init' { $spec.initContainers = @(@{name='init';image='busybox:latest';resources=$container.resources}) }
        'limits' { $container.Remove('resources') }
        'init-limits' { $spec.initContainers = @(@{name='init';image='busybox:1.37.0'}) }
        'restricted' { $container.image = 'busybox@sha256:' + ('a' * 64) }
        'storefront-privileged' {
            $container.securityContext.privileged = $true
            $container.securityContext.allowPrivilegeEscalation = $true
        }
        'privileged' {
            $container.image = 'busybox@sha256:' + ('a' * 64)
            $container.securityContext.privileged = $true
            $container.securityContext.allowPrivilegeEscalation = $true
        }
    }
    $pod = @{apiVersion='v1';kind='Pod';metadata=@{name=$run;namespace=$target};spec=$spec}
    $ErrorActionPreference = 'Continue'
    $result = $pod | ConvertTo-Json -Depth 12 | kubectl create --dry-run=server -f - 2>&1
    $exitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($hardened -and $Expected) {
        if ($exitCode -eq 0 -or ($result -join ' ') -notmatch $Expected) { throw "Missing expected denial for $Case ($Expected)." }
    } elseif ($exitCode -ne 0) { throw "Expected admission for $Case." }
    "PASS admission $Case (exit $exitCode)" | Tee-Object -FilePath $log -Append
}

try {
    Test-Admission allowed
    Test-Admission latest 'Explicit non-latest'
    Test-Admission untagged 'Explicit non-latest'
    Test-Admission init 'Explicit non-latest'
    Test-Admission limits 'CPU and memory limits'
    Test-Admission init-limits 'CPU and memory limits'
    Test-Admission restricted
    Test-Admission storefront-privileged 'violates PodSecurity.*baseline'
    Test-Admission privileged 'violates PodSecurity.*restricted'
    Test-Admission digest 'SHA256 image digest required'
    foreach ($name in 'product-catalog','payment') {
        Invoke-Checked kubectl -n $Namespace rollout status "deployment/$name" --timeout=90s
        $slices = Invoke-Checked kubectl -n $Namespace get endpointslices -l "kubernetes.io/service-name=$name" -o json | ConvertFrom-Json
        if (!($slices.items.endpoints | Where-Object { $_.conditions.ready -eq $true })) { throw "No ready $name endpoint." }
    }
    # EKS network policy enforcement needs a controller-owned probe pod.
    $labels = @{'app.kubernetes.io/name'='product-reviews';'probe-id'=$run}
    $probe = @{
        name='probe';image='python:3.13-alpine';command=@('sleep','600')
        resources=@{limits=@{cpu='100m';memory='64Mi'}}
        securityContext=@{runAsNonRoot=$true;runAsUser=10001;allowPrivilegeEscalation=$false;capabilities=@{drop=@('ALL')};seccompProfile=@{type='RuntimeDefault'}}
    }
    $deployment = @{
        apiVersion='apps/v1';kind='Deployment';metadata=@{name=$run;namespace=$Namespace}
        spec=@{replicas=1;selector=@{matchLabels=$labels};template=@{metadata=@{labels=$labels};spec=@{containers=@($probe);automountServiceAccountToken=$false}}}
    }
    $deployment | ConvertTo-Json -Depth 15 | kubectl create -f -
    if ($LASTEXITCODE -ne 0) { throw 'Cannot start network probe.' }
    try {
        Invoke-Checked kubectl -n $Namespace rollout status "deployment/$run" --timeout=120s
        $result = Get-Content "$PSScriptRoot/network_probe.py" -Raw | kubectl -n $Namespace exec -i "deployment/$run" -- python - $Phase
        if ($LASTEXITCODE -ne 0 -or @($result -match '^PASS network ').Count -ne 2) { throw 'Network checks failed.' }
        $result | Tee-Object -FilePath $log -Append
    } finally {
        Invoke-Checked kubectl -n $Namespace delete deployment $run --timeout=90s
    }
    "PASS suite $Phase" | Tee-Object -FilePath $log -Append
} catch {
    "FAIL suite $Phase" | Tee-Object -FilePath $log -Append
    throw
}
