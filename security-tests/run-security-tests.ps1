<#
.SYNOPSIS
  Automated Positive & Negative security validation suite (NetworkPolicy + Admission Control).
.EXAMPLE
  .\security-tests\run-security-tests.ps1 -Phase after
#>
param(
  [Parameter(Mandatory=$true)][ValidateSet("before","after")][string]$Phase,
  [string]$Namespace = "techx-storefront"
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$outFile = Join-Path $repoRoot "evidence\security-$Phase.txt"
New-Item -ItemType Directory -Force -Path (Split-Path $outFile) | Out-Null

$ts = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
"=== SECURITY VALIDATION ($Phase) @ $ts ===" | Out-File $outFile -Encoding utf8

# Negative Test 1: Pod running as root (UID 0) with :latest tag and no resource limits (server dry-run)
$badManifest = @"
apiVersion: v1
kind: Pod
metadata:
  name: sec-neg-test-root-latest
  namespace: $Namespace
spec:
  containers:
    - name: bad
      image: nginx:latest
      securityContext:
        runAsUser: 0
        allowPrivilegeEscalation: true
"@

"`n--- [ADM-NEG] Dry-run root + :latest + no limits ---" | Out-File -Append $outFile -Encoding utf8
$badManifest | kubectl apply --dry-run=server -f - 2>&1 | Out-File -Append $outFile -Encoding utf8

# NetworkPolicy Positive & Negative checks (when product-reviews pod is running)
$pod = (kubectl -n $Namespace get pods -l app.kubernetes.io/component=product-reviews -o jsonpath='{.items[0].metadata.name}' 2>$null)
if ($pod) {
  "`n--- [NET-POS] product-reviews -> product-catalog:8080 ---" | Out-File -Append $outFile -Encoding utf8
  kubectl -n $Namespace exec $pod -- sh -c "timeout 5 nc -zv product-catalog 8080" 2>&1 | Out-File -Append $outFile -Encoding utf8

  "`n--- [NET-NEG] product-reviews -> payment:8080 (must timeout/fail after NetworkPolicy) ---" | Out-File -Append $outFile -Encoding utf8
  kubectl -n $Namespace exec $pod -- sh -c "timeout 5 nc -zv payment 8080" 2>&1 | Out-File -Append $outFile -Encoding utf8
} else {
  "`n[INFO] No product-reviews pod found in namespace $Namespace; skipped live NetworkPolicy probes." | Out-File -Append $outFile -Encoding utf8
}

Write-Host "Security validation log written to: $outFile" -ForegroundColor Green
