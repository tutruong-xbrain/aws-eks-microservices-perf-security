<#
.SYNOPSIS
  One-command external Locust benchmark runner & off-cluster evidence exporter for A0-A3.
.EXAMPLE
  .\loadtest\run-benchmark.ps1 -Config a0 -Users 100 -TargetUrl "http://host.docker.internal:8080" -DurationSec 360
#>
param(
  [Parameter(Mandatory=$true)][ValidateSet("a0","a1","a2","a3")][string]$Config,
  [Parameter(Mandatory=$true)][int]$Users,
  [Parameter(Mandatory=$true)][string]$TargetUrl,
  [int]$SpawnRate = 10,
  [int]$DurationSec = 360,
  [string]$Namespace = "techx-storefront"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$outDir = Join-Path $repoRoot "evidence\$Config\u$Users"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$t0 = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
Write-Host "=== Starting benchmark: config=$Config users=$Users duration=${DurationSec}s target=$TargetUrl ===" -ForegroundColor Cyan

# Capture pre-run cluster snapshot
"=== PRE-RUN ($t0) ===" | Out-File -FilePath "$outDir\infra.txt" -Encoding utf8
kubectl get nodes,hpa -A -o wide 2>&1 | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8
kubectl top nodes 2>&1 | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8

# Run Locust headless outside EKS via Docker (exports stats CSV directly to evidence/)
docker run --rm `
  --add-host=host.docker.internal:host-gateway `
  -v "${PSScriptRoot}:/mnt/locust:ro" `
  -v "${outDir}:/mnt/out" `
  locustio/locust:2.32.2 `
  -f /mnt/locust/locustfile.py `
  --headless `
  --host $TargetUrl `
  --users $Users `
  --spawn-rate $SpawnRate `
  --run-time "${DurationSec}s" `
  --csv /mnt/out/locust `
  --csv-full-history

$t1 = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
"T0=$t0`nT1=$t1`nCONFIG=$Config`nUSERS=$Users`nTARGET=$TargetUrl" | Out-File -FilePath "$outDir\window.txt" -Encoding utf8

# Capture post-run cluster & pod utilization snapshot
"`n=== POST-RUN ($t1) ===" | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8
kubectl get nodes,hpa -A -o wide 2>&1 | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8
kubectl top nodes 2>&1 | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8
kubectl top pods -n $Namespace --sort-by=cpu 2>&1 | Out-File -Append -FilePath "$outDir\infra.txt" -Encoding utf8

Write-Host "=== Completed! Evidence exported to $outDir ===" -ForegroundColor Green
