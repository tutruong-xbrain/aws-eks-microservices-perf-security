<#
.SYNOPSIS
Opens IAM-authenticated kubectl port-forward tunnels for private ops UIs
(Argo CD, Grafana, Jaeger, Prometheus) without exposing them on the public ALB.
#>
$ErrorActionPreference = 'Stop'

$tunnels = @(
    @{ Name = 'Argo CD';    Namespace = 'argocd';           Service = 'svc/argocd-server'; Port = '8080:80';     Url = 'http://localhost:8080' },
    @{ Name = 'Grafana';    Namespace = 'techx-storefront'; Service = 'svc/grafana';       Port = '3000:80';     Url = 'http://localhost:3000/grafana/' },
    @{ Name = 'Jaeger';     Namespace = 'techx-storefront'; Service = 'svc/jaeger-query';  Port = '16686:16686'; Url = 'http://localhost:16686/jaeger/ui/' },
    @{ Name = 'Prometheus'; Namespace = 'techx-storefront'; Service = 'svc/prometheus';    Port = '9090:9090';   Url = 'http://localhost:9090' }
)

$jobs = @()
try {
    foreach ($t in $tunnels) {
        $proc = Start-Process -FilePath 'kubectl' -ArgumentList @('-n', $t.Namespace, 'port-forward', $t.Service, $t.Port) -PassThru -WindowStyle Hidden
        $jobs += $proc
        Write-Host ("{0,-12} -> {1} (PID {2})" -f $t.Name, $t.Url, $proc.Id)
    }
    Write-Host "`nAll private ops UI tunnels are active. Press Ctrl+C to close them."
    while ($true) { Start-Sleep -Seconds 5 }
}
finally {
    foreach ($p in $jobs) {
        if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    }
}
